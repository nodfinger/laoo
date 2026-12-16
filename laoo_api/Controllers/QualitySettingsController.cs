using System.Data;
using Laoo.Shared.Contracts;
using LaooApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/quality/settings"), Route("api/company/touch-settings")]
public sealed class QualitySettingsController(IConfiguration configuration) : ControllerBase
{
    public sealed record Settings(int TouchWidth, int FontIncrease, string TouchTheme);

    [HttpGet("quality-permissions")]
    public async Task<IActionResult> QualityPermissions(CancellationToken token)
    {
        if (!Scope(out _, out _)) return Forbid();
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_QUALITY", "88001", "VIEW", token)) return Forbid();
        var canEdit = await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_QUALITY", "88001", "EDIT", token);
        return Ok(new { canEdit });
    }

    [HttpPost("quality-save")]
    public async Task<IActionResult> QualitySave(CancellationToken token)
    {
        if (!Scope(out _, out _)) return Forbid();
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_QUALITY", "88001", "EDIT", token)) return Forbid();
        return NoContent();
    }

    [HttpGet("current")]
    public async Task<IActionResult> Current(CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        await using var cmd = new SqlCommand("SELECT TouchWidth,FontIncrease,TouchTheme FROM dbo.TDSTCompanyTouchSetting WHERE CompanyID=@company", db);
        cmd.Parameters.Add("@company", SqlDbType.BigInt).Value = company;
        await using var reader = await cmd.ExecuteReaderAsync(token);
        if (!await reader.ReadAsync(token)) return Ok(new {touchWidth=600,fontIncrease=20,touchTheme="light"});
        return Ok(new {touchWidth=reader.GetInt32(0),fontIncrease=reader.GetInt32(1),touchTheme=reader.GetString(2)});
    }

    [HttpGet("display")]
    public async Task<IActionResult> Display(CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        var allowed = new List<string>();
        foreach (var menu in new[] { "88001", "88002", "88003" })
            if (await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_QUALITY", menu, "VIEW", token)) allowed.Add(menu);
        if (allowed.Count == 0) return Forbid();
        await using var cmd = new SqlCommand("SELECT TouchWidth,FontIncrease,TouchTheme FROM dbo.TDSTCompanyTouchSetting WHERE CompanyID=@company", db);
        cmd.Parameters.Add("@company", SqlDbType.BigInt).Value = company;
        await using var reader = await cmd.ExecuteReaderAsync(token);
        if (!await reader.ReadAsync(token)) return Ok(new {touchWidth=600,fontIncrease=20,touchTheme="light",menus=allowed});
        return Ok(new {touchWidth=reader.GetInt32(0),fontIncrease=reader.GetInt32(1),touchTheme=reader.GetString(2),menus=allowed});
    }

    [HttpGet]
    public async Task<IActionResult> Get(CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await CompanyProjectPermission.IsAllowedAsync(db, User, "05001", "VIEW", token)) return Forbid();
        var canEdit = await CompanyProjectPermission.IsAllowedAsync(db, User, "05001", "EDIT", token);
        await using var cmd = new SqlCommand("SELECT TouchWidth,FontIncrease,TouchTheme FROM dbo.TDSTCompanyTouchSetting WHERE CompanyID=@company", db);
        cmd.Parameters.Add("@company", SqlDbType.BigInt).Value = company;
        await using var reader = await cmd.ExecuteReaderAsync(token);
        if (!await reader.ReadAsync(token)) return Ok(new {touchWidth=600,fontIncrease=20,touchTheme="light",canEdit});
        return Ok(new {touchWidth=reader.GetInt32(0),fontIncrease=reader.GetInt32(1),touchTheme=reader.GetString(2),canEdit});
    }

    [HttpPut]
    public async Task<IActionResult> Put(Settings input, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        if (input.TouchWidth is < 1 or > 10000 || input.FontIncrease is not (10 or 20 or 30 or 40 or 50) || input.TouchTheme is not ("light" or "dark"))
            return BadRequest(new {message="กรุณาตรวจสอบค่าที่กำหนด"});
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await CompanyProjectPermission.IsAllowedAsync(db, User, "05001", "EDIT", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var cmd = new SqlCommand("""
            UPDATE dbo.TDSTCompanyTouchSetting WITH (UPDLOCK,HOLDLOCK)
            SET TouchWidth=@width,FontIncrease=@font,TouchTheme=@theme,UpdateBy=@user,UpdateDate=SYSUTCDATETIME()
            WHERE CompanyID=@company;
            IF @@ROWCOUNT=0 INSERT dbo.TDSTCompanyTouchSetting(CompanyID,TouchWidth,FontIncrease,TouchTheme,UpdateBy)
            VALUES(@company,@width,@font,@theme,@user);
            """, db, tx);
        cmd.Parameters.AddWithValue("@company", company);
        cmd.Parameters.AddWithValue("@user", user);
        cmd.Parameters.AddWithValue("@width", input.TouchWidth);
        cmd.Parameters.AddWithValue("@font", input.FontIncrease);
        cmd.Parameters.AddWithValue("@theme", input.TouchTheme);
        await cmd.ExecuteNonQueryAsync(token);
        await tx.CommitAsync(token);
        return NoContent();
    }

    private bool Scope(out long company, out long user)
    {
        company = 0;
        user = 0;
        return User.FindFirst("user_type")?.Value == "COMPANY_USER"
            && long.TryParse(User.FindFirst("company_id")?.Value, out company)
            && long.TryParse(User.FindFirst("user_id")?.Value, out user)
            && company > 0 && user > 0;
    }
}
