using System.Data;
using LaooApi.Security;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/legal-settings")]
public sealed class LegalSettingsController(IConfiguration configuration) : ControllerBase
{
    private long CompanyId => RegistryControllerSupport.ClaimLong(User, "company_id");
    private long UserId => RegistryControllerSupport.ClaimLong(User, "user_id");

    public sealed record GeneralSettingsRequest(int? DocumentExpiryDays, string? DocumentRevision, string? Remark1, string? Remark2, string? Remark3, string? Remark4, string? Remark5);

    public sealed record ResponsibilityRequest(List<long> RequesterDivisionIds, long ResponsibleDivisionId, List<long> DepartmentIds);

    [HttpGet("responsibility")]
    public async Task<IActionResult> Responsibility(CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_MY", "70001", "VIEW", token)) return Forbid();
        var canEdit = await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_MY", "70001", "EDIT", token);
        await using var q = new SqlCommand("""
SELECT OrgUnitID,UnitType,ParentOrgUnitID,NameTH FROM dbo.TDADOrganizationUnit
WHERE CompanyID=@company AND OwnerType='C' AND IsActive=1 AND UnitType IN ('DIV','DEP') ORDER BY NameTH;
SELECT RequesterDivisionID,ResponsibleDivisionID FROM dbo.TDSTLegalResponsibility WHERE CompanyID=@company;
SELECT RequesterDivisionID,DepartmentID FROM dbo.TDSTLegalResponsibilityDepartment WHERE CompanyID=@company;
""", db);
        q.Parameters.AddWithValue("@company", CompanyId);
        var units = new List<object>(); var assignments = new List<object>(); var departments = new List<object>();
        await using var r = await q.ExecuteReaderAsync(token);
        while (await r.ReadAsync(token)) units.Add(new { id=r.GetInt64(0), type=r.GetString(1), parentId=r.IsDBNull(2) ? (long?)null : r.GetInt64(2), name=r.GetString(3) });
        await r.NextResultAsync(token);
        while (await r.ReadAsync(token)) assignments.Add(new { requesterId=r.GetInt64(0), divisionId=r.GetInt64(1) });
        await r.NextResultAsync(token);
        while (await r.ReadAsync(token)) departments.Add(new { requesterId=r.GetInt64(0), departmentId=r.GetInt64(1) });
        return Ok(new { units, assignments, departments, canEdit });
    }

    [HttpPut("responsibility")]
    public async Task<IActionResult> SaveResponsibility(ResponsibilityRequest? input, CancellationToken token)
    {
        if (input?.RequesterDivisionIds is null || input.DepartmentIds is null || input.RequesterDivisionIds.Count == 0 || input.RequesterDivisionIds.Count > 500 || input.DepartmentIds.Count > 500 || input.ResponsibleDivisionId <= 0 || input.RequesterDivisionIds.Any(x => x <= 0) || input.DepartmentIds.Any(x => x <= 0) || input.RequesterDivisionIds.Distinct().Count() != input.RequesterDivisionIds.Count || input.DepartmentIds.Distinct().Count() != input.DepartmentIds.Count) return BadRequest();
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_MY", "70001", "EDIT", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var check = new SqlCommand("SELECT COUNT(*) FROM dbo.TDADOrganizationUnit WHERE CompanyID=@company AND OwnerType='C' AND IsActive=1 AND OrgUnitID=@id AND UnitType=@type AND (@type='DIV' OR ParentOrgUnitID=@division)", db, tx);
        check.Parameters.AddWithValue("@company", CompanyId); check.Parameters.AddWithValue("@division", input.ResponsibleDivisionId);
        check.Parameters.Add("@id", SqlDbType.BigInt); check.Parameters.Add("@type", SqlDbType.VarChar, 3);
        foreach (var (id, type) in input.RequesterDivisionIds.Append(input.ResponsibleDivisionId).Select(x => (x, "DIV")).Concat(input.DepartmentIds.Select(x => (x, "DEP"))))
        {
            check.Parameters["@id"].Value = id; check.Parameters["@type"].Value = type;
            if (Convert.ToInt32(await check.ExecuteScalarAsync(token)) != 1) return BadRequest(new { message="ฝ่ายหรือแผนกไม่ถูกต้อง" });
        }
        foreach (var requesterId in input.RequesterDivisionIds)
        {
            await using var remove = new SqlCommand("DELETE FROM dbo.TDSTLegalResponsibility WHERE CompanyID=@company AND RequesterDivisionID=@requester", db, tx);
            remove.Parameters.AddWithValue("@company", CompanyId); remove.Parameters.AddWithValue("@requester", requesterId); await remove.ExecuteNonQueryAsync(token);
            await using var insert = new SqlCommand("INSERT dbo.TDSTLegalResponsibility(CompanyID,RequesterDivisionID,ResponsibleDivisionID,UpdatedBy) VALUES(@company,@requester,@division,@user)", db, tx);
            insert.Parameters.AddWithValue("@company", CompanyId); insert.Parameters.AddWithValue("@requester", requesterId); insert.Parameters.AddWithValue("@division", input.ResponsibleDivisionId); insert.Parameters.AddWithValue("@user", UserId); await insert.ExecuteNonQueryAsync(token);
            foreach (var departmentId in input.DepartmentIds)
            {
                await using var dep = new SqlCommand("INSERT dbo.TDSTLegalResponsibilityDepartment(CompanyID,RequesterDivisionID,DepartmentID) VALUES(@company,@requester,@department)", db, tx);
                dep.Parameters.AddWithValue("@company", CompanyId); dep.Parameters.AddWithValue("@requester", requesterId); dep.Parameters.AddWithValue("@department", departmentId); await dep.ExecuteNonQueryAsync(token);
            }
        }
        await tx.CommitAsync(token);
        return Ok(new { saved = true });
    }


}
