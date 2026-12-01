using System.Data;
using LaooApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/availability-security-types")]
public sealed class AvailabilitySecurityTypesController(IConfiguration configuration) : ControllerBase
{
    private const string MenuCode = "65003";
    private static readonly string[] Groups = ["NETWORK", "SYSTEM", "SECURITY"];
    private long CompanyId => RegistryControllerSupport.ClaimLong(User, "company_id");
    private long UserId => RegistryControllerSupport.ClaimLong(User, "user_id");
    private Task<bool> Allowed(SqlConnection c, string action, CancellationToken t) => CompanyProjectPermission.IsAllowedAsync(c, User, MenuCode, action, t);

    [HttpGet]
    public async Task<IActionResult> List(CancellationToken token)
    {
        await using var c = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || !await Allowed(c, "VIEW", token)) return Forbid();
        var create = await Allowed(c, "CREATE", token);
        var edit = await Allowed(c, "EDIT", token);
        var delete = await Allowed(c, "DELETE", token);
        await using var q = new SqlCommand("""
SELECT t.Id,t.GroupCode,t.Name,t.Severity,t.StandardMinutes
FROM dbo.TDSTAvailabilitySecurityType t
WHERE t.CompanyID=@company ORDER BY t.GroupCode,t.Name,t.Id;
""", c);
        q.Parameters.Add("@company", SqlDbType.BigInt).Value = CompanyId;
        await using var r = await q.ExecuteReaderAsync(token);
        var items = new List<object>();
        while (await r.ReadAsync(token)) items.Add(new { id=r.GetInt64(0), group=r.GetString(1), name=r.GetString(2), severity=Convert.ToInt32(r.GetValue(3)), minutes=r.GetInt32(4) });
        return Ok(new { items, create, edit, delete });
    }

    [HttpPost] public Task<IActionResult> Create(AvailabilitySecurityTypeInput input, CancellationToken token) => Save(null, input, token);
    [HttpPut("{id:long}")] public Task<IActionResult> Update(long id, AvailabilitySecurityTypeInput input, CancellationToken token) => Save(id, input, token);
    private async Task<IActionResult> Save(long? id, AvailabilitySecurityTypeInput input, CancellationToken token)
    {
        var group = input.Group?.Trim().ToUpperInvariant();
        var name = input.Name?.Trim();
        if (!Groups.Contains(group) || string.IsNullOrEmpty(name) || name.Length > 200 || input.Severity is < 0 or > 2 || input.Minutes < 1)
            return BadRequest(new { message="กรุณาตรวจสอบข้อมูลประเภท ระดับความรุนแรง และนาที" });
        await using var c = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Allowed(c, id is null ? "CREATE" : "EDIT", token)) return Forbid();
        await using var q = new SqlCommand("""
IF @id IS NULL INSERT dbo.TDSTAvailabilitySecurityType(CompanyID,GroupCode,Name,Severity,StandardMinutes,CreateBy) VALUES(@company,@group,@name,@severity,@minutes,@user);
ELSE BEGIN
 UPDATE dbo.TDSTAvailabilitySecurityType SET GroupCode=@group,Name=@name,Severity=@severity,StandardMinutes=@minutes,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE Id=@id AND CompanyID=@company;
 IF @@ROWCOUNT=0 THROW 54405,N'Not found',1;
END
""", c);
        q.Parameters.Add("@company", SqlDbType.BigInt).Value=CompanyId; q.Parameters.Add("@user", SqlDbType.BigInt).Value=UserId;
        q.Parameters.Add("@id", SqlDbType.BigInt).Value=(object?)id??DBNull.Value;
        q.Parameters.Add("@group",SqlDbType.NVarChar,20).Value=group!; q.Parameters.Add("@name",SqlDbType.NVarChar,200).Value=name!;
        q.Parameters.Add("@severity",SqlDbType.TinyInt).Value=input.Severity; q.Parameters.Add("@minutes",SqlDbType.Int).Value=input.Minutes;
        try { await q.ExecuteNonQueryAsync(token); return Ok(new { saved=true }); }
        catch(SqlException ex) when(ex.Number==54405) { return NotFound(new { message="ไม่พบรายการ" }); }
        catch(SqlException ex) when(ex.Number is 2601 or 2627) { return Conflict(new { message="มีชื่อประเภทนี้ในกลุ่มงานแล้ว" }); }
    }

    [HttpDelete("{id:long}")]
    public async Task<IActionResult> Delete(long id, CancellationToken token)
    {
        await using var c=await RegistryControllerSupport.Open(configuration,token);
        if(CompanyId<=0 || !await Allowed(c,"DELETE",token)) return Forbid();
        await using var q=new SqlCommand("DELETE FROM dbo.TDSTAvailabilitySecurityType WHERE CompanyID=@company AND Id=@id; SELECT @@ROWCOUNT;",c);
        q.Parameters.Add("@company",SqlDbType.BigInt).Value=CompanyId; q.Parameters.Add("@id",SqlDbType.BigInt).Value=id;
        try { return Convert.ToInt32(await q.ExecuteScalarAsync(token))==0 ? NotFound(new { message="ไม่พบรายการ" }) : Ok(new { deleted=true }); }
        catch(SqlException ex) when(ex.Number==547) { return Conflict(new { message="ประเภทนี้มีรายการใช้งานอยู่ ไม่สามารถลบได้" }); }
    }
}

public sealed record AvailabilitySecurityTypeInput(string? Group,string? Name,int Severity,int Minutes);
