using System.Data;
using System.Text.Json;
using Laoo.Shared.Contracts;
using LaooApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/form-settings/82002/{formId:long}")]
public sealed class PaperlessFormPolicyController(IConfiguration configuration) : ControllerBase
{
    public sealed record Setting(bool UseMenu, CompanyMenuDataAccessController.PolicyRequest? Access, string? PatternCode);
    private long Company => RegistryControllerSupport.ClaimLong(User, "company_id");
    private long Actor => RegistryControllerSupport.ClaimLong(User, "user_id");
    private Task<bool> Can(SqlConnection db, string action, CancellationToken token) =>
        CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_PAPERLESS", "82004", action, token);

    private SqlCommand Query(SqlConnection db, SqlTransaction? tx, long formId, string sql)
    {
        var cmd = new SqlCommand(sql, db, tx);
        cmd.Parameters.AddWithValue("@company", Company);
        cmd.Parameters.AddWithValue("@form", formId);
        return cmd;
    }
    private async Task<string?> Title(SqlConnection db, SqlTransaction? tx, long id, CancellationToken token)
    {
        using var cmd = Query(db, tx, id, "SELECT Title FROM dbo.TDPLForm WHERE CompanyID=@company AND FormID=@form AND IsDeleted=0");
        return await cmd.ExecuteScalarAsync(token) as string;
    }

    [HttpGet("{kind}")]
    public async Task<IActionResult> Read(long formId, string kind, CancellationToken token)
    {
        if (kind is not ("access" or "approval")) return NotFound();
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (!await Can(db, "VIEW", token)) return Forbid();
        var title = await Title(db, null, formId, token);
        if (title is null) return NotFound();
        using var cmd = Query(db, null, formId, "SELECT PolicyJson FROM dbo.TDSTFormPolicy WHERE CompanyID=@company AND MenuCode='82002' AND FormID=@form AND PolicyKind=@kind");
        cmd.Parameters.AddWithValue("@kind", kind);
        var json = await cmd.ExecuteScalarAsync(token) as string;
        var patterns = new List<object>();
        if (kind == "approval")
        {
            using var catalog = Query(db, null, formId, """
                SELECT C.PatternCode, C.PatternName FROM dbo.TDSTApprovalPatternCatalog C
                WHERE C.CompanyID=@company AND C.PatternType<>'SPECIAL'
                  AND NOT EXISTS (SELECT 1 FROM dbo.TDSTApprovalImmediatePattern I
                      WHERE I.CompanyID=C.CompanyID AND I.PatternCode=C.PatternCode)
                ORDER BY C.PatternName,C.PatternCode
                """);
            using var rows = await catalog.ExecuteReaderAsync(token);
            while (await rows.ReadAsync(token))
                patterns.Add(new { code = rows.GetString(0), name = rows.GetString(1) });
        }
        return Ok(new { formId, title, patterns, canEdit = await Can(db,"EDIT",token), setting = json is null ? new Setting(true,null,null) : JsonSerializer.Deserialize<Setting>(json) });
    }

    [HttpGet("effective")]
    public async Task<IActionResult> Effective(long formId, string action = "VIEW", string menuCode = "82002", CancellationToken token = default)
    {
        if (menuCode is not ("82002" or "82003") || action is not ("VIEW" or "EDIT" or "DELETE"))
            return BadRequest();
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (!await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_PAPERLESS", menuCode, action, token))
            return Forbid();
        var result = await PaperlessFormRules.ReadAsync(db, null, Company, formId, action, token);
        return result is null ? NotFound() : Ok(result);
    }

    [HttpGet("~/api/company/form-settings/82002/forms")]
    public async Task<IActionResult> Forms(CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (!await Can(db, "VIEW", token)) return Forbid();
        using var cmd = new SqlCommand("""
            SELECT FormID, Title FROM dbo.TDPLForm
            WHERE CompanyID=@company AND IsDeleted=0 ORDER BY Title, FormID
            """, db);
        cmd.Parameters.AddWithValue("@company", Company);
        using var reader = await cmd.ExecuteReaderAsync(token);
        var forms = new List<object>();
        while (await reader.ReadAsync(token))
            forms.Add(new { formId = reader.GetInt64(0), title = reader.GetString(1) });
        return Ok(forms);
    }

    [HttpPut("{kind}")]
    public async Task<IActionResult> Save(long formId, string kind, Setting setting, CancellationToken token)
    {
        if (kind is not ("access" or "approval")) return NotFound();
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (!await Can(db,"VIEW",token) || !await Can(db,"EDIT",token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        if (await Title(db, tx, formId, token) is null) return NotFound();
        if (!setting.UseMenu)
        {
            using var menu = Query(db, tx, formId, "SELECT CASE WHEN @kind='approval' THEN RequiresApproval ELSE AllowDataAccessSettings END FROM dbo.TDADMainMenu WHERE MenuCode='82002' AND IsActive=1");
            menu.Parameters.AddWithValue("@kind",kind);
            if (!Convert.ToBoolean(await menu.ExecuteScalarAsync(token))) return BadRequest();
            if (kind == "access")
            {
                var rule = setting.Access;
                if (rule is null || setting.PatternCode is not null || !Valid(rule.ViewScope) || !Valid(rule.EditScope) || !Valid(rule.DeleteScope)) return BadRequest();
            }
            else
            {
                if (setting.Access is not null || string.IsNullOrWhiteSpace(setting.PatternCode)) return BadRequest();
                using var pattern = Query(db, tx, formId, "SELECT 1 FROM dbo.TDSTApprovalPatternCatalog C WHERE C.CompanyID=@company AND C.PatternCode=@code AND C.PatternType<>'SPECIAL' AND NOT EXISTS (SELECT 1 FROM dbo.TDSTApprovalImmediatePattern I WHERE I.CompanyID=C.CompanyID AND I.PatternCode=C.PatternCode)");
                pattern.Parameters.AddWithValue("@code",setting.PatternCode);
                if (await pattern.ExecuteScalarAsync(token) is null) return BadRequest();
            }
        }
        using var write = Query(db,tx,formId,"""
            DELETE FROM dbo.TDSTFormPolicy WHERE CompanyID=@company AND MenuCode='82002' AND FormID=@form AND PolicyKind=@kind;
            IF @inherit=0 INSERT dbo.TDSTFormPolicy(CompanyID,MenuCode,FormID,PolicyKind,PolicyJson,UpdateBy,UpdateDate)
            VALUES(@company,'82002',@form,@kind,@json,@user,SYSUTCDATETIME());
            """);
        write.Parameters.AddWithValue("@kind",kind);
        write.Parameters.AddWithValue("@inherit",setting.UseMenu);
        write.Parameters.AddWithValue("@json",JsonSerializer.Serialize(setting));
        write.Parameters.AddWithValue("@user",Actor);
        await write.ExecuteNonQueryAsync(token);
        await tx.CommitAsync(token);
        return NoContent();
    }
    private static bool Valid(string scope) => scope is "SELF" or "DEPARTMENT" or "DIVISION" or "ALL";
}
