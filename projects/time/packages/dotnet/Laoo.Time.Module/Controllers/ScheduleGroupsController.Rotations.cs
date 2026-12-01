using System.Data;
using System.Text.Json;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class ScheduleGroupsController
{
    private const string LatestRotation = """
 OUTER APPLY (
   SELECT TOP(1) R.WorkScheduleGroupID,R.EffectiveFrom FROM (
     SELECT CompanyID,WorkScheduleGroupID,EffectiveFrom FROM dbo.TDTMGroupShiftRotation WHERE IsActive=1
     UNION ALL
     SELECT CompanyID,WorkScheduleGroupID,PeriodStart FROM dbo.TDTMPeriodGroupShift
   ) R WHERE R.CompanyID=G.CompanyID AND R.WorkScheduleGroupID=G.WorkScheduleGroupID
   ORDER BY R.EffectiveFrom DESC
 ) LastR
 OUTER APPLY (
   SELECT P.PatternName,LastR.EffectiveFrom,
     CASE WHEN G.ShiftSequence IS NULL AND RD.IsDayOff=1 THEN N'วันหยุด' ELSE S.ShiftName END ShiftName
   FROM (SELECT LastR.WorkScheduleGroupID,LastR.EffectiveFrom WorkDate) X
""" + EffectiveScheduleSql.GroupSchedule + """
   JOIN dbo.TDTMRotationPattern P ON P.CompanyID=@C AND P.RotationPatternID=G.RotationPatternID
   LEFT JOIN dbo.TDTMShiftTemplate S ON S.CompanyID=@C AND S.ShiftTemplateID=RD.ShiftTemplateID
 ) Latest
""";

    [HttpGet("rotation-rules")]
    public async Task<IActionResult> RotationRules(DateOnly date,CancellationToken token)
    {
        if(!Scope(out var company,out _)) return Forbid();
        await using var c=await Open(token);
        if(!await Can(c,"VIEW",token)) return Forbid();
        await using var q=new SqlCommand("""
SELECT P.RotationPatternID,P.RuleCode,P.RuleAnchorDate,P.RuleIntervalDays,P.RuleBoundaries,
 V.EffectiveFrom,DATEADD(day,V.CycleDays-1,(SELECT MIN(H.EffectiveFrom) FROM dbo.TDTMRotationPatternVersion H WHERE H.CompanyID=P.CompanyID AND H.RotationPatternID=P.RotationPatternID)),V.ShiftSequence,V.EffectiveTo
FROM dbo.TDTMRotationPattern P
OUTER APPLY(SELECT TOP(1) * FROM dbo.TDTMRotationPatternVersion V WHERE V.CompanyID=P.CompanyID
 AND V.RotationPatternID=P.RotationPatternID AND V.IsActive=1 AND V.EffectiveFrom<=@D
 AND (V.EffectiveTo IS NULL OR V.EffectiveTo>=@D) ORDER BY V.EffectiveFrom DESC) V
WHERE P.CompanyID=@C AND P.IsActive=1
""",c);
        Add(q,"@C",SqlDbType.BigInt,company); Add(q,"@D",SqlDbType.Date,date.ToDateTime(TimeOnly.MinValue));
        var rows=new List<object>();
        await using var r=await q.ExecuteReaderAsync(token);
        while(await r.ReadAsync(token))
            rows.Add(new {id=r.GetInt64(0),rule=r.IsDBNull(1)?null:r.GetString(1),anchor=DateAt(r,2),
                interval=r.IsDBNull(3)?null:(int?)r.GetInt32(3),cuts=r.IsDBNull(4)?null:r.GetString(4),
                first=DateAt(r,5),last=new[]{DateAt(r,6),DateAt(r,8)}.Min(),sequence=r.IsDBNull(7)?null:JsonSerializer.Deserialize<long[]>(r.GetString(7))});
        return Ok(rows);
    }

    private static DateOnly? DateAt(SqlDataReader r,int index) =>
        r.IsDBNull(index)?null:DateOnly.FromDateTime(r.GetDateTime(index));

    public sealed record GroupRotation(long PatternId,DateOnly From,DateOnly? Until,long[] Sequence,string Reason);

    [HttpPost("{id:long}/rotation")]
    public async Task<IActionResult> SetGroupRotation(long id,GroupRotation request,CancellationToken token)
    {
        if(!Scope(out var company,out var user)) return Forbid();
        if(request.From<DateOnly.FromDateTime(DateTime.Today) || request.Until<request.From ||
           request.Sequence is not {Length: >=1 and <=4} || request.Sequence.Any(s=>s<=0) ||
           string.IsNullOrWhiteSpace(request.Reason) || request.Reason.Length>1000)
            return BadRequest(new{message="ตรวจสอบวันที่เริ่มใช้ ลำดับกะ และเหตุผล"});
        await using var c=await Open(token);
        if(!await CrudScreen(c,token) || !await Can(c,"EDIT",token) ||
           !await CompanyMenuAccess.IsAllowedAsync(c,User,"27004","EDIT",token)) return Forbid();
        await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,token);
        await using var q=new SqlCommand("""
SET NOCOUNT ON;
DECLARE @Anchor date,@Last date,@Bound date,@Seq nvarchar(200),@Version bigint,@Settings nvarchar(max);
SELECT TOP(1) @Anchor=P.RuleAnchorDate,@Last=DATEADD(day,V.CycleDays-1,(SELECT MIN(H.EffectiveFrom) FROM dbo.TDTMRotationPatternVersion H WHERE H.CompanyID=P.CompanyID AND H.RotationPatternID=P.RotationPatternID)),@Bound=V.EffectiveTo,
 @Version=V.RotationPatternVersionID,@Seq=V.ShiftSequence,
 @Settings=(SELECT P.RuleCode AS [rule],P.RuleIntervalDays AS [interval],P.RuleBoundaries AS cuts,
 JSON_QUERY(@S) AS slots FOR JSON PATH,WITHOUT_ARRAY_WRAPPER)
FROM dbo.TDTMRotationPattern P JOIN dbo.TDTMRotationPatternVersion V ON V.CompanyID=P.CompanyID AND V.RotationPatternID=P.RotationPatternID
WHERE P.CompanyID=@C AND P.RotationPatternID=@P AND P.IsActive=1 AND V.IsActive=1 AND V.EffectiveFrom<=@F
 AND (V.EffectiveTo IS NULL OR V.EffectiveTo>=@F)
 AND ((P.RuleCode='INTERVAL' AND P.RuleIntervalDays BETWEEN 1 AND 366) OR
 (P.RuleCode='MONTHLY' AND EXISTS(SELECT 1 FROM STRING_SPLIT(P.RuleBoundaries,',')) AND NOT EXISTS
 (SELECT 1 FROM STRING_SPLIT(P.RuleBoundaries,',') WHERE TRY_CONVERT(int,value) IS NULL OR TRY_CONVERT(int,value) NOT BETWEEN 1 AND 28)))
 ORDER BY V.EffectiveFrom DESC;
IF @Bound<@Last SET @Last=@Bound;
IF LEN(@Settings)>200 BEGIN SELECT N'รายละเอียดรอบยาวเกินกำหนด กรุณาตรวจสอบวันเปลี่ยนกะ'; RETURN; END;
IF @Anchor IS NULL OR @F<@Anchor OR @F>@Last OR @T>@Last OR NOT EXISTS(
 SELECT 1 FROM dbo.TDTMWorkScheduleGroup WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND IsActive=1 AND IsOnDuty=0)
 BEGIN SELECT N'วันที่อยู่นอกช่วงของรอบ หรือกลุ่มยังไม่เปิดใช้งาน'; RETURN; END;
IF @Seq IS NOT NULL AND NOT EXISTS (
 SELECT 1 FROM OPENJSON(@Seq) StartSlot
 WHERE (SELECT COUNT(*) FROM OPENJSON(@Seq))=(SELECT COUNT(*) FROM OPENJSON(@S))
 AND NOT EXISTS(SELECT 1 FROM OPENJSON(@S) Chosen JOIN OPENJSON(@Seq) Expected
 ON CONVERT(int,Expected.[key])=(CONVERT(int,Chosen.[key])+CONVERT(int,StartSlot.[key]))%(SELECT COUNT(*) FROM OPENJSON(@Seq))
 WHERE Chosen.value<>Expected.value))
 BEGIN SELECT N'ลำดับกะของรอบเปลี่ยนแล้ว กรุณาเปิดหน้ากำหนดรอบอีกครั้ง'; RETURN; END;
SET @T=COALESCE(@T,@Last);
IF EXISTS(SELECT 1 FROM dbo.TDTMAttendanceResult T JOIN dbo.TDTMWorkScheduleGroupAssignment A
 ON A.CompanyID=T.CompanyID AND A.EmployeeID=T.EmployeeID AND A.IsActive=1 AND A.EffectiveFrom<=T.WorkDate
 AND (A.EffectiveTo IS NULL OR A.EffectiveTo>=T.WorkDate)
 WHERE T.CompanyID=@C AND A.WorkScheduleGroupID=@G AND T.WorkDate BETWEEN @F AND @T)
 BEGIN SELECT N'กลุ่มมีผลลงเวลาแล้วในช่วงที่เลือก กรุณาตรวจสอบวันที่เริ่มใช้'; RETURN; END;
IF EXISTS(SELECT 1 FROM OPENJSON(@S) Q WHERE NOT EXISTS(SELECT 1 FROM dbo.TDTMShiftTemplate S
 WHERE S.CompanyID=@C AND S.ShiftTemplateID=TRY_CONVERT(bigint,Q.value) AND S.IsActive=1))
 BEGIN SELECT N'มีกะที่เลือกไม่ได้ในบริษัทนี้'; RETURN; END;
IF EXISTS(SELECT 1 FROM dbo.TDTMGroupShiftRotation WITH(UPDLOCK,HOLDLOCK)
 WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND IsActive=1 AND EffectiveFrom>=@F AND EffectiveFrom<=@T)
 BEGIN SELECT N'มีกำหนดรอบเริ่มใช้ในช่วงนี้แล้ว กรุณาตรวจสอบวันที่'; RETURN; END;
IF EXISTS(SELECT 1 FROM dbo.TDTMWorkScheduleGroupAssignment A
 JOIN dbo.TDTMEmployeeAttendancePeriodAssignment E ON E.CompanyID=A.CompanyID AND E.EmployeeID=A.EmployeeID
 JOIN dbo.TDTMAttendancePeriod P ON P.CompanyID=E.CompanyID AND P.AttendancePeriodSchemeID=E.AttendancePeriodSchemeID
 WHERE A.CompanyID=@C AND A.WorkScheduleGroupID=@G AND A.IsActive=1 AND P.PeriodStatusCode='FINALIZED'
 AND (SELECT MAX(v) FROM (VALUES(@F),(A.EffectiveFrom),(E.EffectiveFrom),(P.PeriodStartDate)) D(v))
 <=(SELECT MIN(v) FROM (VALUES(@T),(A.EffectiveTo),(E.EffectiveTo),(P.PeriodEndDate)) D(v)))
 BEGIN SELECT N'มีงวดปิดแล้วในช่วงที่เลือก กรุณาเปลี่ยนวันที่'; RETURN; END;
IF EXISTS(SELECT 1 FROM dbo.TDTMGroupShiftRotation WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND IsActive=1
 AND EffectiveFrom<@F AND (EffectiveTo IS NULL OR EffectiveTo>@T)
 AND EXISTS(SELECT 1 FROM dbo.TDTMWorkScheduleGroupAssignment A JOIN dbo.TDTMEmployeeAttendancePeriodAssignment E
 ON E.CompanyID=A.CompanyID AND E.EmployeeID=A.EmployeeID JOIN dbo.TDTMAttendancePeriod P ON P.CompanyID=E.CompanyID
 AND P.AttendancePeriodSchemeID=E.AttendancePeriodSchemeID WHERE A.CompanyID=@C AND A.WorkScheduleGroupID=@G
 AND P.PeriodStatusCode='FINALIZED' AND P.PeriodEndDate>@T))
 BEGIN SELECT N'รอบเดิมครอบคลุมงวดปิดหลังวันที่สิ้นสุด กรุณาตรวจสอบประวัติ'; RETURN; END;
UPDATE dbo.TDTMGroupShiftRotation SET EffectiveTo=DATEADD(day,-1,@F)
 WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND IsActive=1 AND EffectiveFrom<@F AND (EffectiveTo IS NULL OR EffectiveTo>=@F);
INSERT dbo.TDTMGroupShiftRotation(CompanyID,WorkScheduleGroupID,RotationPatternID,AnchorDate,EffectiveFrom,EffectiveTo,ShiftSequence,Reason,CreateBy)
 VALUES(@C,@G,@P,@Anchor,@F,@T,@Settings,@R,@U);
;WITH Dates AS (SELECT @F D UNION ALL SELECT DATEADD(day,1,D) FROM Dates WHERE D<@T)
SELECT TOP(1) N'กะที่เลือกยังไม่เริ่มใช้หรือหมดอายุในวันที่ '+CONVERT(varchar(10),X.WorkDate,103)
FROM Dates CROSS APPLY(SELECT @G WorkScheduleGroupID,D WorkDate) X
""" + EffectiveScheduleSql.GroupSchedule + """
 WHERE RD.IsDayOff=0 AND NOT EXISTS(SELECT 1 FROM dbo.TDTMShiftTemplateVersion V WHERE V.CompanyID=@C
 AND V.ShiftTemplateID=RD.ShiftTemplateID AND V.IsActive=1 AND V.EffectiveFrom<=X.WorkDate AND (V.EffectiveTo IS NULL OR V.EffectiveTo>=X.WorkDate))
 ORDER BY X.WorkDate OPTION(MAXRECURSION 0);
""",c,tx);
        Add(q,"@C",SqlDbType.BigInt,company); Add(q,"@G",SqlDbType.BigInt,id); Add(q,"@U",SqlDbType.BigInt,user);
        Add(q,"@P",SqlDbType.BigInt,request.PatternId); Add(q,"@S",SqlDbType.NVarChar,JsonSerializer.Serialize(request.Sequence),200);
        Add(q,"@F",SqlDbType.Date,request.From.ToDateTime(TimeOnly.MinValue)); Add(q,"@T",SqlDbType.Date,request.Until?.ToDateTime(TimeOnly.MinValue));
        Add(q,"@R",SqlDbType.NVarChar,request.Reason.Trim(),1000);
        if(await q.ExecuteScalarAsync(token) is string problem){await tx.RollbackAsync(token);return Conflict(new{message=problem});}
        await tx.CommitAsync(token);return NoContent();
    }

    [HttpGet("rotation-comparison")]
    public async Task<IActionResult> RotationComparison(DateOnly from,DateOnly until,CancellationToken token)
    {
        if(!Scope(out var company,out _))return Forbid();
        if(until<from || until.DayNumber-from.DayNumber>366)return BadRequest(new{message="เลือกช่วงไม่เกิน 367 วัน"});
        await using var c=await Open(token); if(!await Can(c,"VIEW",token))return Forbid();
        await using var q=new SqlCommand("""
WITH Dates AS (SELECT @F D UNION ALL SELECT DATEADD(day,1,D) FROM Dates WHERE D<@T)
SELECT X.WorkDate,WG.WorkScheduleGroupID,WG.GroupName,P.PatternName,
 CASE WHEN G.ShiftSequence IS NULL AND RD.IsDayOff=1 THEN N'วันหยุด' ELSE S.ShiftName END,PeriodIndex.PeriodNo,P.RotationPatternID
FROM dbo.TDTMWorkScheduleGroup WG CROSS JOIN Dates CROSS APPLY(SELECT WG.WorkScheduleGroupID,D WorkDate) X
""" + EffectiveScheduleSql.GroupSchedule + """
 JOIN dbo.TDTMRotationPattern P ON P.CompanyID=@C AND P.RotationPatternID=G.RotationPatternID
 LEFT JOIN dbo.TDTMShiftTemplate S ON S.CompanyID=@C AND S.ShiftTemplateID=RD.ShiftTemplateID
 WHERE WG.CompanyID=@C ORDER BY X.WorkDate,WG.GroupName,WG.WorkScheduleGroupID OPTION(MAXRECURSION 0)
""",c);
        Add(q,"@C",SqlDbType.BigInt,company); Add(q,"@F",SqlDbType.Date,from.ToDateTime(TimeOnly.MinValue)); Add(q,"@T",SqlDbType.Date,until.ToDateTime(TimeOnly.MinValue));
        var rows=new List<object>();await using var r=await q.ExecuteReaderAsync(token);
        while(await r.ReadAsync(token)) rows.Add(new{date=DateAt(r,0),id=r.GetInt64(1),name=r.GetString(2),pattern=r.GetString(3),shift=r.IsDBNull(4)?null:r.GetString(4),period=r.IsDBNull(5)?null:(int?)r.GetInt32(5),patternId=r.GetInt64(6)});
        return Ok(rows);
    }
}
