using System.Data;
using System.Text.Json;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[Authorize, ApiController, Route("api/company/workspace-home")]
public sealed class CompanyWorkspaceHomeController(IConfiguration configuration) : ControllerBase
{
    public sealed record Update(int Revision, JsonElement Settings);
    private long Company => RegistryControllerSupport.ClaimLong(User,"company_id");
    private long Actor => RegistryControllerSupport.ClaimLong(User,"user_id");
    private bool Allowed => User.FindFirst("user_type")?.Value == "COMPANY_USER" && Company > 0 && Actor > 0;

    [HttpGet]
    public async Task<IActionResult> Read(CancellationToken ct)
    {
        if (!Allowed) return Forbid();
        await using var db = await RegistryControllerSupport.Open(configuration,ct);
        var approvalEnabled = await CompanyApprovalAvailability.IsEnabledAsync(db,null,Company,"66001",ct,includeDisabledMenu:true);
        await using var cmd = new SqlCommand("SELECT Revision,Settings FROM dbo.TDSTUserWorkspaceHome WHERE CompanyID=@c AND UserID=@u",db);
        cmd.Parameters.AddWithValue("@c",Company);
        cmd.Parameters.AddWithValue("@u",Actor);
        await using var r = await cmd.ExecuteReaderAsync(ct);
        if (!await r.ReadAsync(ct)) return Ok(new { revision=0, settings=(object?)null, approvalEnabled });
        return Ok(new { revision=r.GetInt32(0), settings=JsonSerializer.Deserialize<JsonElement>(r.GetString(1)), approvalEnabled });
    }

    [HttpPut]
    public async Task<IActionResult> Save(Update input,CancellationToken ct)
    {
        if (!Allowed) return Forbid();
        if (input.Revision < 0 || input.Settings.ValueKind != JsonValueKind.Object || input.Settings.GetRawText().Length > 200000)
            return BadRequest();
        await using var db = await RegistryControllerSupport.Open(configuration,ct);
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using var cmd = new SqlCommand("""
          DECLARE @old int = ISNULL((SELECT Revision FROM dbo.TDSTUserWorkspaceHome WITH (UPDLOCK,HOLDLOCK) WHERE CompanyID=@c AND UserID=@u),0);
          IF @old<>@revision SELECT -1;
          ELSE BEGIN
            IF @old=0 INSERT dbo.TDSTUserWorkspaceHome(CompanyID,UserID,Revision,Settings) VALUES(@c,@u,1,@settings);
            ELSE UPDATE dbo.TDSTUserWorkspaceHome SET Revision=Revision+1,Settings=@settings WHERE CompanyID=@c AND UserID=@u;
            SELECT @old+1;
          END
          """,db,tx);
        cmd.Parameters.AddWithValue("@c",Company);
        cmd.Parameters.AddWithValue("@u",Actor);
        cmd.Parameters.AddWithValue("@revision",input.Revision);
        cmd.Parameters.Add("@settings",SqlDbType.NVarChar,-1).Value=input.Settings.GetRawText();
        var revision=Convert.ToInt32(await cmd.ExecuteScalarAsync(ct));
        await tx.CommitAsync(ct);
        return revision<0 ? Conflict() : Ok(new { revision });
    }
}
