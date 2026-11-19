using System.Data;
using Laoo.Shared.Contracts;
using LaooApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

/// <summary>External link destinations belong to one company, even though menu codes are global.</summary>
[ApiController, Authorize, Route("api/company/external-links")]
public sealed class CompanyExternalLinksController(IConfiguration configuration) : ControllerBase
{
    private long CompanyId => RegistryControllerSupport.ClaimLong(User, "company_id");
    private long UserId => RegistryControllerSupport.ClaimLong(User, "user_id");
    private const string ManagementMenu = "71001";
    public sealed record LinkRequest(string? Name, string? Url);

    private static bool Valid(LinkRequest request) =>
        !string.IsNullOrWhiteSpace(request.Name) && request.Name.Trim().Length <= 200 &&
        !string.IsNullOrWhiteSpace(request.Url) && request.Url.Trim().Length <= 2048 &&
        Uri.TryCreate(request.Url.Trim(), UriKind.Absolute, out var uri) &&
        (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps) &&
        string.IsNullOrEmpty(uri.UserInfo);

    [HttpPost]
    public async Task<IActionResult> Create([FromBody] LinkRequest request, CancellationToken token)
    {
        if (!Valid(request)) return BadRequest(new { message = "กรุณาระบุชื่อและ URL ที่ถูกต้อง" });
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, ManagementMenu, "CREATE", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        try
        {
            const string sql = """
DECLARE @code int=71002;
WHILE @code<=71999 AND EXISTS(SELECT 1 FROM dbo.TDADMainMenu WITH(UPDLOCK,HOLDLOCK) WHERE MenuCode=CONVERT(char(5),@code)) SET @code+=1;
IF @code>71999 THROW 54004,N'No external menu codes available.',1;
DECLARE @menu char(5)=CONVERT(char(5),@code), @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_MY' AND IsActive=1);
IF @project IS NULL THROW 54005,N'My System project unavailable.',1;
INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,CreateBy)
VALUES(@menu,'71',@name,3,N'companyExternalLink',CONCAT(N'/company/my-system/external-link/',@menu),@code,1,0,1,@user);
INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive,CreateBy) VALUES(@project,@menu,'71',@code,1,@user);
INSERT dbo.TDSTCompanyExternalLink(CompanyID,MenuCode,Url,CreateBy) VALUES(@company,@menu,@url,@user);
SELECT @menu;
""";
            await using var cmd = new SqlCommand(sql, db, tx);
            cmd.Parameters.AddWithValue("@name", request.Name!.Trim());
            cmd.Parameters.AddWithValue("@url", request.Url!.Trim());
            cmd.Parameters.AddWithValue("@company", CompanyId);
            cmd.Parameters.AddWithValue("@user", UserId);
            var code = (string)(await cmd.ExecuteScalarAsync(token))!;
            await tx.CommitAsync(token);
            return Ok(new { menuCode = code.Trim() });
        }
        catch { await tx.RollbackAsync(token); throw; }
    }

    [HttpPut("{menuCode}")]
    public async Task<IActionResult> Update(string menuCode, [FromBody] LinkRequest request, CancellationToken token)
    {
        if (!Valid(request) || menuCode.Length != 5) return BadRequest();
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, ManagementMenu, "EDIT", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(token);
        await using var cmd = new SqlCommand("""
UPDATE dbo.TDSTCompanyExternalLink SET Url=@url,UpdateDate=SYSUTCDATETIME(),UpdateBy=@user WHERE CompanyID=@company AND MenuCode=@menu AND IsActive=1;
IF @@ROWCOUNT=0 SELECT 0 ELSE BEGIN UPDATE dbo.TDADMainMenu SET MenuName=@name,UpdateDate=SYSUTCDATETIME(),UpdateBy=@user WHERE MenuCode=@menu; SELECT 1; END
""", db, tx);
        cmd.Parameters.AddWithValue("@name", request.Name!.Trim()); cmd.Parameters.AddWithValue("@url", request.Url!.Trim());
        cmd.Parameters.AddWithValue("@company", CompanyId); cmd.Parameters.AddWithValue("@user", UserId); cmd.Parameters.Add("@menu", SqlDbType.Char, 5).Value = menuCode;
        var changed = Convert.ToInt32(await cmd.ExecuteScalarAsync(token));
        await tx.CommitAsync(token);
        return changed == 0 ? NotFound() : NoContent();
    }

    [HttpDelete("{menuCode}")]
    public async Task<IActionResult> Delete(string menuCode, CancellationToken token)
    {
        if (menuCode.Length != 5) return BadRequest();
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, ManagementMenu, "DELETE", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(token);
        await using var cmd = new SqlCommand("""
UPDATE dbo.TDSTCompanyExternalLink SET IsActive=0,UpdateDate=SYSUTCDATETIME(),UpdateBy=@user WHERE CompanyID=@company AND MenuCode=@menu AND IsActive=1;
IF @@ROWCOUNT=0 SELECT 0 ELSE BEGIN UPDATE dbo.TDADMainMenu SET IsActive=0,IsVisible=0,UpdateDate=SYSUTCDATETIME(),UpdateBy=@user WHERE MenuCode=@menu; SELECT 1; END
""", db, tx);
        cmd.Parameters.AddWithValue("@company", CompanyId); cmd.Parameters.AddWithValue("@user", UserId); cmd.Parameters.Add("@menu", SqlDbType.Char, 5).Value = menuCode;
        var changed = Convert.ToInt32(await cmd.ExecuteScalarAsync(token));
        await tx.CommitAsync(token);
        return changed == 0 ? NotFound() : NoContent();
    }

    [HttpGet]
    public async Task<IActionResult> List(CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, ManagementMenu, "VIEW", token)) return Forbid();
        const string sql = "SELECT L.MenuCode,M.MenuName,L.Url,L.IsActive FROM dbo.TDSTCompanyExternalLink L JOIN dbo.TDADMainMenu M ON M.MenuCode=L.MenuCode WHERE L.CompanyID=@company AND L.IsActive=1 ORDER BY M.SortOrder,M.MenuCode";
        await using var cmd = new SqlCommand(sql, db);
        cmd.Parameters.AddWithValue("@company", CompanyId);
        var result = new List<object>();
        await using var reader = await cmd.ExecuteReaderAsync(token);
        while (await reader.ReadAsync(token)) result.Add(new { menuCode = reader.GetString(0).Trim(), name = reader.GetString(1), url = reader.GetString(2), isActive = reader.GetBoolean(3) });
        return Ok(result);
    }

    [HttpGet("{menuCode}/destination")]
    public async Task<IActionResult> Destination(string menuCode, CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyMenuAccess.IsAllowedAsync(db, User, menuCode, "VIEW", token)) return Forbid();
        await using var cmd = new SqlCommand("SELECT Url FROM dbo.TDSTCompanyExternalLink WHERE CompanyID=@company AND MenuCode=@menu AND IsActive=1", db);
        cmd.Parameters.AddWithValue("@company", CompanyId);
        cmd.Parameters.Add("@menu", SqlDbType.Char, 5).Value = menuCode;
        var url = await cmd.ExecuteScalarAsync(token) as string;
        return url is null ? NotFound() : Ok(new { url });
    }
}
