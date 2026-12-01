using System.Data;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class EmployeeSchedulesController
{
    public sealed record FixedWeeklyGroups(long PatternId, DateOnly EffectiveFrom, long[] GroupIds);

    [HttpPost("fixed-weekly-groups")]
    public async Task<IActionResult> AssignFixedWeeklyGroups(FixedWeeklyGroups request, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        if (request.PatternId <= 0 || request.EffectiveFrom < DateOnly.FromDateTime(DateTime.Today) ||
            request.GroupIds is not { Length: > 0 and <= 500 } ||
            request.GroupIds.Any(id => id <= 0) || request.GroupIds.Distinct().Count() != request.GroupIds.Length)
            return BadRequest(new { message = "กรุณาเลือกกลุ่มและวันที่เริ่มใช้ที่ถูกต้อง" });
        await using var connection = await Open(token);
        if (!await Can(connection, "EDIT", token) ||
            !await CompanyMenuAccess.IsAllowedAsync(connection, User, "27002", "EDIT", token) ||
            !await CompanyMenuAccess.IsAllowedAsync(connection, User, "27003", "EDIT", token)) return Forbid();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable, token);
        var sql = """
DECLARE @Start date, @End date, @Anchor date, @Bound date;
SELECT TOP(1) @Start=V.EffectiveFrom, @End=DATEADD(day,V.CycleDays-1,(SELECT MIN(H.EffectiveFrom) FROM dbo.TDTMRotationPatternVersion H WHERE H.CompanyID=P.CompanyID AND H.RotationPatternID=P.RotationPatternID)), @Bound=V.EffectiveTo, @Anchor=P.RuleAnchorDate
FROM dbo.TDTMRotationPattern P JOIN dbo.TDTMRotationPatternVersion V
 ON V.CompanyID=P.CompanyID AND V.RotationPatternID=P.RotationPatternID
WHERE P.CompanyID=@C AND P.RotationPatternID=@P AND P.RuleCode='WEEKLY' AND P.IsActive=1 AND V.IsActive=1
 AND V.EffectiveFrom<=@F AND (V.EffectiveTo IS NULL OR V.EffectiveTo>=@F)
ORDER BY V.EffectiveFrom DESC;
IF @Bound<@End SET @End=@Bound;
IF @Anchor IS NULL OR @F<@Start OR @F>@End
 BEGIN SELECT N'วันที่เริ่มใช้ไม่อยู่ในช่วงของรอบประจำสัปดาห์'; RETURN; END;
IF NOT EXISTS(SELECT 1 FROM dbo.TDTMWorkScheduleGroup WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND IsActive=1 AND IsOnDuty=0)
 BEGIN SELECT N'ไม่พบกลุ่มตารางทำงานที่ใช้งาน'; RETURN; END;
IF EXISTS(SELECT 1 FROM dbo.TDTMGroupShiftRotation WITH(UPDLOCK,HOLDLOCK)
 WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND IsActive=1 AND EffectiveFrom<=@End AND (EffectiveTo IS NULL OR EffectiveTo>=@F))
 OR EXISTS(SELECT 1 FROM dbo.TDTMPeriodGroupShift WITH(UPDLOCK,HOLDLOCK)
 WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND PeriodStart<=@End AND PeriodEnd>=@F)
 BEGIN SELECT N'กลุ่มนี้มีรอบในช่วงวันที่เลือกแล้ว กรุณาตรวจสอบรอบเดิม'; RETURN; END;
IF EXISTS(SELECT 1 FROM dbo.TDTMAttendanceResult R JOIN dbo.TDTMWorkScheduleGroupAssignment A
 ON A.CompanyID=R.CompanyID AND A.EmployeeID=R.EmployeeID AND A.IsActive=1 AND A.EffectiveFrom<=R.WorkDate
 AND (A.EffectiveTo IS NULL OR A.EffectiveTo>=R.WorkDate)
 WHERE R.CompanyID=@C AND A.WorkScheduleGroupID=@G AND R.WorkDate BETWEEN @F AND @End)
 BEGIN SELECT N'กลุ่มมีผลลงเวลาในช่วงที่เลือกแล้ว กรุณาตรวจสอบวันที่เริ่มใช้'; RETURN; END;
IF EXISTS(SELECT 1 FROM dbo.TDTMWorkScheduleGroupAssignment A
 JOIN dbo.TDTMEmployeeAttendancePeriodAssignment E ON E.CompanyID=A.CompanyID AND E.EmployeeID=A.EmployeeID
 JOIN dbo.TDTMAttendancePeriod P ON P.CompanyID=E.CompanyID AND P.AttendancePeriodSchemeID=E.AttendancePeriodSchemeID
 WHERE A.CompanyID=@C AND A.WorkScheduleGroupID=@G AND A.IsActive=1 AND P.PeriodStatusCode='FINALIZED'
 AND (SELECT MAX(v) FROM (VALUES(@F),(A.EffectiveFrom),(E.EffectiveFrom),(P.PeriodStartDate)) D(v))
 <=(SELECT MIN(v) FROM (VALUES(@End),(A.EffectiveTo),(E.EffectiveTo),(P.PeriodEndDate)) D(v)))
 BEGIN SELECT N'กลุ่มมีงวดปิดแล้วในช่วงที่เลือก กรุณาตรวจสอบวันที่เริ่มใช้'; RETURN; END;
INSERT dbo.TDTMGroupShiftRotation(CompanyID,WorkScheduleGroupID,RotationPatternID,AnchorDate,EffectiveFrom,EffectiveTo,IsActive,Reason,CreateBy)
VALUES(@C,@G,@P,@Anchor,@F,@End,1,N'กำหนดรอบประจำสัปดาห์',@U);
WITH Dates AS (SELECT @F AS D UNION ALL SELECT DATEADD(day,1,D) FROM Dates WHERE D<@End)
SELECT TOP(1) N'กะยังไม่เริ่มใช้หรือหมดอายุในวันที่ '+CONVERT(varchar(10),X.WorkDate,103)
FROM Dates CROSS APPLY(SELECT @G WorkScheduleGroupID,D WorkDate) X
""" + EffectiveScheduleSql.GroupSchedule + """
 WHERE RD.IsDayOff=0 AND NOT EXISTS(SELECT 1 FROM dbo.TDTMShiftTemplateVersion V WHERE V.CompanyID=@C
 AND V.ShiftTemplateID=RD.ShiftTemplateID AND V.IsActive=1 AND V.EffectiveFrom<=X.WorkDate
 AND (V.EffectiveTo IS NULL OR V.EffectiveTo>=X.WorkDate))
 ORDER BY X.WorkDate OPTION(MAXRECURSION 0);
""";
        foreach (var group in request.GroupIds.OrderBy(id => id))
        {
            await using var query = new SqlCommand(sql, connection, transaction);
            Add(query, "@C", SqlDbType.BigInt, company);
            Add(query, "@U", SqlDbType.BigInt, user);
            Add(query, "@P", SqlDbType.BigInt, request.PatternId);
            Add(query, "@G", SqlDbType.BigInt, group);
            Add(query, "@F", SqlDbType.Date, request.EffectiveFrom.ToDateTime(TimeOnly.MinValue));
            var error = await query.ExecuteScalarAsync(token);
            if (error is string message)
            {
                await transaction.RollbackAsync(token);
                return Conflict(new { message = $"กลุ่มรหัส {group}: {message}" });
            }
        }
        await transaction.CommitAsync(token);
        return NoContent();
    }
}
