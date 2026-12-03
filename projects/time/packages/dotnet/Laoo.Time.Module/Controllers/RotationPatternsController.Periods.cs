using System.Data;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class RotationPatternsController
{
    public sealed record PeriodChange(long GroupId,long? ShiftId,string? Version);
    public sealed record PeriodSave(DateOnly Start,DateOnly End,List<PeriodChange> Changes);

    [HttpGet("{id:long}/period-counts")]
    public async Task<IActionResult> PeriodCounts(long id, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c,"VIEW",token)) return Forbid();
        var editable = await Can(c,"EDIT",token) && await CrudScreen(c,token)
            && await CompanyMenuAccess.IsAllowedAsync(c,User,"27004","EDIT",token);
        await using var q = new SqlCommand("""
SELECT A.PeriodStart, COUNT(*) FROM dbo.TDTMPeriodGroupShift A JOIN dbo.TDTMWorkScheduleGroup G ON G.CompanyID=A.CompanyID AND G.WorkScheduleGroupID=A.WorkScheduleGroupID AND G.IsOnDuty=0 AND G.IsFixedWeekly=0
WHERE A.CompanyID=@C AND RotationPatternID=@P GROUP BY PeriodStart
""",c);
        Add(q,"@C",SqlDbType.BigInt,company);
        Add(q,"@P",SqlDbType.BigInt,id);
        var counts = new Dictionary<string,int>();
        await using var reader = await q.ExecuteReaderAsync(token);
        while(await reader.ReadAsync(token)) counts[reader.GetDateTime(0).ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture)] = reader.GetInt32(1);
        return Ok(new { editable, counts });
    }

    [HttpGet("{id:long}/period-groups")]
    public async Task<IActionResult> PeriodGroups(long id,DateOnly start,DateOnly end,CancellationToken token)
    {
        if(!Scope(out var company,out _))return Forbid();
        await using var c=await Open(token);
        if(!await Can(c,"VIEW",token))return Forbid();
        await using var q=new SqlCommand("""
SELECT G.WorkScheduleGroupID,G.GroupName,A.ShiftTemplateID,CONVERT(varchar(16),A.RowVersion,2),S.ShiftName
FROM dbo.TDTMWorkScheduleGroup G LEFT JOIN dbo.TDTMPeriodGroupShift A ON A.CompanyID=G.CompanyID AND A.WorkScheduleGroupID=G.WorkScheduleGroupID
 AND A.RotationPatternID=@P AND A.PeriodStart=@F AND A.PeriodEnd=@T
LEFT JOIN dbo.TDTMShiftTemplate S ON S.CompanyID=G.CompanyID AND S.ShiftTemplateID=A.ShiftTemplateID
WHERE G.CompanyID=@C AND G.IsOnDuty=0 AND G.IsFixedWeekly=0 AND (G.IsActive=1 OR A.WorkScheduleGroupID IS NOT NULL)
ORDER BY G.GroupName,G.WorkScheduleGroupID
""",c);
        BindPeriod(q,company,id,start,end);
        var rows=new List<object>();
        await using var r=await q.ExecuteReaderAsync(token);
        while(await r.ReadAsync(token))rows.Add(new {id=r.GetInt64(0),name=r.GetString(1),shiftId=r.IsDBNull(2)?null:(long?)r.GetInt64(2),
            version=r.IsDBNull(3)?null:r.GetString(3),shiftName=r.IsDBNull(4)?null:r.GetString(4)});
        return Ok(rows);
    }

    private static void BindPeriod(SqlCommand q,long company,long pattern,DateOnly start,DateOnly end)
    {
        Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@P",SqlDbType.BigInt,pattern);
        Add(q,"@F",SqlDbType.Date,start.ToDateTime(TimeOnly.MinValue));Add(q,"@T",SqlDbType.Date,end.ToDateTime(TimeOnly.MinValue));
    }

    [HttpPut("{id:long}/period-groups")]
    public Task<IActionResult> SavePeriodGroups(long id,PeriodSave input,CancellationToken token) => SavePeriods(id,new List<PeriodSave>{input},token);

    [HttpPut("{id:long}/period-groups/batch")]
    public Task<IActionResult> SavePeriodGroupsBatch(long id,List<PeriodSave> periods,CancellationToken token) => SavePeriods(id,periods,token);

    private async Task<IActionResult> SavePeriods(long id,List<PeriodSave> periods,CancellationToken token)
    {
        if(!Scope(out var company,out var user))return Forbid();
        if(periods is not {Count:>0 and <=366} || periods.Select(p=>p.Start).Distinct().Count()!=periods.Count ||
           periods.Any(input=>input.End<input.Start || input.End.DayNumber-input.Start.DayNumber>=366 || input.Changes is not {Count:>0} ||
           input.Changes.Select(x=>x.GroupId).Distinct().Count()!=input.Changes.Count))return BadRequest();
        await using var c=await Open(token);
        if(!await CrudScreen(c,token)||!await Can(c,"EDIT",token)||
           !await CompanyMenuAccess.IsAllowedAsync(c,User,"27004","EDIT",token))return Forbid();
        await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,token);
        foreach(var input in periods.OrderBy(p=>p.Start)){
        await using var rule=new SqlCommand("""
SELECT P.RuleCode,P.RuleAnchorDate,P.RuleIntervalDays,P.RuleBoundaries,MIN(V.EffectiveFrom),
 (SELECT TOP(1) CycleDays FROM dbo.TDTMRotationPatternVersion WHERE CompanyID=@C AND RotationPatternID=@P AND IsActive=1 ORDER BY EffectiveFrom DESC)
FROM dbo.TDTMRotationPattern P JOIN dbo.TDTMRotationPatternVersion V ON V.CompanyID=P.CompanyID AND V.RotationPatternID=P.RotationPatternID
WHERE P.CompanyID=@C AND P.RotationPatternID=@P AND P.IsActive=1
GROUP BY P.RuleCode,P.RuleAnchorDate,P.RuleIntervalDays,P.RuleBoundaries
""",c,tx);
        BindPeriod(rule,company,id,input.Start,input.End);
        await using(var r=await rule.ExecuteReaderAsync(token)){
            if(!await r.ReadAsync(token)||r.IsDBNull(0)||r.IsDBNull(1)||r.IsDBNull(5))return Conflict(new{message="ข้อมูลรอบไม่ครบ"});
            var first=DateOnly.FromDateTime(r.GetDateTime(4));var anchor=DateOnly.FromDateTime(r.GetDateTime(1));
            var last=first.AddDays(r.GetInt32(5)-1);
            bool valid=false;
            if(input.Start>=first && input.Start>=anchor && input.End<=last){
                int n=r.IsDBNull(2)?0:r.GetInt32(2);
                var cuts=(r.IsDBNull(3)?"":r.GetString(3)).Split(',').Select(v=>int.TryParse(v,out var k)?k:0).ToHashSet();
                if(r.GetString(0)=="INTERVAL" && n is >=1 and <=366)
                    valid=(input.Start.DayNumber-anchor.DayNumber)%n==0 && input.End.DayNumber==Math.Min(last.DayNumber,input.Start.DayNumber+n-1);
                if(r.GetString(0)=="MONTHLY" && cuts.All(x=>x is >=1 and <=28) && (input.Start==anchor||cuts.Contains(input.Start.Day))){
                    var next=input.Start.AddDays(1);while(next<=last&&!cuts.Contains(next.Day))next=next.AddDays(1);
                    valid=input.End==next.AddDays(-1);
                }
            }
            if(!valid)return Conflict(new{message="ช่วงวันที่ของรอบเปลี่ยนแล้ว กรุณาเปิดรายการใหม่"});
        }
        foreach(var x in input.Changes.OrderBy(x=>x.GroupId)){
            await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDTMWorkScheduleGroup WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND IsOnDuty=0 AND (IsActive=1 OR @S IS NULL))
 BEGIN SELECT N'ไม่พบกลุ่มที่ใช้งานได้'; RETURN; END;
IF EXISTS(SELECT 1 FROM dbo.TDTMPeriodGroupShift WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND PeriodStart<=@T AND PeriodEnd>=@F
 AND (RotationPatternID<>@P OR PeriodStart<>@F OR PeriodEnd<>@T))
 BEGIN
 SELECT TOP(1) CONCAT(N'กลุ่ม ',G.GroupName,N' ช่วงที่กำลังกำหนด ',CONVERT(varchar(10),@F,103),
 N' – ',CONVERT(varchar(10),@T,103),N' ซ้อนกับรอบ ',P.PatternName,N' ช่วง ',
 CONVERT(varchar(10),A.PeriodStart,103),N' – ',CONVERT(varchar(10),A.PeriodEnd,103),
 N' กะ ',S.ShiftName,N' กรุณาตรวจสอบและแก้ไขช่วงที่ซ้อนก่อนบันทึก')
 FROM dbo.TDTMPeriodGroupShift A WITH(UPDLOCK,HOLDLOCK)
 JOIN dbo.TDTMWorkScheduleGroup G ON G.CompanyID=A.CompanyID AND G.WorkScheduleGroupID=A.WorkScheduleGroupID
 JOIN dbo.TDTMRotationPattern P ON P.CompanyID=A.CompanyID AND P.RotationPatternID=A.RotationPatternID
 JOIN dbo.TDTMShiftTemplate S ON S.CompanyID=A.CompanyID AND S.ShiftTemplateID=A.ShiftTemplateID
 WHERE A.CompanyID=@C AND A.WorkScheduleGroupID=@G AND A.PeriodStart<=@T AND A.PeriodEnd>=@F
 AND (A.RotationPatternID<>@P OR A.PeriodStart<>@F OR A.PeriodEnd<>@T)
 ORDER BY A.PeriodStart,A.RotationPatternID;
 RETURN; END;
DECLARE @Old varchar(16)=(SELECT CONVERT(varchar(16),RowVersion,2) FROM dbo.TDTMPeriodGroupShift WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND PeriodStart=@F);
IF ISNULL(@Old,'')<>ISNULL(@RV,'') BEGIN SELECT N'ข้อมูลถูกแก้ไขแล้ว กรุณาเปิดช่วงวันที่ใหม่'; RETURN; END;
IF EXISTS(SELECT 1 FROM dbo.TDTMWorkScheduleGroupAssignment A JOIN dbo.VWTMEffectivePeriodAssignment E ON E.EmployeeID=A.EmployeeID AND E.CompanyID=A.CompanyID
 JOIN dbo.TDTMAttendancePeriod P ON P.CompanyID=@C AND P.AttendancePeriodSchemeID=E.AttendancePeriodSchemeID AND P.PeriodStatusCode='FINALIZED'
 WHERE A.CompanyID=@C AND A.IsActive=1 AND A.WorkScheduleGroupID=@G AND
 (SELECT MAX(d) FROM (VALUES(@F),(A.EffectiveFrom),(E.EffectiveFrom),(P.PeriodStartDate)) V(d)) <=
 (SELECT MIN(d) FROM (VALUES(@T),(A.EffectiveTo),(E.EffectiveTo),(P.PeriodEndDate)) V(d)))
 OR EXISTS(SELECT 1 FROM dbo.TDTMAttendanceResult R JOIN dbo.TDTMWorkScheduleGroupAssignment A ON A.CompanyID=R.CompanyID AND A.EmployeeID=R.EmployeeID AND A.IsActive=1 AND A.EffectiveFrom<=R.WorkDate AND (A.EffectiveTo IS NULL OR A.EffectiveTo>=R.WorkDate)
 WHERE R.CompanyID=@C AND A.WorkScheduleGroupID=@G AND R.WorkDate BETWEEN @F AND @T)
 BEGIN SELECT N'ช่วงนี้มีผลลงเวลาหรือปิดงวดแล้ว กรุณาตรวจสอบวันมีผล'; RETURN; END;
IF @S IS NOT NULL BEGIN
 DECLARE @D date=@F;
 WHILE @D<=@T BEGIN
 IF NOT EXISTS(SELECT 1 FROM dbo.TDTMShiftTemplate S JOIN dbo.TDTMShiftTemplateVersion V ON V.CompanyID=S.CompanyID AND V.ShiftTemplateID=S.ShiftTemplateID
 WHERE S.CompanyID=@C AND S.ShiftTemplateID=@S AND S.IsActive=1 AND V.IsActive=1 AND V.EffectiveFrom<=@D AND (V.EffectiveTo IS NULL OR V.EffectiveTo>=@D))
 BEGIN SELECT N'กะยังไม่เริ่มใช้หรือหมดอายุในวันที่ '+CONVERT(varchar(10),@D,103); RETURN; END;
 SET @D=DATEADD(day,1,@D); END;
END;
IF @S IS NULL DELETE dbo.TDTMPeriodGroupShift WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND PeriodStart=@F;
ELSE IF @Old IS NULL INSERT dbo.TDTMPeriodGroupShift(CompanyID,WorkScheduleGroupID,RotationPatternID,PeriodStart,PeriodEnd,ShiftTemplateID,UpdateBy) VALUES(@C,@G,@P,@F,@T,@S,@U);
ELSE UPDATE dbo.TDTMPeriodGroupShift SET ShiftTemplateID=@S,UpdateBy=@U,UpdateDate=SYSDATETIME() WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND PeriodStart=@F;
""",c,tx);
            BindPeriod(q,company,id,input.Start,input.End);Add(q,"@G",SqlDbType.BigInt,x.GroupId);Add(q,"@S",SqlDbType.BigInt,x.ShiftId);
            Add(q,"@U",SqlDbType.BigInt,user);Add(q,"@RV",SqlDbType.VarChar,x.Version,16);
            if(await q.ExecuteScalarAsync(token) is string problem){await tx.RollbackAsync(token);return Conflict(new{message=problem});}
        }
        }
        await tx.CommitAsync(token);return NoContent();
    }
}
