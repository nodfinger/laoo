using System.Data;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class EmployeeSchedulesController
{
    [HttpGet("fixed-weekly-groups/periods")]
    public async Task<IActionResult> GroupPeriods(DateOnly effectiveFrom, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, "VIEW", token) ||
            !await CompanyMenuAccess.IsAllowedAsync(connection, User, "27003", "VIEW", token)) return Forbid();
        await using var query = new SqlCommand("""
            SELECT G.WorkScheduleGroupID,S.SchemeName,G.EffectiveFrom,P.PeriodStartDate,P.PeriodEndDate
            FROM dbo.TDTMGroupAttendancePeriod G JOIN dbo.TDTMAttendancePeriodScheme S
            ON S.CompanyID=G.CompanyID AND S.AttendancePeriodSchemeID=G.AttendancePeriodSchemeID
            OUTER APPLY (SELECT TOP(1) PeriodStartDate,PeriodEndDate FROM dbo.TDTMAttendancePeriod
              WHERE CompanyID=G.CompanyID AND AttendancePeriodSchemeID=G.AttendancePeriodSchemeID
              ORDER BY PeriodStartDate) P
            WHERE G.CompanyID=@C AND G.EffectiveFrom=(SELECT MAX(H.EffectiveFrom) FROM dbo.TDTMGroupAttendancePeriod H
              WHERE H.CompanyID=G.CompanyID AND H.WorkScheduleGroupID=G.WorkScheduleGroupID AND H.EffectiveFrom<=@F)
            """, connection);
        Add(query,"@C",SqlDbType.BigInt,company);
        Add(query,"@F",SqlDbType.Date,effectiveFrom.ToDateTime(TimeOnly.MinValue));
        await using var reader=await query.ExecuteReaderAsync(token);
        var groups=new List<object>();
        while(await reader.ReadAsync(token))
            groups.Add(new { groupId=reader.GetInt64(0), name=reader.GetString(1), effective=DateOnly.FromDateTime(reader.GetDateTime(2)),
                firstStart=reader.IsDBNull(3)?(DateOnly?)null:DateOnly.FromDateTime(reader.GetDateTime(3)),
                firstEnd=reader.IsDBNull(4)?(DateOnly?)null:DateOnly.FromDateTime(reader.GetDateTime(4)) });
        return Ok(groups);
    }

    private static string? PeriodError(WeeklyPeriod period, DateOnly effective)
    {
        if (period.Mode == "CUT_OFF_DAY" && period.CutOffDay is >=1 and <=27 || period.Mode == "HALF_MONTH") return null;
        if (period.Mode != "CUSTOM_CALENDAR" || period.Ranges is not { Length: >0 and <=500 })
            return "กรุณากำหนดรูปแบบงวดและช่วงวันที่ให้ครบ";
        DateOnly? last=null;
        foreach(var range in period.Ranges.OrderBy(r=>r.StartDate))
        {
            if(range.EndDate < range.StartDate || range.EndDate < effective || range.StartDate <= last)
                return "ช่วงวันที่ซ้อนทับหรืออยู่นอกช่วงที่เริ่มใช้";
            last=range.EndDate;
        }
        return null;
    }

    private static async Task<long> CreateGroupPeriod(SqlConnection connection, SqlTransaction transaction,
        long company,long user,DateOnly effective,WeeklyPeriod period,CancellationToken token)
    {
        // Groups sharing the same calendar should close and export a single period.
        await using var existing = new SqlCommand("""
            WITH Requested AS (
              SELECT CASE WHEN StartDate<@F THEN @F ELSE StartDate END StartDate, EndDate
              FROM OPENJSON(@Ranges) WITH(StartDate date,EndDate date)
            )
            SELECT TOP(1) V.AttendancePeriodSchemeID
            FROM dbo.TDTMAttendancePeriodSchemeVersion V WITH(UPDLOCK,HOLDLOCK)
            JOIN dbo.TDTMAttendancePeriodScheme S ON S.CompanyID=V.CompanyID AND S.AttendancePeriodSchemeID=V.AttendancePeriodSchemeID
            WHERE V.CompanyID=@C AND S.IsActive=1 AND V.IsActive=1 AND V.EffectiveTo IS NULL
              AND V.EffectiveFrom=@F AND V.PatternCode=@Mode AND (@Mode<>'CUT_OFF_DAY' OR V.CutOffDay=@Cut)
              AND EXISTS(SELECT 1 FROM dbo.TDTMGroupAttendancePeriod G WHERE G.CompanyID=@C AND G.AttendancePeriodSchemeID=S.AttendancePeriodSchemeID)
              AND NOT EXISTS(SELECT 1 FROM dbo.TDTMAttendancePeriod P WHERE P.CompanyID=@C AND P.AttendancePeriodSchemeID=S.AttendancePeriodSchemeID AND P.PeriodStatusCode='FINALIZED')
              AND (@Mode<>'CUSTOM_CALENDAR' OR (
                NOT EXISTS(SELECT StartDate,EndDate FROM Requested EXCEPT SELECT PeriodStartDate,PeriodEndDate FROM dbo.TDTMAttendancePeriod WHERE AttendancePeriodSchemeVersionID=V.AttendancePeriodSchemeVersionID)
                AND NOT EXISTS(SELECT PeriodStartDate,PeriodEndDate FROM dbo.TDTMAttendancePeriod WHERE AttendancePeriodSchemeVersionID=V.AttendancePeriodSchemeVersionID EXCEPT SELECT StartDate,EndDate FROM Requested)))
            ORDER BY V.AttendancePeriodSchemeID
            """, connection, transaction);
        Add(existing,"@C",SqlDbType.BigInt,company);
        Add(existing,"@F",SqlDbType.Date,effective.ToDateTime(TimeOnly.MinValue));
        Add(existing,"@Cut",SqlDbType.TinyInt,period.CutOffDay);
        existing.Parameters.Add("@Mode",SqlDbType.VarChar,30).Value=period.Mode;
        existing.Parameters.Add("@Ranges",SqlDbType.NVarChar,-1).Value=System.Text.Json.JsonSerializer.Serialize(period.Ranges ?? []);
        if(await existing.ExecuteScalarAsync(token) is long prior) return prior;
        var name=period.Mode switch { "CUT_OFF_DAY" => $"ตัดวันที่ {period.CutOffDay}", "HALF_MONTH" => "แบ่งครึ่งเดือน", _ => "กำหนดวันที่เอง" };
        var code="WG"+Guid.NewGuid().ToString("N")[..26];
        await using var query=new SqlCommand("""
            INSERT dbo.TDTMAttendancePeriodScheme(CompanyID,SchemeCode,SchemeName,CreateBy)
            OUTPUT INSERTED.AttendancePeriodSchemeID VALUES(@C,@Code,@Name,@U)
            """,connection,transaction);
        Add(query,"@C",SqlDbType.BigInt,company);
        Add(query,"@U",SqlDbType.BigInt,user);
        query.Parameters.Add("@Code",SqlDbType.VarChar,30).Value=code;
        query.Parameters.Add("@Name",SqlDbType.NVarChar,200).Value=name;
        var scheme=Convert.ToInt64(await query.ExecuteScalarAsync(token));
        var request=new AttendancePeriodsController.SchemeRequest(scheme,code,name,null,true,period.Mode,effective,
            period.Mode=="CUT_OFF_DAY"?period.CutOffDay:null,null,null,null,3,7,period.Ranges,null);
        var version=await AttendancePeriodsController.InsertVersion(connection,transaction,company,scheme,request,period.Mode,user,token);
        if(period.Mode=="CUSTOM_CALENDAR")
        {
            foreach(var range in period.Ranges!)
                await AttendancePeriodsController.InsertPeriod(connection,transaction,company,scheme,version.Id,
                    range.StartDate < effective ? effective : range.StartDate,range.EndDate,user,token);
        }
        else await AttendancePeriodsController.Generate(connection,transaction,company,scheme,version,effective,12,null,user,token);
        return scheme;
    }
}
