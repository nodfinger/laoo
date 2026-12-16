using System.Data;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/quality/forms")]
public sealed class QualityFormsController(IConfiguration configuration) : ControllerBase
{
    [HttpGet]
    public Task<IActionResult> List(CancellationToken token) => ListForMenu("88002", token);

    [HttpGet("inspection")]
    public Task<IActionResult> Inspection(CancellationToken token) => ListForMenu("88003", token);

    private async Task<IActionResult> ListForMenu(string menuCode, CancellationToken token)
    {
        if (User.FindFirst("user_type")?.Value != "COMPANY_USER" ||
            !long.TryParse(User.FindFirst("company_id")?.Value, out var company) || company <= 0)
            return Forbid();
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_QUALITY", menuCode, "VIEW", token)) return Forbid();
        await using var cmd = new SqlCommand("""
            SELECT v.FormID, v.Title, v.DocumentNo, v.RevisionNo, v.VersionNo, v.PublishedAt,
                   CASE setup.EmployeeNameDisplay
                     WHEN 'NICK' THEN COALESCE(NULLIF(employee.NickName,N''),NULLIF(employee.FullName,N''),NULLIF(editor.DisplayName,N''),editor.Username)
                     WHEN 'BOTH' THEN CONCAT(COALESCE(NULLIF(employee.FullName,N''),NULLIF(editor.DisplayName,N''),editor.Username),CASE WHEN NULLIF(employee.NickName,N'') IS NOT NULL THEN CONCAT(N' (',employee.NickName,N')') ELSE N'' END)
                     ELSE COALESCE(NULLIF(employee.FullName,N''),NULLIF(editor.DisplayName,N''),editor.Username)
                   END, f.UpdatedAt
            FROM dbo.TDPLForm f
            JOIN dbo.TDSTCompanySetUp setup ON setup.CompanyID=f.CompanyID
            LEFT JOIN dbo.TDADUser editor ON editor.CompanyID=f.CompanyID AND editor.UserID=f.UpdatedBy
            OUTER APPLY (
                SELECT TOP (1) e.FullName,e.NickName
                FROM dbo.TDADUserEmployee ue
                JOIN dbo.TDADEmployee e ON e.CompanyID=ue.CompanyID AND e.EmployeeID=ue.EmployeeID
                WHERE ue.CompanyID=f.CompanyID AND ue.UserID=f.UpdatedBy AND ue.IsActive=1
                ORDER BY ue.UserEmployeeID
            ) employee
            CROSS APPLY (SELECT TOP (1) * FROM dbo.TDPLFormVersion v
                WHERE v.CompanyID=f.CompanyID AND v.FormID=f.FormID ORDER BY v.VersionNo DESC) v
            WHERE f.CompanyID=@company AND f.IsDeleted=0
            ORDER BY v.Title, v.FormID
            """, db);
        cmd.Parameters.Add("@company", SqlDbType.BigInt).Value = company;
        await using var reader = await cmd.ExecuteReaderAsync(token);
        var forms = new List<object>();
        while (await reader.ReadAsync(token))
            forms.Add(new { id = reader.GetInt64(0), title = reader.IsDBNull(1) ? "" : reader.GetString(1), documentNo = reader.IsDBNull(2) ? "" : reader.GetString(2), revision = reader.IsDBNull(3) ? "" : reader.GetString(3), version = reader.GetInt32(4), publishedAt = reader.GetDateTime(5), updatedByName = reader.IsDBNull(6) ? null : reader.GetString(6), updatedAt = reader.IsDBNull(7) ? (DateTime?)null : DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc) });
        return Ok(forms);
    }
}
