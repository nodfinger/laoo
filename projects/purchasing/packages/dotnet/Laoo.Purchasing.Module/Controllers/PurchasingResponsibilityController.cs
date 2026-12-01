using System.Data;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooPurchasingModule.Controllers;

[ApiController, Authorize, Route("api/purchasing/responsibility")]
public sealed class PurchasingResponsibilityController(IConfiguration configuration) : ControllerBase
{
    public sealed record PrimaryOrganizationInput(long DivisionId, List<long> DepartmentIds);
    private bool Scope(out long company, out long user) => long.TryParse(User.FindFirst("company_id")?.Value, out company) & long.TryParse(User.FindFirst("user_id")?.Value, out user) && company > 0 && user > 0;

    [HttpGet("primary-organization")]
    public async Task<IActionResult> GetPrimary(CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, "69001", "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("SELECT OrgUnitID,UnitType FROM dbo.TDAPPurchasePrimaryOrganization WHERE CompanyID=@company", db);
        q.Parameters.AddWithValue("@company", company);
        long? divisionId = null;
        var departmentIds = new List<long>();
        await using var reader = await q.ExecuteReaderAsync(token);
        while (await reader.ReadAsync(token))
            if (reader.GetString(1) == "DIV") divisionId = reader.GetInt64(0);
            else departmentIds.Add(reader.GetInt64(0));
        return Ok(new { divisionId, departmentIds });
    }

    [HttpPut("primary-organization")]
    public async Task<IActionResult> SavePrimary([FromBody] PrimaryOrganizationInput input, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        if (input is null || input.DivisionId <= 0 || input.DepartmentIds is null ||
            input.DepartmentIds.Count > 500 || input.DepartmentIds.Any(id => id <= 0) ||
            input.DepartmentIds.Distinct().Count() != input.DepartmentIds.Count)
            return BadRequest(new { message = "ข้อมูลฝ่ายหรือแผนกไม่ถูกต้อง" });
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, "69001", "EDIT", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var check = new SqlCommand("SELECT COUNT(*) FROM dbo.TDADOrganizationUnit WHERE CompanyID=@company AND OwnerType='C' AND IsActive=1 AND OrgUnitID=@id AND UnitType=@type AND (@type='DIV' OR ParentOrgUnitID=@division)", db, tx);
        check.Parameters.AddWithValue("@company", company);
        check.Parameters.AddWithValue("@division", input.DivisionId);
        check.Parameters.Add("@id", SqlDbType.BigInt);
        check.Parameters.Add("@type", SqlDbType.VarChar, 3);
        foreach (var (id, type) in new[] { (input.DivisionId, "DIV") }.Concat(input.DepartmentIds.Select(id => (id, "DEP"))))
        {
            check.Parameters["@id"].Value = id;
            check.Parameters["@type"].Value = type;
            if (Convert.ToInt32(await check.ExecuteScalarAsync(token)) != 1)
                return BadRequest(new { message = "ฝ่ายหรือแผนกไม่ถูกต้อง หรือแผนกไม่ได้อยู่ในฝ่ายที่เลือก" });
        }
        await using var delete = new SqlCommand("DELETE FROM dbo.TDAPPurchasePrimaryOrganization WHERE CompanyID=@company", db, tx);
        delete.Parameters.AddWithValue("@company", company);
        await delete.ExecuteNonQueryAsync(token);
        await using var insert = new SqlCommand("INSERT dbo.TDAPPurchasePrimaryOrganization(CompanyID,OrgUnitID,UnitType,UpdatedBy) VALUES(@company,@id,@type,@user)", db, tx);
        insert.Parameters.AddWithValue("@company", company);
        insert.Parameters.AddWithValue("@user", user);
        insert.Parameters.Add("@id", SqlDbType.BigInt);
        insert.Parameters.Add("@type", SqlDbType.VarChar, 3);
        foreach (var (id, type) in new[] { (input.DivisionId, "DIV") }.Concat(input.DepartmentIds.Select(id => (id, "DEP"))))
        {
            insert.Parameters["@id"].Value = id;
            insert.Parameters["@type"].Value = type;
            await insert.ExecuteNonQueryAsync(token);
        }
        await tx.CommitAsync(token);
        return Ok(new { saved = true });
    }

    [HttpGet("for-request")]
    public async Task<IActionResult> ForRequest([FromQuery] long? requestId, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("""
DECLARE @responsible bigint,@orgDivision bigint=NULL,@orgDepartment bigint=NULL,@orgRequester bigint=@user;
IF @requestId IS NULL
    SELECT @responsible=(
""" + "\n" + PurchasingRequestController.FirstConfiguredResponsibleUser + "\n" + """
    );
ELSE
    SELECT @responsible=ResponsibleUserID FROM dbo.TDAPPurchaseRequest
    WHERE CompanyID=@company AND RequestID=@requestId AND dbo.LaooMenuDataAccessAllowed(@company,@user,RequesterUserID,N'69002',N'VIEW')=1;
SELECT TOP (1) E.EmployeeID,E.FullName,COALESCE(E.NickName,N'')
FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID
WHERE UE.CompanyID=@company AND UE.UserID=@responsible AND UE.IsActive=1 AND E.IsActive=1 ORDER BY E.FullName,E.EmployeeID;
""", db);
        q.Parameters.AddWithValue("@company", company);
        q.Parameters.AddWithValue("@user", user);
        q.Parameters.AddWithValue("@requestId", (object?)requestId ?? DBNull.Value);
        var items = new List<object>();
        await using var r = await q.ExecuteReaderAsync(token);
        while (await r.ReadAsync(token)) items.Add(new { id=r.GetInt64(0), name=r.GetString(1), nickname=r.GetString(2) });
        return Ok(new { items });
    }

    [HttpGet]
    public async Task<IActionResult> Get(CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase")); await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, "69001", "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("""
SELECT OrgUnitID,UnitType,NameTH,ParentOrgUnitID FROM dbo.TDADOrganizationUnit WHERE CompanyID=@company AND OwnerType='C' AND IsActive=1 AND UnitType IN ('DIV','DEP') ORDER BY UnitCode,NameTH;
SELECT E.EmployeeID,E.FullName,COALESCE(E.NickName,N''),E.DepartmentOrgUnitID,COALESCE(D.NameTH,N'') FROM dbo.TDADEmployee E LEFT JOIN dbo.TDADOrganizationUnit D ON D.CompanyID=E.CompanyID AND D.OrgUnitID=E.DepartmentOrgUnitID WHERE E.CompanyID=@company AND E.IsActive=1 ORDER BY E.FullName,E.EmployeeID;
SELECT OrgUnitID,EmployeeID FROM dbo.TDAPPurchaseResponsibility WHERE CompanyID=@company;
""", db); q.Parameters.AddWithValue("@company", company);
        var units = new List<object>(); var employees = new List<object>(); var assignments = new List<object>();
        await using var r = await q.ExecuteReaderAsync(token);
        while (await r.ReadAsync(token)) units.Add(new { id=r.GetInt64(0),type=r.GetString(1),name=r.GetString(2),parentId=r.IsDBNull(3)?(long?)null:r.GetInt64(3) });
        await r.NextResultAsync(token); while (await r.ReadAsync(token)) employees.Add(new { id=r.GetInt64(0),name=r.GetString(1),nickname=r.GetString(2),departmentId=r.IsDBNull(3)?(long?)null:r.GetInt64(3),department=r.GetString(4) });
        await r.NextResultAsync(token); while (await r.ReadAsync(token)) assignments.Add(new { unitId=r.GetInt64(0),employeeId=r.GetInt64(1) });
        await r.CloseAsync();
        return Ok(new { units, employees, assignments, canEdit=await CompanyMenuAccess.IsAllowedAsync(db,User,"69001","EDIT",token) });
    }

    [HttpPut("{unitId:long}")]
    public async Task<IActionResult> Save(long unitId, [FromBody] List<long> employees, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        if (employees is null || employees.Count > 500 || employees.Any(x => x <= 0) || employees.Distinct().Count() != employees.Count) return BadRequest(new { message="ข้อมูลพนักงานไม่ถูกต้อง" });
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase")); await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db,User,"69001","EDIT",token)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,token);
        await using var check=new SqlCommand("SELECT COUNT(*) FROM dbo.TDADOrganizationUnit WHERE CompanyID=@company AND OrgUnitID=@unit AND OwnerType='C' AND IsActive=1 AND UnitType IN ('DIV','DEP')",db,tx);
        check.Parameters.AddWithValue("@company",company); check.Parameters.AddWithValue("@unit",unitId);
        if (Convert.ToInt32(await check.ExecuteScalarAsync(token)) != 1) return BadRequest(new { message="ไม่พบฝ่ายหรือแผนก" });
        foreach (var id in employees) { await using var e=new SqlCommand("SELECT COUNT(*) FROM dbo.TDADEmployee WHERE CompanyID=@company AND EmployeeID=@id AND IsActive=1",db,tx); e.Parameters.AddWithValue("@company",company);e.Parameters.AddWithValue("@id",id);if(Convert.ToInt32(await e.ExecuteScalarAsync(token))!=1)return BadRequest(new {message="ไม่พบพนักงานที่เลือก"}); }
        await using var delete=new SqlCommand("DELETE dbo.TDAPPurchaseResponsibility WHERE CompanyID=@company AND OrgUnitID=@unit",db,tx); delete.Parameters.AddWithValue("@company",company);delete.Parameters.AddWithValue("@unit",unitId);await delete.ExecuteNonQueryAsync(token);
        foreach(var id in employees) { await using var insert=new SqlCommand("INSERT dbo.TDAPPurchaseResponsibility(CompanyID,OrgUnitID,EmployeeID,CreateBy) VALUES(@company,@unit,@employee,@user)",db,tx);insert.Parameters.AddWithValue("@company",company);insert.Parameters.AddWithValue("@unit",unitId);insert.Parameters.AddWithValue("@employee",id);insert.Parameters.AddWithValue("@user",user);await insert.ExecuteNonQueryAsync(token); }
        await tx.CommitAsync(token);return Ok(new {saved=true});
    }
}
