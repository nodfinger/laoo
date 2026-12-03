using System.Data;
using System.Text.Json;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooPurchasingModule.Controllers;

[ApiController, Authorize, Route("api/purchasing/standard-time")]
public sealed class PurchasingStandardTimeController(IConfiguration configuration) : ControllerBase
{
    public sealed record Duration(decimal? Value, string Unit);
    public sealed record EmployeeDuration(long EmployeeId, Duration Duration);
    public sealed record Settings(Duration Total, Dictionary<string, Duration> Stages, List<EmployeeDuration> Employees);
    private bool Scope(out long company, out long user) => long.TryParse(User.FindFirst("company_id")?.Value, out company) & long.TryParse(User.FindFirst("user_id")?.Value, out user) && company > 0 && user > 0;
    private static readonly string[] StageNames = ["receive", "assign", "start", "close"];
    private static bool Valid(Duration? d, bool minutes) => d is not null && (!d.Value.HasValue || (d.Value >= 0 && d.Value <= 1000000)) && (d.Unit == "hour" || d.Unit == "day" || (minutes && d.Unit == "minute"));

    [HttpGet]
    public async Task<IActionResult> Get(CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, "69001", "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("SELECT SettingsJson FROM dbo.TDAPPurchaseStandardTime WHERE CompanyID=@company", db);
        q.Parameters.AddWithValue("@company", company);
        var json = await q.ExecuteScalarAsync(token) as string;
        return json is null ? Ok(new { settings = (object?)null }) : Ok(new { settings = JsonSerializer.Deserialize<JsonElement>(json) });
    }

    [HttpPut]
    public async Task<IActionResult> Put([FromBody] Settings input, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        if (input is null || !Valid(input.Total, false) || input.Stages is null || input.Stages.Count != StageNames.Length || StageNames.Any(k => !input.Stages.TryGetValue(k, out var d) || !Valid(d, true)) || input.Employees is null || input.Employees.Count > 5000 || input.Employees.Any(e => e is null || e.EmployeeId <= 0 || !Valid(e.Duration, false) || !e.Duration.Value.HasValue) || input.Employees.Select(e => e.EmployeeId).Distinct().Count() != input.Employees.Count)
            return BadRequest(new { message = "ข้อมูลเวลามาตรฐานไม่ถูกต้อง" });
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, "69001", "EDIT", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        foreach (var employee in input.Employees)
        {
            await using var check = new SqlCommand("SELECT COUNT(*) FROM dbo.TDADEmployee E JOIN dbo.TDAPPurchasePrimaryOrganization P ON P.CompanyID=E.CompanyID AND P.OrgUnitID=E.DepartmentOrgUnitID AND P.UnitType='DEP' WHERE E.CompanyID=@company AND E.EmployeeID=@employee AND E.IsActive=1", db, tx);
            check.Parameters.AddWithValue("@company", company);
            check.Parameters.AddWithValue("@employee", employee.EmployeeId);
            if (Convert.ToInt32(await check.ExecuteScalarAsync(token)) != 1) return BadRequest(new { message = "พนักงานไม่อยู่ในแผนกผู้รับผิดชอบหลัก" });
        }
        var json = JsonSerializer.Serialize(input, new JsonSerializerOptions { PropertyNamingPolicy = JsonNamingPolicy.CamelCase });
        await using var q = new SqlCommand("UPDATE dbo.TDAPPurchaseStandardTime SET SettingsJson=@json, UpdatedBy=@user, UpdatedAt=SYSUTCDATETIME() WHERE CompanyID=@company; IF @@ROWCOUNT=0 INSERT dbo.TDAPPurchaseStandardTime(CompanyID,SettingsJson,UpdatedBy) VALUES(@company,@json,@user)", db, tx);
        q.Parameters.AddWithValue("@company", company);
        q.Parameters.AddWithValue("@user", user);
        q.Parameters.Add("@json", SqlDbType.NVarChar, -1).Value = json;
        await q.ExecuteNonQueryAsync(token);
        await tx.CommitAsync(token);
        return Ok(new { saved = true });
    }
}
