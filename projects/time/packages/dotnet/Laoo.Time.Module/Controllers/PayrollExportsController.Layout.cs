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
    private sealed record ExportLayout(string Source, string Mode, string Time, List<ExportColumn> Columns);
    private static readonly Dictionary<string,string> Labels = new()
    {
        ["employee"]="รหัสพนักงาน", ["device"]="รหัสเครื่อง", ["name"]="ชื่อพนักงาน",
        ["date"]="วันที่ทำงาน", ["punch"]="เวลาลงเวลา", ["in"]="เวลาเข้า", ["out"]="เวลาออก"
    };

    private static ExportLayout? ReadLayout(string? json)
    {
        if (string.IsNullOrWhiteSpace(json)) return null;
        using var document = JsonDocument.Parse(json);
        if (document.RootElement.ValueKind == JsonValueKind.Array) return null;
        var layout = document.Deserialize<ExportLayout>(new JsonSerializerOptions(JsonSerializerDefaults.Web));
        if (layout is null || layout.Source is not ("events" or "daily") || layout.Mode is not ("fixed" or "delimiter")
            || layout.Time is not ("HH:mm" or "HHmm" or "HH:mm:ss") || layout.Columns is not {Count: >0 and <=7}
            || !layout.Columns.Any(x=>x is {Selected:true})
            || layout.Columns.Any(x=>x is null || x.Key is null || !Labels.ContainsKey(x.Key) || x.Width is <1 or >100 || x.Spaces is <0 or >30
                || (x.PadChar != null && x.PadChar.Length != 1)
                || (layout.Source=="events" ? x.Key is "in" or "out" : x.Key=="punch"))
            || layout.Columns.DistinctBy(x=>x.Key).Count()!=layout.Columns.Count)
            throw new JsonException();
        return layout;
    }

    private static async Task<List<string[]>> AttendanceLines(SqlConnection c,long company,PeriodData period,
        ExportLayout layout,string dateFormat,CancellationToken token)
    {
        string query = layout.Source=="events" ? """
            SELECT E.EmployeeCode,A.DeviceCode,E.FullName,A.EventDateTime,A.EventDateTime,NULL,NULL
            FROM dbo.TDTMAttendanceEvent A JOIN dbo.TDADEmployee E ON E.CompanyID=A.CompanyID AND E.EmployeeID=A.EmployeeID
            WHERE EXISTS(SELECT 1 FROM dbo.VWTMEffectivePeriodAssignment G WHERE G.CompanyID=A.CompanyID AND G.EmployeeID=A.EmployeeID AND G.AttendancePeriodSchemeID=@Scheme AND G.EffectiveFrom<=CONVERT(date,A.EventDateTime) AND (G.EffectiveTo IS NULL OR G.EffectiveTo>=CONVERT(date,A.EventDateTime))) AND A.CompanyID=@C AND A.EventDateTime>=@F AND A.EventDateTime<DATEADD(day,1,@T)
            ORDER BY E.EmployeeCode,A.EventDateTime,A.AttendanceEventID
            """ : """
            SELECT E.EmployeeCode,D.DeviceCode,E.FullName,R.WorkDate,NULL,S.FirstIn,S.LastOut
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
            lines.Add(indexes.Select(i=>reader.IsDBNull(i) ? "" : i<3 ? reader.GetString(i) :
                reader.GetDateTime(i).ToString(i==3 ? dateFormat : layout.Time,CultureInfo.InvariantCulture)).ToArray());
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
            columns[i].Key is "date" or "punch" or "in" or "out"
                ? (layout.Mode == "fixed" ? v : TextCell(v, separator))
                : (layout.Mode=="fixed" ? Pad(v, columns[i]) : TextCell(columns[i].UseWidth ? Pad(v, columns[i]) : v,separator))+new string(' ',columns[i].Spaces)))))+"\r\n";
    }

    private static string Pad(string value, ExportColumn column) => column.PadChar is null
        ? value.PadRight(column.Width)
        : value.PadLeft(column.Width, column.PadChar[0]);
}
