using System.Data;
using System.Globalization;
using System.Security.Claims;
using System.Text.Json;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooTimeModule.Controllers;

[ApiController]
[Authorize]
[Route("api/time/branch-holidays")]
public sealed class BranchHolidaysController(IConfiguration configuration) : ControllerBase
{
    private const string Menu = "28007";
    public sealed record SaveRequest(long BranchId, DateOnly HolidayDate, string HolidayName, string? RowVersion);
    public sealed record RecalculateRequest(long BranchId, DateOnly WorkDate);
    public sealed record CopyRequest(int Year, long SourceBranchId, long TargetBranchId);

    private const string LockedExpression = """
YEAR(H.HolidayDate)<YEAR(SYSDATETIME()) AND EXISTS(
 SELECT 1 FROM dbo.TDTMEmployeeAttendancePeriodAssignment A
 JOIN dbo.TDTMAttendancePeriod P ON P.CompanyID=A.CompanyID AND P.AttendancePeriodSchemeID=A.AttendancePeriodSchemeID
 OUTER APPLY (SELECT TOP(1) O.HomeBranchID FROM dbo.TDADEmployeeOrganizationAssignment O
  WHERE O.CompanyID=A.CompanyID AND O.EmployeeID=A.EmployeeID AND O.IsActive=1
   AND O.EffectiveFrom<=H.HolidayDate AND (O.EffectiveTo IS NULL OR O.EffectiveTo>=H.HolidayDate)
  ORDER BY O.EffectiveFrom DESC,O.EmployeeOrganizationAssignmentID DESC) B
 WHERE A.CompanyID=H.CompanyID AND B.HomeBranchID=H.BranchID
  AND A.EffectiveFrom<=H.HolidayDate AND (A.EffectiveTo IS NULL OR A.EffectiveTo>=H.HolidayDate)
  AND H.HolidayDate BETWEEN P.PeriodStartDate AND P.PeriodEndDate AND P.PeriodStatusCode='FINALIZED')
""";

    [HttpGet]
    public async Task<IActionResult> List(long? branchId, string? search, int? year, int page = 1, int pageSize = 30, CancellationToken token = default)
    {
        if (!Scope(out var company, out _)) return Forbid();
        if (page < 1 || pageSize is < 1 or > 100 || (year.HasValue && (year < DateTime.Now.Year-10 || year > DateTime.Now.Year+1))) return BadRequest();
        await using var c = await Open(token);
        if (!await Allowed(c, "VIEW", token)) return Forbid();
        const string from = """
FROM dbo.TDTMBranchHoliday H JOIN dbo.TDADBranch B ON B.CompanyID=H.CompanyID AND B.BranchID=H.BranchID
WHERE H.CompanyID=@C AND H.IsActive=1 AND (@B IS NULL OR H.BranchID=@B)
 AND (@Y IS NULL OR (H.HolidayDate>=DATEFROMPARTS(@Y,1,1) AND H.HolidayDate<DATEFROMPARTS(@Y+1,1,1)))
 AND (@S IS NULL OR H.HolidayName LIKE N'%'+@S+N'%' OR CONVERT(varchar(10),H.HolidayDate,103) LIKE N'%'+@S+N'%')
""";
        await using var count = new SqlCommand("SELECT COUNT_BIG(*) " + from, c);
        BindList(count, company, branchId, search,year);
        var total = Convert.ToInt64(await count.ExecuteScalarAsync(token));
        await using var q = new SqlCommand("SELECT H.BranchHolidayID,H.BranchID,B.BranchNameTH,H.HolidayDate,H.HolidayName,CONVERT(varchar(16),CAST(H.RowVersion AS varbinary(8)),2),CASE WHEN " + LockedExpression + " THEN 1 ELSE 0 END " + from + " ORDER BY H.HolidayDate DESC,B.BranchNameTH,H.BranchHolidayID OFFSET @O ROWS FETCH NEXT @N ROWS ONLY", c);
        BindList(q, company, branchId, search,year); Add(q,"@O",SqlDbType.Int,(page-1)*pageSize); Add(q,"@N",SqlDbType.Int,pageSize);
        var items = new List<object>();
        await using var r = await q.ExecuteReaderAsync(token);
        while (await r.ReadAsync(token)) items.Add(new { id=r.GetInt64(0),branchId=r.GetInt64(1),branchName=r.GetString(2),holidayDate=DateOnly.FromDateTime(r.GetDateTime(3)),holidayName=r.GetString(4),rowVersion=r.GetString(5),isLocked=r.GetInt32(6)==1 });
        return Ok(new { total,page,pageSize,items });
    }

    [HttpPost]
    public Task<IActionResult> Create(SaveRequest request, CancellationToken token) => Save(null,request,token);
    [HttpPut("{id:long}")]
    public Task<IActionResult> Update(long id, SaveRequest request, CancellationToken token) => Save(id,request,token);

    private async Task<IActionResult> Save(long? id, SaveRequest x, CancellationToken token)
    {
        if (!Scope(out var company,out var user)) return Forbid();
        var name=x.HolidayName?.Trim();
        if (x.BranchId<=0 || x.HolidayDate==default || string.IsNullOrEmpty(name) || name.Length>200 || (id.HasValue && !Version(x.RowVersion)))
            return BadRequest(new { message="กรุณาระบุสาขา วันที่ และชื่อวันหยุดให้ถูกต้อง" });
        await using var c=await Open(token);
        if (!await Allowed(c,id.HasValue ? "EDIT" : "CREATE",token)) return Forbid();
        await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,token);
        try {
            await using var branch=new SqlCommand("SELECT COUNT_BIG(*) FROM dbo.TDADBranch WHERE CompanyID=@C AND BranchID=@B AND IsActive=1",c,tx);
            Add(branch,"@C",SqlDbType.BigInt,company);Add(branch,"@B",SqlDbType.BigInt,x.BranchId);
            if (Convert.ToInt64(await branch.ExecuteScalarAsync(token))!=1) { await tx.RollbackAsync(token); return BadRequest(new {message="ไม่พบสาขาที่ใช้งานได้"}); }
            var before=await Existing(c,tx,company,id,token);
            if(id.HasValue && (before is null || before.Value.Version!=x.RowVersion)) { await tx.RollbackAsync(token); return Conflict(new {message="ข้อมูลถูกแก้ไขแล้ว กรุณาโหลดใหม่"}); }
            if (before is not null && before.Value.Branch!=x.BranchId) { await tx.RollbackAsync(token); return BadRequest(new {message="ไม่สามารถเปลี่ยนสาขาของรายการเดิม"}); }
            if (id.HasValue && (await IsLocked(c,tx,company,x.BranchId,before!.Value.Date,token) || await IsLocked(c,tx,company,x.BranchId,x.HolidayDate,token))) { await tx.RollbackAsync(token); return Conflict(new {message="ไม่สามารถแก้ไขวันหยุดในปีย้อนหลังที่ปิดงวดแล้ว"}); }
            var sql=id.HasValue
                ? "UPDATE dbo.TDTMBranchHoliday SET HolidayDate=@D,HolidayName=@Name,UpdateDate=SYSUTCDATETIME(),UpdateBy=@U OUTPUT INSERTED.BranchHolidayID WHERE CompanyID=@C AND BranchHolidayID=@ID AND IsActive=1 AND RowVersion=CONVERT(binary(8),@V,2)"
                : "INSERT dbo.TDTMBranchHoliday(CompanyID,BranchID,HolidayDate,HolidayName,CreateBy) OUTPUT INSERTED.BranchHolidayID VALUES(@C,@B,@D,@Name,@U)";
            await using var q=new SqlCommand(sql,c,tx); Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@B",SqlDbType.BigInt,x.BranchId);Add(q,"@D",SqlDbType.Date,x.HolidayDate.ToDateTime(TimeOnly.MinValue));Add(q,"@Name",SqlDbType.NVarChar,name,200);Add(q,"@U",SqlDbType.BigInt,user);
            if(id.HasValue){Add(q,"@ID",SqlDbType.BigInt,id);Add(q,"@V",SqlDbType.VarChar,x.RowVersion,16);}
            var saved=await q.ExecuteScalarAsync(token); if(saved is null){await tx.RollbackAsync(token);return Conflict(new {message="ข้อมูลถูกแก้ไขแล้ว กรุณาโหลดใหม่"});}
            var savedId=Convert.ToInt64(saved);
            await Audit(c,tx,company,savedId,id.HasValue?"UPDATE":"CREATE",before is null?null:new {before.Value.Branch,before.Value.Date,before.Value.Name},new {x.BranchId,x.HolidayDate,HolidayName=name},user,token);
            await tx.CommitAsync(token);
            var dates = before is not null && before.Value.Date != x.HolidayDate
                ? $"{FormatDate(before.Value.Date)} และ {FormatDate(x.HolidayDate)}"
                : FormatDate(x.HolidayDate);
            return Ok(new { id=savedId, notice=$"วันที่ได้รับผลกระทบ {dates}: หากมีผลเวลาในงวดเปิด กรุณาตรวจสอบและคำนวณใหม่ ผลงวดปิดคงเดิม" });
        } catch(SqlException e) when(e.Number is 2601 or 2627) { await tx.RollbackAsync(token);return Conflict(new {message="สาขานี้มีวันหยุดวันที่เลือกแล้ว"}); }
    }

    [HttpDelete("{id:long}")]
    public async Task<IActionResult> Delete(long id,string? rowVersion,CancellationToken token)
    {
        if(!Scope(out var company,out var user))return Forbid();
        if(!Version(rowVersion))return BadRequest(new {message="ไม่พบ Version ของข้อมูล กรุณาโหลดใหม่"});
        await using var c=await Open(token);if(!await Allowed(c,"DELETE",token))return Forbid();
        await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,token);
        var before=await Existing(c,tx,company,id,token);
        if(before is null || before.Value.Version!=rowVersion){await tx.RollbackAsync(token);return Conflict(new {message="ข้อมูลถูกแก้ไขแล้ว กรุณาโหลดใหม่"});}
        if(await IsLocked(c,tx,company,before.Value.Branch,before.Value.Date,token)){await tx.RollbackAsync(token);return Conflict(new {message="ไม่สามารถลบวันหยุดในปีย้อนหลังที่ปิดงวดแล้ว"});}
        await using var q=new SqlCommand("UPDATE dbo.TDTMBranchHoliday SET IsActive=0,UpdateDate=SYSUTCDATETIME(),UpdateBy=@U WHERE CompanyID=@C AND BranchHolidayID=@ID AND RowVersion=CONVERT(binary(8),@V,2)",c,tx);
        Add(q,"@U",SqlDbType.BigInt,user);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@ID",SqlDbType.BigInt,id);Add(q,"@V",SqlDbType.VarChar,rowVersion,16);
        if(await q.ExecuteNonQueryAsync(token)!=1){await tx.RollbackAsync(token);return Conflict();}
        await Audit(c,tx,company,id,"DELETE",new {before.Value.Branch,before.Value.Date,before.Value.Name},null,user,token);await tx.CommitAsync(token);
        return Ok(new {notice=$"วันที่ได้รับผลกระทบ {FormatDate(before.Value.Date)}: หากมีผลเวลาในงวดเปิด กรุณาตรวจสอบและคำนวณใหม่ ผลงวดปิดคงเดิม"});
    }

    [HttpPost("copy")]
    public async Task<IActionResult> Copy(CopyRequest x, CancellationToken token)
    {
        if(!Scope(out var company,out var user)) return Forbid();
        if(x.Year<DateTime.Now.Year || x.Year>DateTime.Now.Year+1 || x.SourceBranchId<=0 || x.TargetBranchId<=0 || x.SourceBranchId==x.TargetBranchId)
            return BadRequest(new {message="กรุณาเลือกปีปัจจุบันหรือปีหน้า และเลือกสาขาที่ต่างกัน"});
        await using var c=await Open(token);
        if(!await Allowed(c,"CREATE",token)) return Forbid();
        await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,token);
        try {
            await using var b=new SqlCommand("SELECT COUNT_BIG(*) FROM dbo.TDADBranch WHERE CompanyID=@C AND IsActive=1 AND BranchID IN (@S,@T)",c,tx);
            Add(b,"@C",SqlDbType.BigInt,company);Add(b,"@S",SqlDbType.BigInt,x.SourceBranchId);Add(b,"@T",SqlDbType.BigInt,x.TargetBranchId);
            if(Convert.ToInt64(await b.ExecuteScalarAsync(token))!=2){await tx.RollbackAsync(token);return BadRequest(new {message="ไม่พบสาขาที่ใช้งานได้"});}
            var source=new List<(DateOnly Date,string Name)>();
            await using(var q=new SqlCommand("SELECT HolidayDate,HolidayName FROM dbo.TDTMBranchHoliday WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND BranchID=@S AND IsActive=1 AND HolidayDate>=DATEFROMPARTS(@Y,1,1) AND HolidayDate<DATEFROMPARTS(@Y+1,1,1) ORDER BY HolidayDate",c,tx)) {
                Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@S",SqlDbType.BigInt,x.SourceBranchId);Add(q,"@Y",SqlDbType.Int,x.Year);
                await using var r=await q.ExecuteReaderAsync(token);while(await r.ReadAsync(token))source.Add((DateOnly.FromDateTime(r.GetDateTime(0)),r.GetString(1)));
            }
            int created=0,skipped=0;
            foreach(var item in source){
                await using var q=new SqlCommand("INSERT dbo.TDTMBranchHoliday(CompanyID,BranchID,HolidayDate,HolidayName,CreateBy) OUTPUT INSERTED.BranchHolidayID SELECT @C,@T,@D,@N,@U WHERE NOT EXISTS(SELECT 1 FROM dbo.TDTMBranchHoliday WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND BranchID=@T AND HolidayDate=@D AND IsActive=1)",c,tx);
                Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@T",SqlDbType.BigInt,x.TargetBranchId);Add(q,"@D",SqlDbType.Date,item.Date.ToDateTime(TimeOnly.MinValue));Add(q,"@N",SqlDbType.NVarChar,item.Name,200);Add(q,"@U",SqlDbType.BigInt,user);
                var id=await q.ExecuteScalarAsync(token);if(id is null){skipped++;continue;}
                await Audit(c,tx,company,Convert.ToInt64(id),"CREATE",null,new {BranchId=x.TargetBranchId,HolidayDate=item.Date,HolidayName=item.Name,SourceBranchId=x.SourceBranchId},user,token);created++;
            }
            await tx.CommitAsync(token);return Ok(new {created,skipped,total=source.Count});
        } catch {await tx.RollbackAsync(token);throw;}
    }

    [HttpPost("recalculate")]
    public async Task<IActionResult> Recalculate(RecalculateRequest request,CancellationToken token)
    {
        if (!Scope(out var company,out var user)) return Forbid();
        if (request.BranchId<=0) return BadRequest(new {message="กรุณาเลือกสาขา"});
        await using var c=await Open(token);
        if(!await Allowed(c,"EDIT",token)) return Forbid();
        await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,token);
        try {
            await using var q=new SqlCommand("""
SELECT DISTINCT R.EmployeeID
FROM dbo.TDTMAttendanceResult R
JOIN dbo.TDADEmployee E ON E.CompanyID=R.CompanyID AND E.EmployeeID=R.EmployeeID AND E.IsActive=1
OUTER APPLY (SELECT TOP(1) HomeBranchID FROM dbo.TDADEmployeeOrganizationAssignment
 WHERE CompanyID=R.CompanyID AND EmployeeID=R.EmployeeID AND IsActive=1 AND EffectiveFrom<=@D
 AND (EffectiveTo IS NULL OR EffectiveTo>=@D) ORDER BY EffectiveFrom DESC,EmployeeOrganizationAssignmentID DESC) HB
WHERE R.CompanyID=@C AND R.WorkDate=@D AND R.IsCurrent=1 AND HB.HomeBranchID=@B
AND NOT EXISTS(SELECT 1 FROM dbo.TDTMEmployeeAttendancePeriodAssignment A
 JOIN dbo.TDTMAttendancePeriod P WITH(UPDLOCK,HOLDLOCK) ON P.CompanyID=A.CompanyID AND P.AttendancePeriodSchemeID=A.AttendancePeriodSchemeID
 WHERE A.CompanyID=R.CompanyID AND A.EmployeeID=R.EmployeeID AND A.EffectiveFrom<=@D AND (A.EffectiveTo IS NULL OR A.EffectiveTo>=@D)
 AND @D BETWEEN P.PeriodStartDate AND P.PeriodEndDate AND P.PeriodStatusCode='FINALIZED')
AND (EXISTS(SELECT 1 FROM dbo.TDADUser U WHERE U.CompanyID=@C AND U.UserID=@U AND U.IsActive=1 AND U.IsCompanyAdmin=1)
 OR EXISTS(SELECT 1 FROM dbo.TDTMEmployeeDataScopeGrant G WHERE G.CompanyID=@C AND G.IsActive=1
 AND (G.UserID=@U OR G.RoleGroupID IN(SELECT ERG.RoleGroupID FROM dbo.TDADUserEmployee UE
 JOIN dbo.TDADEmployeeRoleGroup ERG ON ERG.EmployeeID=UE.EmployeeID AND ERG.IsActive=1
 AND ERG.EffectiveFrom<=CONVERT(date,SYSDATETIME()) AND (ERG.EffectiveTo IS NULL OR ERG.EffectiveTo>=CONVERT(date,SYSDATETIME()))
 WHERE UE.CompanyID=@C AND UE.UserID=@U AND UE.IsActive=1))
 AND G.EffectiveFrom<=SYSDATETIME() AND (G.EffectiveTo IS NULL OR G.EffectiveTo>SYSDATETIME())
 AND (G.ScopeTypeCode='ALL' OR G.ScopeTypeCode='SELF' AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE WHERE UE.CompanyID=@C AND UE.UserID=@U AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1)
 OR G.ScopeTypeCode='DIVISION' AND G.ScopeReferenceID=E.DivisionOrgUnitID OR G.ScopeTypeCode='DEPARTMENT' AND G.ScopeReferenceID=E.DepartmentOrgUnitID)))
""",c,tx);
            Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@U",SqlDbType.BigInt,user);Add(q,"@B",SqlDbType.BigInt,request.BranchId);Add(q,"@D",SqlDbType.Date,request.WorkDate.ToDateTime(TimeOnly.MinValue));
            var employees=new List<long>();await using(var r=await q.ExecuteReaderAsync(token)){while(await r.ReadAsync(token))employees.Add(r.GetInt64(0));}
            foreach(var employee in employees) await AttendanceCalculator.RecalculateAsync(c,tx,company,employee,request.WorkDate,user,token);
            await tx.CommitAsync(token);
            return Ok(new { recalculated=employees.Count, message="คำนวณเฉพาะข้อมูลในขอบเขตสิทธิ์และงวดที่ยังไม่ปิด" });
        } catch { await tx.RollbackAsync(token);throw; }
    }

    private static async Task<(long Branch,DateOnly Date,string Name,string Version)?> Existing(SqlConnection c,SqlTransaction tx,long company,long? id,CancellationToken t)
    {
        if(!id.HasValue)return null;
        await using var q=new SqlCommand("SELECT BranchID,HolidayDate,HolidayName,CONVERT(varchar(16),CAST(RowVersion AS varbinary(8)),2) FROM dbo.TDTMBranchHoliday WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND BranchHolidayID=@ID AND IsActive=1",c,tx);
        Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@ID",SqlDbType.BigInt,id);await using var r=await q.ExecuteReaderAsync(t);
        return await r.ReadAsync(t)?(r.GetInt64(0),DateOnly.FromDateTime(r.GetDateTime(1)),r.GetString(2),r.GetString(3)):null;
    }
    private static async Task Audit(SqlConnection c,SqlTransaction tx,long company,long id,string action,object? before,object? after,long user,CancellationToken t)
    {
        await using var q=new SqlCommand("INSERT dbo.TDTMBranchHolidayAudit(CompanyID,BranchHolidayID,ActionCode,BeforeJson,AfterJson,ActorUserID) VALUES(@C,@ID,@A,@B,@After,@U)",c,tx);
        Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@ID",SqlDbType.BigInt,id);Add(q,"@A",SqlDbType.VarChar,action,10);Add(q,"@B",SqlDbType.NVarChar,before is null?null:JsonSerializer.Serialize(before),-1);Add(q,"@After",SqlDbType.NVarChar,after is null?null:JsonSerializer.Serialize(after),-1);Add(q,"@U",SqlDbType.BigInt,user);await q.ExecuteNonQueryAsync(t);
    }
    private bool Scope(out long c,out long u){c=0;u=0;return User.FindFirstValue("user_type")=="COMPANY_USER" && long.TryParse(User.FindFirstValue("company_id"),out c) && long.TryParse(User.FindFirstValue("user_id"),out u) && c>0 && u>0;}
    private async Task<bool> Allowed(SqlConnection c,string action,CancellationToken t){if(action!="VIEW"){await using var q=new SqlCommand("SELECT ScreenType FROM dbo.TDADMainMenu WHERE MenuCode=@M AND IsActive=1",c);Add(q,"@M",SqlDbType.Char,Menu,5);if(Convert.ToInt32(await q.ExecuteScalarAsync(t))!=1)return false;}return await CompanyMenuAccess.IsAllowedAsync(c,User,Menu,action,t);}
    private async Task<SqlConnection> Open(CancellationToken t){var c=new SqlConnection(configuration.GetConnectionString("LaooDatabase"));await c.OpenAsync(t);return c;}
    private static bool Version(string? v)=>v is {Length:16} && v.All(Uri.IsHexDigit);
    private static string FormatDate(DateOnly value)=>value.ToString("dd/MM/yyyy",CultureInfo.InvariantCulture);
    private static async Task<bool> IsLocked(SqlConnection c,SqlTransaction tx,long company,long branch,DateOnly date,CancellationToken token){await using var q=new SqlCommand("SELECT CASE WHEN "+LockedExpression+" THEN 1 ELSE 0 END FROM (SELECT @C AS CompanyID,@B AS BranchID,@D AS HolidayDate) H",c,tx);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@B",SqlDbType.BigInt,branch);Add(q,"@D",SqlDbType.Date,date.ToDateTime(TimeOnly.MinValue));return Convert.ToInt32(await q.ExecuteScalarAsync(token))==1;}
    private static void BindList(SqlCommand q,long c,long? b,string? s,int? year){Add(q,"@C",SqlDbType.BigInt,c);Add(q,"@B",SqlDbType.BigInt,b);Add(q,"@S",SqlDbType.NVarChar,string.IsNullOrWhiteSpace(s)?null:s.Trim(),150);Add(q,"@Y",SqlDbType.Int,year);}
    private static void Add(SqlCommand q,string n,SqlDbType t,object? value,int size=0){var p=size==0?q.Parameters.Add(n,t):q.Parameters.Add(n,t,size);p.Value=value??DBNull.Value;}
}
