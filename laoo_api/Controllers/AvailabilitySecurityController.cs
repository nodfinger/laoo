using System.Data;
using LaooApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/availability-security")]
public sealed class AvailabilitySecurityController(IConfiguration configuration) : ControllerBase
{
    private const string MenuCode="65004";
    private long CompanyId=>RegistryControllerSupport.ClaimLong(User,"company_id");
    private long UserId=>RegistryControllerSupport.ClaimLong(User,"user_id");
    private Task<bool> Allowed(SqlConnection c,string action,CancellationToken t)=>CompanyProjectPermission.IsAllowedAsync(c,User,MenuCode,action,t);

    [HttpGet]
    public async Task<IActionResult> List(CancellationToken token)
    {
        await using var c=await RegistryControllerSupport.Open(configuration,token);
        if(CompanyId<=0 || !await Allowed(c,"VIEW",token)) return Forbid();
        var create=await Allowed(c,"CREATE",token);var edit=await Allowed(c,"EDIT",token);var delete=await Allowed(c,"DELETE",token);
        await using var q=new SqlCommand("""
SELECT r.Id,r.Status,t.GroupCode,t.Id,t.Name,r.StartAt,r.EndAt,r.ReporterEmployeeID,e.FullName,r.Details,r.Note,r.CloseNote,t.StandardMinutes,t.Severity
FROM dbo.TDSTAvailabilitySecurityRecord r JOIN dbo.TDSTAvailabilitySecurityType t ON t.Id=r.TypeID AND t.CompanyID=r.CompanyID
JOIN dbo.TDADEmployee e ON e.EmployeeID=r.ReporterEmployeeID AND e.CompanyID=r.CompanyID
WHERE r.CompanyID=@company ORDER BY r.Id DESC;
SELECT Id,GroupCode,Name FROM dbo.TDSTAvailabilitySecurityType WHERE CompanyID=@company ORDER BY GroupCode,Name;
SELECT EmployeeID,EmployeeCode,FullName FROM dbo.TDADEmployee WHERE CompanyID=@company AND IsActive=1 ORDER BY FullName,EmployeeID;
SELECT TOP(1) e.EmployeeID FROM dbo.TDADUserEmployee ue JOIN dbo.TDADEmployee e ON e.EmployeeID=ue.EmployeeID AND e.CompanyID=ue.CompanyID AND e.IsActive=1 WHERE ue.CompanyID=@company AND ue.UserID=@user AND ue.IsActive=1 ORDER BY e.EmployeeID;
""",c);
        q.Parameters.Add("@company",SqlDbType.BigInt).Value=CompanyId;q.Parameters.Add("@user",SqlDbType.BigInt).Value=UserId;
        await using var r=await q.ExecuteReaderAsync(token);var items=new List<object>();
        while(await r.ReadAsync(token))items.Add(new { id=r.GetInt64(0),status=Convert.ToInt32(r.GetValue(1)),group=r.GetString(2),typeId=r.GetInt64(3),type=r.GetString(4),startAt=r.IsDBNull(5)?null:r.GetDateTime(5).ToString("yyyy-MM-ddTHH:mm:ss"),endAt=r.IsDBNull(6)?null:r.GetDateTime(6).ToString("yyyy-MM-ddTHH:mm:ss"),reporterId=Convert.ToInt64(r.GetValue(7)),reporter=r.GetString(8),details=r.GetString(9),note=r.IsDBNull(10)?null:r.GetString(10),closeNote=r.IsDBNull(11)?null:r.GetString(11),standardMinutes=Convert.ToInt32(r.GetValue(12)),severity=Convert.ToInt32(r.GetValue(13)) });
        await r.NextResultAsync(token);var types=new List<object>();while(await r.ReadAsync(token))types.Add(new{id=r.GetInt64(0),group=r.GetString(1),name=r.GetString(2)});
        await r.NextResultAsync(token);var employees=new List<object>();while(await r.ReadAsync(token))employees.Add(new{id=Convert.ToInt64(r.GetValue(0)),code=r.GetString(1),name=r.GetString(2)});
        await r.NextResultAsync(token);long? currentEmployee=await r.ReadAsync(token)?Convert.ToInt64(r.GetValue(0)):null;
        return Ok(new{items,types,employees,currentEmployee,create,edit,delete});
    }
    [HttpPost] public Task<IActionResult> Create(AvailabilityRecordInput input,CancellationToken token)=>Save(null,input,token);
    [HttpPut("{id:long}")] public Task<IActionResult> Update(long id,AvailabilityRecordInput input,CancellationToken token)=>Save(id,input,token);
    private async Task<IActionResult> Save(long? id,AvailabilityRecordInput input,CancellationToken token)
    {
        var details=input.Details?.Trim();var note=input.Note?.Trim();
        if(input.TypeId<=0||input.ReporterId<=0||string.IsNullOrEmpty(details)||details.Length>2000||note?.Length>2000)return BadRequest(new{message="กรุณาตรวจสอบประเภท ผู้แจ้ง และรายละเอียด"});
        await using var c=await RegistryControllerSupport.Open(configuration,token);
        if(CompanyId<=0||UserId<=0||!await Allowed(c,id is null?"CREATE":"EDIT",token))return Forbid();
        await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTAvailabilitySecurityType WHERE Id=@type AND CompanyID=@company) THROW 54441,N'Invalid type',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADEmployee WHERE EmployeeID=@reporter AND CompanyID=@company AND IsActive=1) THROW 54442,N'Invalid reporter',1;
IF @id IS NULL INSERT dbo.TDSTAvailabilitySecurityRecord(CompanyID,TypeID,ReporterEmployeeID,Details,Note,CreateBy) VALUES(@company,@type,@reporter,@details,@note,@user);
ELSE BEGIN
 UPDATE dbo.TDSTAvailabilitySecurityRecord SET TypeID=@type,ReporterEmployeeID=@reporter,Details=@details,Note=@note,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE Id=@id AND CompanyID=@company;
 IF @@ROWCOUNT=0 THROW 54443,N'Not found',1;
END
""",c);
        q.Parameters.Add("@company",SqlDbType.BigInt).Value=CompanyId;q.Parameters.Add("@user",SqlDbType.BigInt).Value=UserId;q.Parameters.Add("@id",SqlDbType.BigInt).Value=(object?)id??DBNull.Value;
        q.Parameters.Add("@type",SqlDbType.BigInt).Value=input.TypeId;q.Parameters.Add("@reporter",SqlDbType.BigInt).Value=input.ReporterId;
        q.Parameters.Add("@details",SqlDbType.NVarChar,2000).Value=details!;q.Parameters.Add("@note",SqlDbType.NVarChar,2000).Value=(object?)note??DBNull.Value;
        try{await q.ExecuteNonQueryAsync(token);return Ok(new{saved=true});}catch(SqlException ex) when(ex.Number is 54441 or 54442 or 54443){return BadRequest(new{message="ประเภทหรือผู้แจ้งไม่ถูกต้อง หรือไม่พบรายการ"});}
    }
    [HttpPost("{id:long}/transition")]
    public async Task<IActionResult> Transition(long id,AvailabilityTransitionInput input,CancellationToken token)
    {
        if(input.Status is < 1 or > 3 || input.Status==1 && (input.StartAt is null || input.StartAt==default(DateTime)) || input.Status==2 && (input.EndAt is null || input.EndAt==default(DateTime)) || input.CloseNote?.Length>2000)return BadRequest(new{message="กรุณาระบุวันที่และเวลาให้ครบถ้วน"});
        await using var c=await RegistryControllerSupport.Open(configuration,token);if(CompanyId<=0||UserId<=0||!await Allowed(c,"EDIT",token))return Forbid();
        await using var q=new SqlCommand("""
UPDATE dbo.TDSTAvailabilitySecurityRecord SET Status=@status,StartAt=CASE WHEN @status=1 THEN @start ELSE StartAt END,EndAt=CASE WHEN @status=2 THEN @end ELSE EndAt END,CloseNote=CASE WHEN @status=2 THEN @note ELSE CloseNote END,UpdateBy=@user,UpdateDate=SYSUTCDATETIME()
WHERE Id=@id AND CompanyID=@company AND ((@status=1 AND Status=0) OR (@status=2 AND Status=1) OR (@status=3 AND Status IN(0,1))) AND (@status<>2 OR @end>=StartAt);
SELECT @@ROWCOUNT;
""",c);
        q.Parameters.Add("@company",SqlDbType.BigInt).Value=CompanyId;q.Parameters.Add("@user",SqlDbType.BigInt).Value=UserId;q.Parameters.Add("@id",SqlDbType.BigInt).Value=id;q.Parameters.Add("@status",SqlDbType.TinyInt).Value=input.Status;
        q.Parameters.Add("@start",SqlDbType.DateTime2).Value=(object?)input.StartAt??DBNull.Value;q.Parameters.Add("@end",SqlDbType.DateTime2).Value=(object?)input.EndAt??DBNull.Value;q.Parameters.Add("@note",SqlDbType.NVarChar,2000).Value=(object?)input.CloseNote?.Trim()??DBNull.Value;
        return Convert.ToInt32(await q.ExecuteScalarAsync(token))==0?Conflict(new{message="สถานะเปลี่ยนแล้วหรือเวลาสิ้นสุดก่อนเวลาเริ่ม"}):Ok(new{saved=true});
    }
    [HttpDelete("{id:long}")]
    public async Task<IActionResult> Delete(long id,CancellationToken token)
    {
        await using var c=await RegistryControllerSupport.Open(configuration,token);if(CompanyId<=0||!await Allowed(c,"DELETE",token))return Forbid();
        await using var q=new SqlCommand("DELETE FROM dbo.TDSTAvailabilitySecurityRecord WHERE Id=@id AND CompanyID=@company; SELECT @@ROWCOUNT;",c);q.Parameters.Add("@id",SqlDbType.BigInt).Value=id;q.Parameters.Add("@company",SqlDbType.BigInt).Value=CompanyId;
        return Convert.ToInt32(await q.ExecuteScalarAsync(token))==0?NotFound():Ok(new{deleted=true});
    }
}
public sealed record AvailabilityRecordInput(long TypeId,long ReporterId,string? Details,string? Note);
public sealed record AvailabilityTransitionInput(int Status,DateTime? EndAt,string? CloseNote,DateTime? StartAt=null);
