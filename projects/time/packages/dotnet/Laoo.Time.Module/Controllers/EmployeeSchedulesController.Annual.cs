using System.Data;
using System.Text.Json;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class EmployeeSchedulesController
{
    public sealed record AnnualGroup(long GroupId, long?[] Days);
    public sealed record AnnualPlan(DateOnly Start, DateOnly End, AnnualGroup[] Groups, string? Name = null, bool IsActive = true);
    public sealed record AnnualPattern(DateOnly Start, DateOnly End, long?[] Days, string Name, bool IsActive = true,
        string? RuleCode = null, DateOnly? RuleAnchor = null, int? RuleInterval = null, string? RuleBoundaries = null,
        DateOnly[]? WorkYearEnds = null, long[]? ShiftSequence = null);

    [HttpPost("annual-pattern")]
    public async Task<IActionResult> CreateAnnualPattern(AnnualPattern plan, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        var count = plan.End.DayNumber - plan.Start.DayNumber + 1;
        if (plan.ShiftSequence is { Length: > 4 } || plan.ShiftSequence?.Any(id => id <= 0) == true || string.IsNullOrWhiteSpace(plan.Name) || plan.Name.Trim().Length > 150 || count is < 1 or > 2192 ||
            (plan.WorkYearEnds is null && plan.End.Year - plan.Start.Year > 2) || plan.Days?.Length != count ||
            (plan.WorkYearEnds is { } ends && (ends.Length is < 1 or > 3 || ends[^1] != plan.End ||
             ends.Where((end, i) => end < (i == 0 ? plan.Start : ends[i - 1].AddDays(1)) ||
                 end.Year < plan.Start.Year + i || end.Year > plan.Start.Year + i + 1).Any())) ||
            (plan.RuleCode != null && plan.RuleCode is not ("WEEKLY" or "INTERVAL" or "MONTHLY")) ||
            (plan.RuleCode != null && plan.RuleAnchor == null) ||
            (plan.RuleCode == "INTERVAL" && plan.RuleInterval is not (>= 1 and <= 366)) ||
            (plan.RuleCode == "MONTHLY" && (string.IsNullOrWhiteSpace(plan.RuleBoundaries) || plan.RuleBoundaries.Length > 100)))
            return BadRequest(new { message = "ตรวจสอบชื่อ วันที่ และรายการตารางทำงาน" });
        await using var c = await Open(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(c, User, "27003", "CREATE", token)) return Forbid();
        await using var tx = (SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable, token);
        var batch = Guid.NewGuid();
        var yearEnds = plan.WorkYearEnds ?? Enumerable.Range(plan.Start.Year, plan.End.Year - plan.Start.Year + 1)
            .Select(year => year == plan.End.Year ? plan.End : new DateOnly(year, 12, 31)).ToArray();
        var first = plan.Start;
        foreach (var last in yearEnds)
        {
            var days = plan.Days.Skip(first.DayNumber - plan.Start.DayNumber).Take(last.DayNumber - first.DayNumber + 1).ToArray();
            await using var cmd = new SqlCommand(AnnualPatternSql, c, tx);
            Add(cmd, "@C", SqlDbType.BigInt, company);
            Add(cmd, "@U", SqlDbType.BigInt, user);
            Add(cmd, "@F", SqlDbType.Date, first.ToDateTime(TimeOnly.MinValue));
            Add(cmd, "@T", SqlDbType.Date, last.ToDateTime(TimeOnly.MinValue));
            Add(cmd, "@Days", SqlDbType.NVarChar, JsonSerializer.Serialize(days), -1);
            Add(cmd, "@Name", SqlDbType.NVarChar, plan.Name.Trim(), 150);
            Add(cmd, "@Active", SqlDbType.Bit, plan.IsActive);
            Add(cmd, "@Batch", SqlDbType.UniqueIdentifier, batch);
            Add(cmd, "@RuleCode", SqlDbType.VarChar, plan.RuleCode, 12);
            Add(cmd, "@RuleAnchor", SqlDbType.Date, plan.RuleAnchor?.ToDateTime(TimeOnly.MinValue));
            Add(cmd, "@RuleInterval", SqlDbType.Int, plan.RuleInterval);
            Add(cmd, "@RuleBoundaries", SqlDbType.NVarChar, plan.RuleBoundaries, 100);
            Add(cmd, "@Sequence", SqlDbType.NVarChar, plan.ShiftSequence is { Length: > 0 } ? JsonSerializer.Serialize(plan.ShiftSequence) : null, 200);
            var problem = await cmd.ExecuteScalarAsync(token);
            if (problem is string message) { await tx.RollbackAsync(token); return Conflict(new { message }); }
            first = last.AddDays(1);
        }
        await tx.CommitAsync(token);
        return NoContent();
    }

    private const string AnnualPatternSql = """
SET NOCOUNT ON;
DECLARE @Calendar TABLE(DayNo int PRIMARY KEY, WorkDate date, ShiftID bigint NULL);
INSERT @Calendar SELECT CONVERT(int,[key])+1,DATEADD(day,CONVERT(int,[key]),@F),CONVERT(bigint,value) FROM OPENJSON(@Days);
IF EXISTS(SELECT 1 FROM @Calendar D WHERE ShiftID IS NOT NULL AND NOT EXISTS(
 SELECT 1 FROM dbo.TDTMShiftTemplate S JOIN dbo.TDTMShiftTemplateVersion V ON V.CompanyID=S.CompanyID AND V.ShiftTemplateID=S.ShiftTemplateID
 WHERE S.CompanyID=@C AND S.ShiftTemplateID=D.ShiftID AND S.IsActive=1 AND V.IsActive=1 AND V.EffectiveFrom<=D.WorkDate AND (V.EffectiveTo IS NULL OR V.EffectiveTo>=D.WorkDate)))
 BEGIN SELECT N'มีกะที่ยังไม่เริ่มใช้หรือหมดอายุในวันที่เลือก'; RETURN; END;
DECLARE @Pattern bigint,@Version bigint;
INSERT dbo.TDTMRotationPattern(CompanyID,PatternCode,PatternName,IsActive,CreateBy,AnnualBatchID,RuleCode,RuleAnchorDate,RuleIntervalDays,RuleBoundaries)
 VALUES(@C,LEFT(REPLACE(CONVERT(varchar(36),NEWID()),'-',''),30),LEFT(CONCAT(@Name,N' ',YEAR(@F)),150),@Active,@U,@Batch,@RuleCode,@RuleAnchor,@RuleInterval,@RuleBoundaries);
SET @Pattern=SCOPE_IDENTITY();
INSERT dbo.TDTMRotationPatternVersion(CompanyID,RotationPatternID,EffectiveFrom,EffectiveTo,CycleDays,CreateBy,ShiftSequence)
 VALUES(@C,@Pattern,@F,NULL,DATEDIFF(day,@F,@T)+1,@U,@Sequence);
SET @Version=SCOPE_IDENTITY();
INSERT dbo.TDTMRotationDay(CompanyID,RotationPatternVersionID,DayNo,IsDayOff,ShiftTemplateID,CreateBy)
 SELECT @C,@Version,DayNo,IIF(ShiftID IS NULL,1,0),ShiftID,@U FROM @Calendar;
""";

    [HttpPost("annual-plan")]
    public Task<IActionResult> Annual(AnnualPlan plan, CancellationToken token) => ProcessAnnual(plan, false, token);

    [HttpPost("annual-plan/preview")]
    public Task<IActionResult> PreviewAnnual(AnnualPlan plan, CancellationToken token) => ProcessAnnual(plan, true, token);

    private async Task<IActionResult> ProcessAnnual(AnnualPlan plan, bool preview, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        var count = plan.End.DayNumber - plan.Start.DayNumber + 1;
        if (plan.Name?.Trim().Length > 150 || count is < 1 or > 2192 || plan.End.Year - plan.Start.Year > 5 ||
            plan.Groups is not { Length: > 0 } || plan.Groups.Any(g => g is null || g.GroupId <= 0 || g.Days?.Length != count) ||
            plan.Groups.Select(g => g.GroupId).Distinct().Count() != plan.Groups.Length)
            return BadRequest(new { message = "ตรวจสอบกลุ่มและวันที่ของแผนรายปี" });
        await using var c = await Open(token);
        if (!await Can(c, "EDIT", token) ||
            !await CompanyMenuAccess.IsAllowedAsync(c, User, "27003", "CREATE", token)) return Forbid();
        await using var tx = (SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable, token);
        for (var year = plan.Start.Year; year <= plan.End.Year; year++)
        foreach (var group in plan.Groups.OrderBy(g => g.GroupId))
        {
            var first = year == plan.Start.Year ? plan.Start : new DateOnly(year, 1, 1);
            var last = year == plan.End.Year ? plan.End : new DateOnly(year, 12, 31);
            var yearDays = group.Days.Skip(first.DayNumber - plan.Start.DayNumber).Take(last.DayNumber - first.DayNumber + 1).ToArray();
            await using var cmd = new SqlCommand(AnnualSql, c, tx);
            Add(cmd, "@C", SqlDbType.BigInt, company);
            Add(cmd, "@U", SqlDbType.BigInt, user);
            Add(cmd, "@G", SqlDbType.BigInt, group.GroupId);
            Add(cmd, "@F", SqlDbType.Date, first.ToDateTime(TimeOnly.MinValue));
            Add(cmd, "@T", SqlDbType.Date, last.ToDateTime(TimeOnly.MinValue));
            Add(cmd, "@Days", SqlDbType.NVarChar, JsonSerializer.Serialize(yearDays), -1);
            Add(cmd, "@Preview", SqlDbType.Bit, preview);
            Add(cmd, "@Name", SqlDbType.NVarChar, string.IsNullOrWhiteSpace(plan.Name) ? null : plan.Name.Trim(), 150);
            Add(cmd, "@Active", SqlDbType.Bit, plan.IsActive);
            var problem = await cmd.ExecuteScalarAsync(token);
            if (problem is string message)
            {
                await tx.RollbackAsync(token);
                return Conflict(new { message });
            }
        }
        await tx.CommitAsync(token);
        return NoContent();
    }

    [HttpGet("employees/{employeeId:long}/day")]
    public async Task<IActionResult> EmployeeDay(long employeeId, [FromQuery] DateOnly date, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "VIEW", token)) return Forbid();
        const string sql = """
SELECT E.FullName, WG.GroupName, S.ShiftName, G.EffectiveFrom, G.EffectiveTo, O.Reason,
 CASE WHEN O.IsDayOff=0 AND O.ShiftTemplateID IS NULL THEN N'ยังไม่กำหนด' WHEN O.IsDayOff=1 THEN N'กำหนดวันหยุดเฉพาะบุคคล' WHEN O.IsDayOff=0 THEN N'กะเฉพาะบุคคล'
      WHEN HD.BranchHolidayID IS NOT NULL THEN N'วันหยุดสาขา' WHEN RD.IsDayOff=1 THEN N'วันหยุดตามรอบ'
      WHEN RD.ShiftTemplateID IS NOT NULL THEN N'กะตามกลุ่ม' ELSE N'ยังไม่ได้กำหนดกะ' END
""" + " " + EffectiveScheduleSql.Source + """
 JOIN dbo.TDADEmployee E ON E.EmployeeID=@E AND E.CompanyID=@C
 LEFT JOIN dbo.TDTMWorkScheduleGroup WG ON WG.CompanyID=@C AND WG.WorkScheduleGroupID=A.WorkScheduleGroupID
 LEFT JOIN dbo.TDTMShiftTemplate S ON S.CompanyID=@C AND S.ShiftTemplateID=
""" + EffectiveScheduleSql.Shift + " WHERE COALESCE(WG.IsOnDuty,0)=0";
        await using var q = new SqlCommand(sql,c);
        Add(q,"@C",SqlDbType.BigInt,company);
        Add(q,"@E",SqlDbType.BigInt,employeeId);
        Add(q,"@D",SqlDbType.Date,date.ToDateTime(TimeOnly.MinValue));
        await using var r = await q.ExecuteReaderAsync(token);
        if (!await r.ReadAsync(token)) return NotFound();
        string? Text(int i) => r.IsDBNull(i) ? null : r.GetString(i);
        string? Date(int i) => r.IsDBNull(i) ? null : r.GetDateTime(i).ToString("dd/MM/yyyy");
        return Ok(new {employee=Text(0),workGroup=Text(1),shift=Text(2),start=Date(3),end=Date(4),reason=Text(5),source=Text(6)});
    }

    private const string AnnualSql = """
SET NOCOUNT ON;
DECLARE @GroupName nvarchar(150)=(SELECT GroupName FROM dbo.TDTMWorkScheduleGroup WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND IsActive=1 AND IsOnDuty=0);
IF @GroupName IS NULL BEGIN SELECT N'ไม่พบกลุ่มตารางทำงานที่ใช้งาน'; RETURN; END;
IF EXISTS(SELECT 1 FROM dbo.TDTMGroupShiftRotation WITH(UPDLOCK,HOLDLOCK)
 WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND IsActive=1 AND EffectiveFrom<=@T AND (EffectiveTo IS NULL OR EffectiveTo>=@F))
 BEGIN SELECT CONCAT(@GroupName,N' มีรอบการลงเวลาซ้อนกับช่วงที่เลือก'); RETURN; END;

DECLARE @Calendar TABLE(DayNo int PRIMARY KEY, WorkDate date, ShiftID bigint NULL);
INSERT @Calendar SELECT CONVERT(int,[key])+1,DATEADD(day,CONVERT(int,[key]),@F),CONVERT(bigint,value) FROM OPENJSON(@Days);
IF EXISTS(SELECT 1 FROM @Calendar D WHERE ShiftID IS NOT NULL AND NOT EXISTS(
 SELECT 1 FROM dbo.TDTMShiftTemplate S JOIN dbo.TDTMShiftTemplateVersion V ON V.CompanyID=S.CompanyID AND V.ShiftTemplateID=S.ShiftTemplateID
 WHERE S.CompanyID=@C AND S.ShiftTemplateID=D.ShiftID AND S.IsActive=1 AND V.IsActive=1 AND V.EffectiveFrom<=D.WorkDate AND (V.EffectiveTo IS NULL OR V.EffectiveTo>=D.WorkDate)))
 BEGIN SELECT CONCAT(@GroupName,N' มีกะที่ยังไม่เริ่มใช้หรือหมดอายุในวันที่จัดตาราง'); RETURN; END;
IF EXISTS(SELECT 1 FROM @Calendar D
 JOIN dbo.TDTMWorkScheduleGroupAssignment G ON G.CompanyID=@C AND G.WorkScheduleGroupID=@G AND G.IsActive=1 AND G.EffectiveFrom<=D.WorkDate AND (G.EffectiveTo IS NULL OR G.EffectiveTo>=D.WorkDate)
 JOIN dbo.TDTMEmployeeAttendancePeriodAssignment A ON A.CompanyID=G.CompanyID AND A.EmployeeID=G.EmployeeID AND A.EffectiveFrom<=D.WorkDate AND (A.EffectiveTo IS NULL OR A.EffectiveTo>=D.WorkDate)
 JOIN dbo.TDTMAttendancePeriod P ON P.CompanyID=@C AND P.AttendancePeriodSchemeID=A.AttendancePeriodSchemeID AND D.WorkDate BETWEEN P.PeriodStartDate AND P.PeriodEndDate AND P.PeriodStatusCode='FINALIZED')
 BEGIN SELECT CONCAT(@GroupName,N' มีพนักงานที่ปิดงวดเวลาแล้วในช่วงที่เลือก'); RETURN; END;
IF @Preview=1 RETURN;
DECLARE @Pattern bigint,@Version bigint;
INSERT dbo.TDTMRotationPattern(CompanyID,PatternCode,PatternName,IsActive,CreateBy)
 VALUES(@C,LEFT(REPLACE(CONVERT(varchar(36),NEWID()),'-',''),30),LEFT(CASE WHEN @Name IS NULL THEN CONCAT(@GroupName,N' ',CONVERT(char(10),@F,23),N' – ',CONVERT(char(10),@T,23)) ELSE CONCAT(@Name,N' - ',@GroupName) END,150),@Active,@U);
SET @Pattern=SCOPE_IDENTITY();
INSERT dbo.TDTMRotationPatternVersion(CompanyID,RotationPatternID,EffectiveFrom,EffectiveTo,CycleDays,CreateBy)
 VALUES(@C,@Pattern,@F,NULL,DATEDIFF(day,@F,@T)+1,@U);
SET @Version=SCOPE_IDENTITY();
INSERT dbo.TDTMRotationDay(CompanyID,RotationPatternVersionID,DayNo,IsDayOff,ShiftTemplateID,CreateBy)
 SELECT @C,@Version,DayNo,IIF(ShiftID IS NULL,1,0),ShiftID,@U FROM @Calendar;
INSERT dbo.TDTMGroupShiftRotation(CompanyID,WorkScheduleGroupID,RotationPatternID,AnchorDate,EffectiveFrom,EffectiveTo,Reason,CreateBy)
 VALUES(@C,@G,@Pattern,@F,@F,@T,N'สร้างตารางกะรายปี',@U);
""";
}
