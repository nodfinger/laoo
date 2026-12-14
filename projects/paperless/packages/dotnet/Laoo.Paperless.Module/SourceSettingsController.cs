using System.Security.Claims;
using System.Text.Json;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooPaperlessModule;

[ApiController, Authorize, Route("api/company/paperless/settings/sources")]
public sealed class SourceSettingsController(IConfiguration configuration) : ControllerBase
{
    internal static readonly Dictionary<string, string[]> Catalog = new()
    {
        ["items"] = ["itemCode", "itemName"], ["units"] = ["code", "name"], ["departments"] = ["id", "name"]
    };

    internal static async Task<Dictionary<string, string[]>> ReadColumns(SqlCommand cmd, CancellationToken ct)
    {
        var columns = new Dictionary<string, string[]>();
        using var reader = await cmd.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct))
        {
            var key = reader.GetString(0);
            if (Catalog.TryGetValue(key, out var defaults))
                columns[key] = reader.IsDBNull(1) ? defaults : JsonSerializer.Deserialize<string[]>(reader.GetString(1)) ?? [];
        }
        return columns;
    }
    SqlConnection Connect() => new(configuration.GetConnectionString("LaooDatabase"));
    Task<bool> Can(SqlConnection db, string action, CancellationToken ct) =>
        CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_PAPERLESS", "82004", action, ct);
    long Company => long.Parse(User.FindFirstValue("company_id")!);

    [HttpGet]
    public async Task<IActionResult> Read(CancellationToken ct)
    {
        await using var db = Connect();
        await db.OpenAsync(ct);
        if (!await Can(db, "VIEW", ct)) return Forbid();
        var edit = await Can(db, "EDIT", ct);
        using var cmd = new SqlCommand("SELECT Dataset, ColumnsJson FROM dbo.TDPLSourceSetting WHERE CompanyID=@company", db);
        cmd.Parameters.AddWithValue("@company", Company);
        var columns = await ReadColumns(cmd, ct);
        return Ok(new { enabled = columns.Keys, columns, edit });
    }

    public record Settings(string[] Enabled, Dictionary<string, string[]>? Columns = null);

    [HttpPut]
    public async Task<IActionResult> Save(Settings data, CancellationToken ct)
    {
        await using var db = Connect();
        await db.OpenAsync(ct);
        if (!await Can(db, "VIEW", ct) || !await Can(db, "EDIT", ct)) return Forbid();
        if (data.Enabled == null || data.Enabled.Except(Catalog.Keys).Any()) return BadRequest();
        if (data.Columns != null && (data.Columns.Keys.Except(data.Enabled).Any() ||
            data.Enabled.Any(key => !data.Columns.TryGetValue(key, out var fields) || fields is not { Length: > 0 } || fields.Except(Catalog[key]).Any())))
            return BadRequest();
        using var transaction = db.BeginTransaction(System.Data.IsolationLevel.Serializable);
        using var cmd = new SqlCommand("DELETE FROM dbo.TDPLSourceSetting WHERE CompanyID=@company", db, transaction);
        cmd.Parameters.AddWithValue("@company", Company);
        cmd.CommandText = "SELECT Dataset, ColumnsJson FROM dbo.TDPLSourceSetting WITH (UPDLOCK,HOLDLOCK) WHERE CompanyID=@company";
        var oldColumns = await ReadColumns(cmd, ct);
        cmd.CommandText = "DELETE FROM dbo.TDPLSourceSetting WHERE CompanyID=@company";
        await cmd.ExecuteNonQueryAsync(ct);
        cmd.CommandText = "INSERT dbo.TDPLSourceSetting(CompanyID,Dataset,UpdatedBy,ColumnsJson) VALUES(@company,@dataset,@actor,@columns)";
        cmd.Parameters.AddWithValue("@actor", long.Parse(User.FindFirstValue("user_id")!));
        var dataset = cmd.Parameters.Add("@dataset", System.Data.SqlDbType.VarChar, 40);
        var columnParam = cmd.Parameters.Add("@columns", System.Data.SqlDbType.NVarChar, -1);
        foreach (var key in data.Enabled.Distinct())
        {
            dataset.Value = key;
            columnParam.Value = JsonSerializer.Serialize(data.Columns?[key] ?? oldColumns.GetValueOrDefault(key) ?? Catalog[key]);
            await cmd.ExecuteNonQueryAsync(ct);
        }
        transaction.Commit();
        return Ok(new { enabled = data.Enabled });
    }
}
