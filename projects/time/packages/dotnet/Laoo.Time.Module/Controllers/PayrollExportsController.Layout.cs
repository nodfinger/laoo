using System.Data;
using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Xml.Linq;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class PayrollExportsController
{
    private sealed record ExportColumn(string Key, bool Selected, int Width, int Spaces, bool UseWidth = false, string? PadChar = null);
    private sealed record ExportLayout(string Source, string Mode, string Time, List<ExportColumn> Columns, int? PeriodCount = null, string? Screen = null);
    private static readonly Dictionary<string,string> Labels = new()
    {
        ["employee"]="รหัสพนักงาน", ["device"]="รหัสเครื่อง", ["name"]="ชื่อพนักงาน",
        ["date"]="วันที่ทำงาน", ["punch"]="เวลาลงเวลา", ["in"]="เวลาเข้า", ["out"]="เวลาออก",
        ["status"]="สถานะ", ["absent"]="ขาดงาน", ["missingIn"]="ไม่มีเวลาเข้า", ["missingOut"]="ไม่มีเวลาออก",
        ["scheduled"]="ตามกะ (นาที)", ["worked"]="ทำงาน (นาที)", ["late"]="สาย (นาที)",
        ["early"]="ออกก่อน (นาที)", ["overtime"]="OT (นาที)"
    };

    static PayrollExportsController()
    {
        for (int i=1; i<=4; i++)
        {
            Labels[$"in{i}"] = $"เวลาเข้า ช่วงที่ {i}";
            Labels[$"out{i}"] = $"เวลาออก ช่วงที่ {i}";
        }
    }

    private static bool SessionColumn(string key) => key.Length > 2 && char.IsAsciiDigit(key[^1]);
    internal sealed record DailyExportRow(string Employee,string Name,string Device,DateTime Date,JsonElement Sessions, string Status, int Scheduled, int Worked, int Late, int Early, int Overtime);
    private static string[] DailyValues(DailyExportRow row, ExportLayout layout, string dateFormat)
    {
        var sessions=row.Sessions.EnumerateArray().ToArray();
        string Punch(JsonElement session,string name) =>
            session.GetProperty(name).ValueKind == JsonValueKind.String && session.GetProperty(name).TryGetDateTime(out var time) ? time.ToString(layout.Time,CultureInfo.InvariantCulture) : "";
        return layout.Columns.Where(c=>c.Selected).Select(c=>c.Key switch
        {
            "employee"=>row.Employee, "name"=>row.Name, "device"=>row.Device,
            "date"=>row.Date.ToString(dateFormat,CultureInfo.InvariantCulture),
            "status"=>row.Status switch { "LEAVE"=>"ลาเต็มวัน", "LEAVE_PARTIAL"=>"ลาบางช่วง", "COMPLETE"=>"", "UNRESOLVED"=>"รอตรวจสอบ", "DAY_OFF"=>"วันหยุด", _=>"-" },
            "absent"=>row.Status is not ("LEAVE" or "LEAVE_PARTIAL" or "DAY_OFF") && sessions.Any(s=>s.GetProperty("actualIn").ValueKind==JsonValueKind.Null && s.GetProperty("actualOut").ValueKind==JsonValueKind.Null) ? "ขาดงาน" : "",
            "missingIn"=>row.Status is not ("LEAVE" or "DAY_OFF") && sessions.Any(s=>s.GetProperty("actualIn").ValueKind==JsonValueKind.Null && s.GetProperty("actualOut").ValueKind!=JsonValueKind.Null) ? "ไม่มีเวลาเข้า" : "",
            "missingOut"=>row.Status is not ("LEAVE" or "DAY_OFF") && sessions.Any(s=>s.GetProperty("actualIn").ValueKind!=JsonValueKind.Null && s.GetProperty("actualOut").ValueKind==JsonValueKind.Null) ? "ไม่มีเวลาออก" : "",
            "scheduled"=>row.Scheduled.ToString(CultureInfo.InvariantCulture), "worked"=>row.Worked.ToString(CultureInfo.InvariantCulture),
            "late"=>row.Late.ToString(CultureInfo.InvariantCulture), "early"=>row.Early.ToString(CultureInfo.InvariantCulture), "overtime"=>row.Overtime.ToString(CultureInfo.InvariantCulture),
            "in"=>sessions.Select(s=>Punch(s,"actualIn")).FirstOrDefault(v=>v.Length>0) ?? "",
            "out"=>sessions.Select(s=>Punch(s,"actualOut")).LastOrDefault(v=>v.Length>0) ?? "",
            _=> c.Key[^1]-'0' <= sessions.Length ? Punch(sessions[c.Key[^1]-'1'],c.Key.StartsWith("in") ? "actualIn" : "actualOut") : ""
        }).ToArray();
    }

    private static ExportLayout? ReadLayout(string? json)
    {
        if (string.IsNullOrWhiteSpace(json)) return null;
        using var document = JsonDocument.Parse(json);
        if (document.RootElement.ValueKind == JsonValueKind.Array) return null;
        var layout = document.Deserialize<ExportLayout>(new JsonSerializerOptions(JsonSerializerDefaults.Web));
        if (layout is null || layout.Source is not ("events" or "daily") || layout.Mode is not ("fixed" or "delimiter")
            || layout.Time is not ("HH:mm" or "HHmm" or "HH:mm:ss") || layout.Columns is not {Count: >0 and <=21}
            || (layout.Screen != null && layout.Screen != (layout.Source=="daily" ? "25002" : "25001"))
            || layout.PeriodCount is <1 or >4
            || !layout.Columns.Any(x=>x is {Selected:true})
            || layout.Columns.Any(x=>x is null || x.Key is null || !Labels.ContainsKey(x.Key) || x.Width is <1 or >100 || x.Spaces is <0 or >30
                || (SessionColumn(x.Key) && (layout.Source!="daily" || x.Key[^1]-'0' > (layout.PeriodCount ?? 0)))
                || (x.PadChar != null && x.PadChar.Length != 1)
                || (layout.Source=="events" ? x.Key is not ("employee" or "device" or "name" or "date" or "punch") : x.Key=="punch"))
            || layout.Columns.DistinctBy(x=>x.Key).Count()!=layout.Columns.Count)
            throw new JsonException();
        return layout;
    }

    private static async Task<List<string[]>> AttendanceLines(SqlConnection c,long company,PeriodData period,
        ExportLayout layout,string dateFormat,CancellationToken token)
    {
        string query = layout.Source=="events" ? """
            SELECT E.EmployeeCode,A.DeviceCode,E.FullName,A.EventDateTime,A.EventDateTime,NULL,NULL
            FROM dbo.VWTMAttendanceEventStatus A JOIN dbo.TDADEmployee E ON E.CompanyID=A.CompanyID AND E.EmployeeID=A.EmployeeID
            WHERE A.IsEffective=1 AND EXISTS(SELECT 1 FROM dbo.VWTMEffectivePeriodAssignment G WHERE G.CompanyID=A.CompanyID AND G.EmployeeID=A.EmployeeID AND G.AttendancePeriodSchemeID=@Scheme AND G.EffectiveFrom<=CONVERT(date,A.EventDateTime) AND (G.EffectiveTo IS NULL OR G.EffectiveTo>=CONVERT(date,A.EventDateTime))) AND A.CompanyID=@C AND A.EventDateTime>=@F AND A.EventDateTime<DATEADD(day,1,@T)
            ORDER BY E.EmployeeCode,A.EventDateTime,A.AttendanceEventID
            """ : """
            SELECT E.EmployeeCode,D.DeviceCode,E.FullName,R.WorkDate,NULL,S.FirstIn,S.LastOut,
                (SELECT J.ActualInDateTime actualIn,J.ActualOutDateTime actualOut FROM dbo.TDTMAttendanceSessionResult J JOIN dbo.TDTMAttendanceSessionRule JR ON JR.CompanyID=R.CompanyID AND JR.AttendanceSessionRuleID=J.AttendanceSessionRuleID WHERE J.AttendanceResultID=R.AttendanceResultID AND JR.SessionTypeCode='WORK' ORDER BY J.SequenceNo FOR JSON PATH, INCLUDE_NULL_VALUES),
                R.StatusCode,R.ScheduledWorkMinutes,R.ActualWorkMinutes,R.LateMinutes,R.EarlyMinutes,R.ActualOvertimeMinutes
            FROM dbo.TDTMAttendanceResult R JOIN dbo.TDADEmployee E ON E.CompanyID=R.CompanyID AND E.EmployeeID=R.EmployeeID
            OUTER APPLY (SELECT MIN(ActualInDateTime) FirstIn, MAX(ActualOutDateTime) LastOut
                FROM dbo.TDTMAttendanceSessionResult WHERE AttendanceResultID=R.AttendanceResultID) S
            OUTER APPLY (SELECT TOP(1) DeviceCode FROM dbo.TDTMAttendanceDeviceCodeAssignment
                WHERE CompanyID=R.CompanyID AND EmployeeID=R.EmployeeID AND EffectiveFromDateTime<=COALESCE(S.FirstIn,R.WorkDate)
                AND (EffectiveToDateTime IS NULL OR EffectiveToDateTime>COALESCE(S.FirstIn,R.WorkDate))
                ORDER BY EffectiveFromDateTime DESC,DeviceCodeAssignmentID DESC) D
            WHERE EXISTS(SELECT 1 FROM dbo.VWTMEffectivePeriodAssignment G WHERE G.CompanyID=R.CompanyID AND G.EmployeeID=R.EmployeeID AND G.AttendancePeriodSchemeID=@Scheme AND G.EffectiveFrom<=R.WorkDate AND (G.EffectiveTo IS NULL OR G.EffectiveTo>=R.WorkDate)) AND R.CompanyID=@C AND R.WorkDate BETWEEN @F AND @T AND R.IsCurrent=1
            ORDER BY E.EmployeeCode,R.WorkDate,R.AttendanceResultID
            """;
        await using var cmd=new SqlCommand(query,c);
        Add(cmd,"@Scheme",SqlDbType.BigInt,period.Scheme);
        Add(cmd,"@C",SqlDbType.BigInt,company);
        Add(cmd,"@F",SqlDbType.Date,period.Start.ToDateTime(TimeOnly.MinValue));
        Add(cmd,"@T",SqlDbType.Date,period.End.ToDateTime(TimeOnly.MinValue));
        string[] keys=["employee","device","name","date","punch","in","out"];
        var indexes=layout.Columns.Where(x=>x.Selected).Select(x=>Array.IndexOf(keys,x.Key)).ToArray();
        var lines=new List<string[]>();
        await using var reader=await cmd.ExecuteReaderAsync(token);
        while(await reader.ReadAsync(token))
        {
            if(layout.Source=="daily")
            {
                var sessions=JsonSerializer.Deserialize<JsonElement>(reader.GetString(7));
                if(layout.PeriodCount is int max && sessions.GetArrayLength()>max) throw new InvalidDataException("จำนวนช่วงทำงานเกินที่กำหนดในรูปแบบส่งออก");
                lines.Add(DailyValues(new(reader.GetString(0),reader.GetString(2),reader.IsDBNull(1)?"":reader.GetString(1),reader.GetDateTime(3),sessions,reader.GetString(8),reader.GetInt32(9),reader.GetInt32(10),reader.GetInt32(11),reader.GetInt32(12),reader.GetInt32(13)),layout,dateFormat));
                continue;
            }
            lines.Add(indexes.Select(i=>reader.IsDBNull(i) ? "" : i<3 ? reader.GetString(i) :
                reader.GetDateTime(i).ToString(i==3 ? dateFormat : layout.Time,CultureInfo.InvariantCulture)).ToArray());
        }
        return lines;
    }

    internal static async Task<object?> EventFile(SqlConnection c,long company,long id,
        List<(string Employee,string Device,string Name,DateTime Time)> punches,CancellationToken token)
    {
        var profile = await LoadProfile(c,company,id,token);
        if (profile is null || profile.Format is not ("TEXT" or "EXCEL") || ReadLayout(profile.Columns) is not { Source:"events" } layout) return null;
        var columns = layout.Columns.Where(x=>x.Selected).ToList();
        var lines = punches.Select(p=>columns.Select(col=>col.Key switch {
            "employee"=>p.Employee, "device"=>p.Device, "name"=>p.Name,
            "date"=>p.Time.ToString(profile.Date,CultureInfo.InvariantCulture),
            "punch"=>p.Time.ToString(layout.Time,CultureInfo.InvariantCulture), _=>throw new JsonException()
        }).ToArray()).ToList();
        return EncodeFile(lines,profile,layout);
    }

    internal static async Task<object?> DailyFile(SqlConnection c,long company,long id,List<DailyExportRow> rows,CancellationToken token)
    {
        var profile=await LoadProfile(c,company,id,token);
        if(profile is null || profile.Format is not ("TEXT" or "EXCEL") || ReadLayout(profile.Columns) is not {Source:"daily"} layout) return null;
        if(layout.PeriodCount is int max && rows.Any(r=>r.Sessions.GetArrayLength()>max)) throw new InvalidDataException("จำนวนช่วงทำงานเกินที่กำหนดในรูปแบบส่งออก กรุณาเพิ่มจำนวนช่วง");
        return EncodeFile(rows.Select(r=>DailyValues(r,layout,profile.Date)).ToList(),profile,layout);
    }

    private static object EncodeFile(List<string[]> lines,ProfileData profile,ExportLayout layout)
    {
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        var encoding = profile.Format=="TEXT" && profile.Encoding=="WINDOWS_874" ? Encoding.GetEncoding(874) : new UTF8Encoding(profile.Encoding=="UTF8_BOM");
        var content = FormatLines(lines,profile,layout);
        return new { bytes=encoding.GetPreamble().Concat(encoding.GetBytes(content)).ToArray(), extension=profile.Format=="TEXT" ? "txt" : "xml", charset=profile.Format=="TEXT" && profile.Encoding=="WINDOWS_874" ? "windows-874" : "utf-8" };
    }

    private static string FormatLines(List<string[]> lines, ProfileData profile, ExportLayout layout)
    {
        var columns=layout.Columns.Where(x=>x.Selected).ToArray();
        IEnumerable<string[]> records=lines;
        if(profile.IncludeHeader) records=records.Prepend(columns.Select(x=>Labels[x.Key]).ToArray());
        if(profile.Format=="EXCEL")
        {
            XNamespace ss="urn:schemas-microsoft-com:office:spreadsheet";
            return new XElement(ss+"Workbook",new XAttribute(XNamespace.Xmlns+"ss",ss),
                new XElement(ss+"Worksheet",new XAttribute(ss+"Name","Payroll"),new XElement(ss+"Table",
                    records.Select(row=>new XElement(ss+"Row",row.Select(value=>new XElement(ss+"Cell",
                        new XElement(ss+"Data",new XAttribute(ss+"Type","String"),value)))))))).ToString();
        }
        var separator=layout.Mode=="fixed" ? "" : profile.Delimiter switch {"TAB"=>"\t","SPACE"=>" ",_=>profile.Delimiter};
        return string.Join("\r\n",records.Select(row=>string.Join(separator,row.Select((v,i)=>
            SessionColumn(columns[i].Key) || columns[i].Key is "date" or "punch" or "in" or "out"
                ? (layout.Mode == "fixed" ? v : TextCell(v, separator))
                : (layout.Mode=="fixed" ? Pad(v, columns[i]) : TextCell(columns[i].UseWidth ? Pad(v, columns[i]) : v,separator))+new string(' ',columns[i].Spaces)))))+"\r\n";
    }

    private static string Pad(string value, ExportColumn column) => column.PadChar is null
        ? value.PadRight(column.Width)
        : value.PadLeft(column.Width, column.PadChar[0]);
}
