using System.Data;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class EmployeeSchedulesController
{
    public sealed record WeeklyCalculation(DateOnly EffectiveFrom, WeeklyPeriod Period, string? RowVersion, long[]? GroupIds = null);

    [HttpGet("weekly-calculation/{patternId:long}")]
    public async Task<IActionResult> WeeklyCalculationSettings(long patternId, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(connection, User, "27003", "VIEW", token)) return Forbid();
        await using var query = new SqlCommand("""
            SELECT V.EffectiveFrom,V.PatternCode,V.CutOffDay,CONVERT(varchar(16),S.RowVersion,2),
                   P.PeriodStartDate,P.PeriodEndDate
            FROM dbo.TDTMAttendancePeriodScheme S JOIN dbo.TDTMAttendancePeriodSchemeVersion V
              ON V.AttendancePeriodSchemeID=S.AttendancePeriodSchemeID AND V.EffectiveTo IS NULL AND V.IsActive=1
            LEFT JOIN dbo.TDTMAttendancePeriod P ON P.AttendancePeriodSchemeVersionID=V.AttendancePeriodSchemeVersionID
              AND V.PatternCode='CUSTOM_CALENDAR'
            WHERE S.CompanyID=@C AND S.SchemeCode=@Code ORDER BY P.PeriodStartDate
            """,connection);
        Add(query,"@C",SqlDbType.BigInt,company);
        query.Parameters.Add("@Code",SqlDbType.VarChar,30).Value=$"WEEKLY-{patternId}";
        await using var reader=await query.ExecuteReaderAsync(token);
        if(!await reader.ReadAsync(token)) {
            await reader.CloseAsync();
            return Ok(new { configured=false, groups=await WeeklyGroups(connection,company,null,DateOnly.FromDateTime(DateTime.Today),token) });
        }
        var effectiveFrom=DateOnly.FromDateTime(reader.GetDateTime(0));
        var mode=reader.GetString(1);
        int? cutOffDay=reader.IsDBNull(2)?null:reader.GetByte(2);
        var rowVersion=reader.GetString(3);
        var ranges=new List<AttendancePeriodsController.DateRange>();
        do {
            if(!reader.IsDBNull(4)) ranges.Add(new(DateOnly.FromDateTime(reader.GetDateTime(4)), DateOnly.FromDateTime(reader.GetDateTime(5))));
        } while(await reader.ReadAsync(token));
        await reader.CloseAsync();
        var groups=await WeeklyGroups(connection,company,patternId,effectiveFrom,token);
        return Ok(new { configured=true,effectiveFrom,mode,cutOffDay,rowVersion,ranges,groups });
    }

    private static async Task<List<object>> WeeklyGroups(SqlConnection connection,long company,long? patternId,DateOnly date,CancellationToken token)
    {
        await using var query=new SqlCommand("""
            SELECT G.WorkScheduleGroupID,G.GroupName,
              CASE WHEN A.AttendancePeriodSchemeID=S.AttendancePeriodSchemeID AND S.AttendancePeriodSchemeID IS NOT NULL THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END
            FROM dbo.TDTMWorkScheduleGroup G
            OUTER APPLY (SELECT TOP(1) AttendancePeriodSchemeID FROM dbo.TDTMGroupAttendancePeriod A
              WHERE A.CompanyID=G.CompanyID AND A.WorkScheduleGroupID=G.WorkScheduleGroupID AND A.EffectiveFrom<=@F ORDER BY A.EffectiveFrom DESC) A
            LEFT JOIN dbo.TDTMAttendancePeriodScheme S ON S.CompanyID=G.CompanyID AND S.SchemeCode=@Code
            WHERE G.CompanyID=@C AND G.IsActive=1 AND G.IsFixedWeekly=1 ORDER BY G.GroupName,G.WorkScheduleGroupID
            """,connection);
        Add(query,"@C",SqlDbType.BigInt,company);
        Add(query,"@F",SqlDbType.Date,date.ToDateTime(TimeOnly.MinValue));
        query.Parameters.Add("@Code",SqlDbType.VarChar,30).Value=patternId is null ? DBNull.Value : $"WEEKLY-{patternId}";
        var groups=new List<object>();
        await using var reader=await query.ExecuteReaderAsync(token);
        while(await reader.ReadAsync(token)) groups.Add(new { id=reader.GetInt64(0),name=reader.GetString(1),selected=reader.GetBoolean(2) });
        return groups;
    }

    [HttpPut("weekly-calculation/{patternId:long}")]
    public async Task<IActionResult> SaveWeeklyCalculation(long patternId, WeeklyCalculation request, CancellationToken token)
    {
        if(!Scope(out var company,out var user)) return Forbid();
        if(request.Period is null || request.EffectiveFrom.Year is < 2000 or > 2100) return BadRequest();
        if(request.GroupIds is { Length: >500 } || request.GroupIds?.Any(id=>id<=0)==true || request.GroupIds?.Distinct().Count()!=request.GroupIds?.Length) return BadRequest(new {message="ข้อมูลกลุ่มตารางทำงานไม่ถูกต้อง"});
        if(PeriodError(request.Period,request.EffectiveFrom) is string invalid) return BadRequest(new {message=invalid});
        await using var connection=await Open(token);
        if(!await CompanyMenuAccess.IsAllowedAsync(connection,User,"27003","EDIT",token)) return Forbid();
        await using var tx=(SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable,token);
        var code=$"WEEKLY-{patternId}";
        await using var q=new SqlCommand("""
            DECLARE @Name nvarchar(200);
            SELECT @Name=PatternName FROM dbo.TDTMRotationPattern WHERE CompanyID=@C AND RotationPatternID=@P AND RuleCode='WEEKLY' AND IsActive=1;
            IF @Name IS NULL THROW 52101,N'ไม่พบรอบประจำสัปดาห์ที่ใช้งาน',1;
            DECLARE @S bigint,@Version varchar(16);
            SELECT @S=AttendancePeriodSchemeID,@Version=CONVERT(varchar(16),RowVersion,2) FROM dbo.TDTMAttendancePeriodScheme WITH(UPDLOCK,HOLDLOCK)
              WHERE CompanyID=@C AND SchemeCode=@Code;
            IF ISNULL(@Version,'')<>ISNULL(@Expected,'') THROW 52102,N'รอบคำนวณมีการเปลี่ยนแปลง กรุณาเปิดใหม่',1;
            IF @S IS NULL BEGIN
              INSERT dbo.TDTMAttendancePeriodScheme(CompanyID,SchemeCode,SchemeName,CreateBy) VALUES(@C,@Code,@Name,@U);
              SET @S=SCOPE_IDENTITY();
            END ELSE BEGIN
              IF EXISTS(SELECT 1 FROM dbo.TDTMAttendancePeriod P WHERE P.AttendancePeriodSchemeID=@S AND P.PeriodEndDate>=@F
                AND (P.PeriodStatusCode='FINALIZED' OR EXISTS(SELECT 1 FROM dbo.TDTMAttendancePeriodBranchReview R WHERE R.AttendancePeriodID=P.AttendancePeriodID)
                OR EXISTS(SELECT 1 FROM dbo.TDTMPayrollExportBatch B WHERE B.AttendancePeriodID=P.AttendancePeriodID)))
                THROW 52103,N'งวดในช่วงนี้ปิดแล้วหรือมีการใช้งาน กรุณาเลือกวันที่เริ่มใช้หลังงวดเดิม',1;
              IF EXISTS(SELECT 1 FROM dbo.TDTMAttendancePeriodSchemeVersion WHERE AttendancePeriodSchemeID=@S AND EffectiveFrom>@F)
                THROW 52104,N'วันที่เริ่มใช้ต้องไม่ก่อนรุ่นล่าสุด',1;
              DELETE dbo.TDTMAttendancePeriod WHERE AttendancePeriodSchemeID=@S AND PeriodStartDate>=@F;
              UPDATE dbo.TDTMAttendancePeriod SET PeriodEndDate=DATEADD(day,-1,@F) WHERE AttendancePeriodSchemeID=@S AND PeriodStartDate<@F AND PeriodEndDate>=@F;
              DELETE dbo.TDTMAttendancePeriodSchemeVersion WHERE AttendancePeriodSchemeID=@S AND EffectiveFrom=@F;
              UPDATE dbo.TDTMAttendancePeriodSchemeVersion SET EffectiveTo=DATEADD(day,-1,@F) WHERE AttendancePeriodSchemeID=@S AND EffectiveTo IS NULL;
              UPDATE dbo.TDTMAttendancePeriodScheme SET UpdateDate=SYSUTCDATETIME(),UpdateBy=@U WHERE AttendancePeriodSchemeID=@S;
            END;
            SELECT @S;
            """,connection,tx);
        Add(q,"@C",SqlDbType.BigInt,company); Add(q,"@P",SqlDbType.BigInt,patternId); Add(q,"@U",SqlDbType.BigInt,user);
        Add(q,"@F",SqlDbType.Date,request.EffectiveFrom.ToDateTime(TimeOnly.MinValue));
        q.Parameters.Add("@Code",SqlDbType.VarChar,30).Value=code;
        q.Parameters.Add("@Expected",SqlDbType.VarChar,16).Value=(object?)request.RowVersion??DBNull.Value;
        try {
            var id=Convert.ToInt64(await q.ExecuteScalarAsync(token));
            var period=request.Period;
            var spec=new AttendancePeriodsController.SchemeRequest(id,code,code,null,true,period.Mode,request.EffectiveFrom,
                period.CutOffDay,null,null,null,3,7,period.Ranges,null);
            var version=await AttendancePeriodsController.InsertVersion(connection,tx,company,id,spec,period.Mode,user,token);
            if(period.Mode=="CUSTOM_CALENDAR") {
                foreach(var r in period.Ranges!) await AttendancePeriodsController.InsertPeriod(connection,tx,company,id,version.Id,
                    r.StartDate<request.EffectiveFrom?request.EffectiveFrom:r.StartDate,r.EndDate,user,token);
            } else await AttendancePeriodsController.Generate(connection,tx,company,id,version,request.EffectiveFrom,12,null,user,token);
            if(request.GroupIds is not null) {
                await using var assign=new SqlCommand("""
                    DECLARE @Selected TABLE (GroupId bigint PRIMARY KEY);
                    INSERT @Selected SELECT CONVERT(bigint,[value]) FROM OPENJSON(@Groups);
                    IF EXISTS(SELECT 1 FROM @Selected X WHERE NOT EXISTS(SELECT 1 FROM dbo.TDTMWorkScheduleGroup G WITH(UPDLOCK,HOLDLOCK)
                      WHERE G.CompanyID=@C AND G.WorkScheduleGroupID=X.GroupId AND G.IsActive=1 AND G.IsFixedWeekly=1))
                      THROW 52105,N'กลุ่มตารางทำงานไม่ใช่กลุ่มคงที่ที่ใช้งาน',1;
                    DECLARE @Changes TABLE (GroupId bigint PRIMARY KEY,SchemeId bigint NULL);
                    INSERT @Changes SELECT GroupId,@S FROM @Selected;
                    INSERT @Changes SELECT G.WorkScheduleGroupID,NULL FROM dbo.TDTMWorkScheduleGroup G
                    CROSS APPLY(SELECT TOP(1) AttendancePeriodSchemeID FROM dbo.TDTMGroupAttendancePeriod A WITH(UPDLOCK,HOLDLOCK)
                      WHERE A.CompanyID=G.CompanyID AND A.WorkScheduleGroupID=G.WorkScheduleGroupID AND A.EffectiveFrom<=@F ORDER BY A.EffectiveFrom DESC) A
                    WHERE G.CompanyID=@C AND A.AttendancePeriodSchemeID=@S AND NOT EXISTS(SELECT 1 FROM @Selected X WHERE X.GroupId=G.WorkScheduleGroupID);
                    UPDATE A SET AttendancePeriodSchemeID=X.SchemeId,CreateBy=@U FROM dbo.TDTMGroupAttendancePeriod A JOIN @Changes X ON X.GroupId=A.WorkScheduleGroupID
                      WHERE A.CompanyID=@C AND A.EffectiveFrom=@F;
                    INSERT dbo.TDTMGroupAttendancePeriod(CompanyID,WorkScheduleGroupID,EffectiveFrom,AttendancePeriodSchemeID,CreateBy)
                    SELECT @C,X.GroupId,@F,X.SchemeId,@U FROM @Changes X WHERE NOT EXISTS(SELECT 1 FROM dbo.TDTMGroupAttendancePeriod A WITH(UPDLOCK,HOLDLOCK)
                      WHERE A.CompanyID=@C AND A.WorkScheduleGroupID=X.GroupId AND A.EffectiveFrom=@F);
                    """,connection,tx);
                Add(assign,"@C",SqlDbType.BigInt,company);Add(assign,"@S",SqlDbType.BigInt,id);Add(assign,"@U",SqlDbType.BigInt,user);
                Add(assign,"@F",SqlDbType.Date,request.EffectiveFrom.ToDateTime(TimeOnly.MinValue));
                assign.Parameters.Add("@Groups",SqlDbType.NVarChar,-1).Value=System.Text.Json.JsonSerializer.Serialize(request.GroupIds);
                await assign.ExecuteNonQueryAsync(token);
            }
            await tx.CommitAsync(token);
            return NoContent();
        } catch(SqlException e) when(e.Number is >=52101 and <=52105) { return Conflict(new {message=e.Message}); }
    }
}
