using System.Data;
using LaooApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/external-services")]
public sealed class CompanyExternalServicesController(IConfiguration configuration) : ControllerBase
{
    private long CompanyId => RegistryControllerSupport.ClaimLong(User, "company_id");
    private long UserId => RegistryControllerSupport.ClaimLong(User, "user_id");
    public sealed record Input(string? Name, string? Url);
    private bool Valid(Input input) => input.Name?.Trim().Length is > 0 and <= 150 &&
        input.Url?.Length <= 2048 && Uri.TryCreate(input.Url?.Trim(), UriKind.Absolute, out var uri) &&
        (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps) && !string.IsNullOrWhiteSpace(uri.Host) && string.IsNullOrEmpty(uri.UserInfo);
    private async Task<bool> Can(SqlConnection db,string action,CancellationToken ct) =>
        CompanyId>0 && UserId>0 && await CompanyProjectPermission.IsAllowedAsync(db,User,"10013",action,ct);

    [HttpGet]
    public async Task<IActionResult> List(CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if (!await Can(db,"VIEW",ct)) return Forbid();
        await using var q=new SqlCommand("SELECT Id,MenuName,LinkUrl FROM dbo.TDSTCompanyExternalService WHERE CompanyID=@company ORDER BY MenuName,Id",db);
        q.Parameters.AddWithValue("@company",CompanyId);
        var items=new List<object>();
        await using(var r=await q.ExecuteReaderAsync(ct))
            while(await r.ReadAsync(ct)) items.Add(new { id=r.GetInt64(0),name=r.GetString(1),url=r.GetString(2) });
        return Ok(new {items,canCreate=await Can(db,"CREATE",ct),canEdit=await Can(db,"EDIT",ct),canDelete=await Can(db,"DELETE",ct)});
    }

    [HttpPost]
    public async Task<IActionResult> Create(Input input,CancellationToken ct)
    {
        if(!Valid(input)) return BadRequest(new {message="กรุณาระบุชื่อและลิงก์ HTTP หรือ HTTPS ให้ถูกต้อง"});
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Can(db,"CREATE",ct))return Forbid();
        await using var q=new SqlCommand("INSERT dbo.TDSTCompanyExternalService(CompanyID,MenuName,LinkUrl,UpdatedBy) OUTPUT INSERTED.Id VALUES(@company,@name,@url,@user)",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@name",input.Name!.Trim());q.Parameters.AddWithValue("@url",input.Url!.Trim());q.Parameters.AddWithValue("@user",UserId);
        return Ok(new {id=Convert.ToInt64(await q.ExecuteScalarAsync(ct))});
    }

    [HttpPut("{id:long}")]
    public async Task<IActionResult> Update(long id,Input input,CancellationToken ct)
    {
        if(!Valid(input))return BadRequest(new {message="กรุณาระบุชื่อและลิงก์ HTTP หรือ HTTPS ให้ถูกต้อง"});
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Can(db,"EDIT",ct))return Forbid();
        await using var q=new SqlCommand("UPDATE dbo.TDSTCompanyExternalService SET MenuName=@name,LinkUrl=@url,UpdatedBy=@user,UpdatedAt=SYSUTCDATETIME() WHERE CompanyID=@company AND Id=@id",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@id",id);q.Parameters.AddWithValue("@name",input.Name!.Trim());q.Parameters.AddWithValue("@url",input.Url!.Trim());q.Parameters.AddWithValue("@user",UserId);
        return await q.ExecuteNonQueryAsync(ct)==1?Ok(new {saved=true}):NotFound();
    }

    [HttpDelete("{id:long}")]
    public async Task<IActionResult> Delete(long id,CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Can(db,"DELETE",ct))return Forbid();
        await using var q=new SqlCommand("DELETE dbo.TDSTCompanyExternalService WHERE CompanyID=@company AND Id=@id",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@id",id);
        return await q.ExecuteNonQueryAsync(ct)==1?Ok(new {deleted=true}):NotFound();
    }
}
