using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class TimeSystemSettingsController
{
    public sealed record ResponsibilityRequest(
        List<long> RequesterDivisionIds,
        long ResponsibleDivisionId,
        List<long> DepartmentIds);

    [HttpGet("responsibility")]
    public async Task<IActionResult> Responsibility(CancellationToken token)
    {
        if (!TryScope(out var companyId, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, "VIEW", token)) return Forbid();
        var canEdit = await Can(connection, "EDIT", token);
        await using var command = new SqlCommand("""
SELECT OrgUnitID, UnitType, ParentOrgUnitID, NameTH FROM dbo.TDADOrganizationUnit
WHERE CompanyID=@CompanyID AND OwnerType='C' AND IsActive=1 AND UnitType IN ('DIV','DEP') ORDER BY NameTH;
SELECT RequesterDivisionID, ResponsibleDivisionID FROM dbo.TDTMResponsibility WHERE CompanyID=@CompanyID;
SELECT RequesterDivisionID, DepartmentID FROM dbo.TDTMResponsibilityDepartment WHERE CompanyID=@CompanyID;
""", connection);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        var units = new List<object>();
        var assignments = new List<object>();
        var departments = new List<object>();
        await using var reader = await command.ExecuteReaderAsync(token);
        while (await reader.ReadAsync(token))
            units.Add(new { id = reader.GetInt64(0), type = reader.GetString(1), parentId = reader.IsDBNull(2) ? (long?)null : reader.GetInt64(2), name = reader.GetString(3) });
        await reader.NextResultAsync(token);
        while (await reader.ReadAsync(token))
            assignments.Add(new { requesterId = reader.GetInt64(0), divisionId = reader.GetInt64(1) });
        await reader.NextResultAsync(token);
        while (await reader.ReadAsync(token))
            departments.Add(new { requesterId = reader.GetInt64(0), departmentId = reader.GetInt64(1) });
        return Ok(new { units, assignments, departments, canEdit });
    }

    [HttpPut("responsibility")]
    public async Task<IActionResult> SaveResponsibility(ResponsibilityRequest? input, CancellationToken token)
    {
        if (input?.RequesterDivisionIds is null || input.DepartmentIds is null ||
            input.RequesterDivisionIds.Count is 0 or > 500 || input.DepartmentIds.Count > 500 ||
            input.ResponsibleDivisionId <= 0 || input.RequesterDivisionIds.Any(id => id <= 0) ||
            input.DepartmentIds.Any(id => id <= 0) ||
            input.RequesterDivisionIds.Distinct().Count() != input.RequesterDivisionIds.Count ||
            input.DepartmentIds.Distinct().Count() != input.DepartmentIds.Count)
            return BadRequest();

        if (!TryScope(out var companyId, out var userId)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, "EDIT", token)) return Forbid();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var check = new SqlCommand("""
SELECT COUNT(*) FROM dbo.TDADOrganizationUnit WITH (HOLDLOCK)
WHERE CompanyID=@CompanyID AND OwnerType='C' AND IsActive=1 AND OrgUnitID=@Id
  AND UnitType=@Type AND (@Type='DIV' OR ParentOrgUnitID=@DivisionID);
""", connection, transaction);
        Add(check, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(check, "@DivisionID", SqlDbType.BigInt, input.ResponsibleDivisionId);
        check.Parameters.Add("@Id", SqlDbType.BigInt);
        check.Parameters.Add("@Type", SqlDbType.VarChar, 3);
        foreach (var (id, type) in input.RequesterDivisionIds.Append(input.ResponsibleDivisionId)
                     .Select(id => (id, "DIV")).Concat(input.DepartmentIds.Select(id => (id, "DEP"))))
        {
            check.Parameters["@Id"].Value = id;
            check.Parameters["@Type"].Value = type;
            if (Convert.ToInt32(await check.ExecuteScalarAsync(token)) != 1)
                return BadRequest(new { message = "ฝ่ายหรือแผนกไม่ถูกต้อง" });
        }

        foreach (var requesterId in input.RequesterDivisionIds.Order())
        {
            await using var command = new SqlCommand("""
DELETE FROM dbo.TDTMResponsibility WHERE CompanyID=@CompanyID AND RequesterDivisionID=@RequesterID;
INSERT dbo.TDTMResponsibility (CompanyID, RequesterDivisionID, ResponsibleDivisionID, UpdatedBy)
VALUES (@CompanyID, @RequesterID, @DivisionID, @UserID);
""", connection, transaction);
            Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
            Add(command, "@RequesterID", SqlDbType.BigInt, requesterId);
            Add(command, "@DivisionID", SqlDbType.BigInt, input.ResponsibleDivisionId);
            Add(command, "@UserID", SqlDbType.BigInt, userId);
            await command.ExecuteNonQueryAsync(token);
            foreach (var departmentId in input.DepartmentIds)
            {
                await using var department = new SqlCommand("INSERT dbo.TDTMResponsibilityDepartment (CompanyID, RequesterDivisionID, DepartmentID) VALUES (@CompanyID, @RequesterID, @DepartmentID)", connection, transaction);
                Add(department, "@CompanyID", SqlDbType.BigInt, companyId);
                Add(department, "@RequesterID", SqlDbType.BigInt, requesterId);
                Add(department, "@DepartmentID", SqlDbType.BigInt, departmentId);
                await department.ExecuteNonQueryAsync(token);
            }
        }
        await transaction.CommitAsync(token);
        return Ok(new { saved = true });
    }
}
