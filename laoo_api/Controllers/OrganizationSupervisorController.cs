using System.Data;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using LaooApi.Security;

namespace LaooApi.Controllers;

[ApiController]
[Route("api/company/organization-supervisors")]
[Authorize]
public sealed class OrganizationSupervisorController(IConfiguration configuration) : ControllerBase
{
    [HttpGet]
    public async Task<IActionResult> List(CancellationToken token)
    {
        if (!TryCompany(out var companyId)) return Forbid();
        await using var connection = await Open(token);
        if (!await CompanyProjectPermission.IsAllowedAsync(connection, User, "10007", "VIEW", token)) return Forbid();
        const string sql = """
SELECT U.OrgUnitID,U.UnitType,U.UnitCode,U.NameTH,U.ParentOrgUnitID,
       S.SupervisorID,S.SupervisorType,S.EmployeeID,E.EmployeeCode,E.FullName,E.NickName,B.FullName,B.NickName
FROM dbo.TDADOrganizationUnit U
LEFT JOIN dbo.TDADOrganizationSupervisor S ON S.CompanyID=U.CompanyID AND S.OrgUnitID=U.OrgUnitID AND S.IsActive=1
LEFT JOIN dbo.TDADEmployee E ON E.EmployeeID=S.EmployeeID AND E.CompanyID=U.CompanyID AND E.IsActive=1
LEFT JOIN dbo.TDADSeniorSupervisorTree T ON T.CompanyID=S.CompanyID AND T.EmployeeID=S.EmployeeID AND S.SupervisorType='DIVISION_MANAGER'
LEFT JOIN dbo.TDADEmployee B ON B.CompanyID=T.CompanyID AND B.EmployeeID=T.SupervisorEmployeeID AND B.IsActive=1
WHERE U.CompanyID=@company AND U.OwnerType='C' AND U.IsActive=1 AND U.UnitType IN (N'DIV',N'DEP')
ORDER BY CASE WHEN U.UnitType=N'DIV' THEN 0 ELSE 1 END,U.UnitCode;
""";
        await using var command = new SqlCommand(sql, connection);
        command.Parameters.Add("@company", SqlDbType.BigInt).Value = companyId;
        await using var reader = await command.ExecuteReaderAsync(token);
        var rows = new List<object>();
        while (await reader.ReadAsync(token))
        {
            rows.Add(new
            {
                orgUnitId = reader.GetInt64(0),
                unitType = reader.GetString(1),
                unitCode = reader.GetString(2),
                nameTh = reader.GetString(3),
                parentOrgUnitId = reader.IsDBNull(4) ? (long?)null : reader.GetInt64(4),
                supervisorId = reader.IsDBNull(5) ? (long?)null : reader.GetInt64(5),
                supervisorType = reader.IsDBNull(6) ? null : reader.GetString(6),
                employeeId = reader.IsDBNull(7) ? (long?)null : reader.GetInt64(7),
                employeeCode = reader.IsDBNull(8) ? null : reader.GetString(8),
                employeeName = reader.IsDBNull(9) ? null : reader.GetString(9),
                managerSupervisorName = reader.IsDBNull(11)?null:reader.GetString(11),
                managerSupervisorNickname = reader.IsDBNull(12)?null:reader.GetString(12),
                employeeNickName = reader.IsDBNull(10) ? null : reader.GetString(10),
            });
        }
        return Ok(rows);
    }

    [HttpGet("{orgUnitId:long}/candidates")]
    public async Task<IActionResult> Candidates(long orgUnitId, CancellationToken token)
    {
        if (!TryCompany(out var companyId)) return Forbid();
        await using var connection = await Open(token);
        if (!await CompanyProjectPermission.IsAllowedAsync(connection, User, "10007", "VIEW", token)) return Forbid();
        await using var command = new SqlCommand("""
SELECT E.EmployeeID,E.EmployeeCode,E.FullName,COALESCE(E.NickName,N''),P.PositionLevelCode,COALESCE(NULLIF(L.ShortCode,N''),L.Name,P.PositionLevelCode)
FROM dbo.TDADEmployee E
JOIN dbo.TDADOrganizationUnit U ON U.CompanyID=E.CompanyID AND U.OrgUnitID=@unit AND U.OwnerType='C' AND U.IsActive=1
LEFT JOIN dbo.TDSTTravelPositionLevel P ON P.CompanyID=E.CompanyID AND P.PositionCode=E.PositionCode
LEFT JOIN dbo.TDSTMaster L ON L.OwnerType='C' AND L.OwnerCompanyID=E.CompanyID AND ISNULL(L.OwnerPartnerID,0)=0 AND L.MasterGroupCode='016' AND L.MasterCode=P.PositionLevelCode
WHERE E.CompanyID=@company AND E.IsActive=1
AND U.UnitType IN (N'DIV',N'DEP')
ORDER BY E.FullName,E.EmployeeID;
SELECT MasterCode,COALESCE(NULLIF(ShortCode,N''),Name,MasterCode)
FROM dbo.TDSTMaster WHERE OwnerType=N'C' AND ISNULL(OwnerPartnerID,0)=0 AND OwnerCompanyID=@company AND MasterGroupCode=N'016'
ORDER BY Seq,Name,MasterCode;
""", connection);
        command.Parameters.AddWithValue("@company",companyId);
        command.Parameters.AddWithValue("@unit",orgUnitId);
        await using var reader = await command.ExecuteReaderAsync(token);
        var items = new List<object>();
        while (await reader.ReadAsync(token)) items.Add(new { id=reader.GetInt64(0),code=reader.GetString(1),name=reader.GetString(2),nickname=reader.GetString(3),levelCode=reader.IsDBNull(4)?null:reader.GetString(4),level=reader.IsDBNull(5)?null:reader.GetString(5) });
        var levels = new List<object>();
        await reader.NextResultAsync(token);
        while (await reader.ReadAsync(token)) levels.Add(new { code=reader.GetString(0), name=reader.GetString(1) });
        return Ok(new { items, levels });
    }

    [HttpPut("{orgUnitId:long}")]
    public async Task<IActionResult> Save(long orgUnitId, SupervisorRequest request, CancellationToken token)
    {
        if (!TryCompany(out var companyId)) return Forbid();
        if (request.EmployeeId <= 0) return BadRequest(new { message = "กรุณาเลือกผู้บังคับบัญชา" });
        await using var connection = await Open(token);
        if (!await CompanyProjectPermission.IsAllowedAsync(connection, User, "10007", "EDIT", token)) return Forbid();
        const string sql = """
DECLARE @unitType nvarchar(20), @expected nvarchar(30);
SELECT @unitType=UnitType FROM dbo.TDADOrganizationUnit WHERE OrgUnitID=@unit AND CompanyID=@company AND OwnerType='C' AND IsActive=1;
IF @unitType IS NULL THROW 50020,'ไม่พบหน่วยงานของ Customer',1;
SET @expected=CASE WHEN @unitType=N'DIV' THEN N'DIVISION_MANAGER' WHEN @unitType=N'DEP' THEN N'DEPARTMENT_HEAD' ELSE N'' END;
IF @expected<>@type THROW 50021,'ประเภทผู้บังคับบัญชาไม่ตรงกับหน่วยงาน',1;
IF NOT EXISTS (SELECT 1 FROM dbo.TDADEmployee WHERE EmployeeID=@employee AND CompanyID=@company AND IsActive=1)
    THROW 50022,'ไม่พบพนักงานของ Customer',1;
UPDATE dbo.TDADOrganizationSupervisor SET EmployeeID=@employee,IsActive=1,UpdateDate=SYSUTCDATETIME(),UpdateBy=@user WHERE CompanyID=@company AND OrgUnitID=@unit AND SupervisorType=@type;
IF @@ROWCOUNT=0 INSERT dbo.TDADOrganizationSupervisor(CompanyID,OrgUnitID,EmployeeID,SupervisorType,CreateDate,CreateBy) VALUES(@company,@unit,@employee,@type,SYSUTCDATETIME(),@user);
""";
        await using var command = new SqlCommand(sql, connection);
        command.Parameters.Add("@company", SqlDbType.BigInt).Value = companyId;
        command.Parameters.Add("@unit", SqlDbType.BigInt).Value = orgUnitId;
        command.Parameters.Add("@employee", SqlDbType.BigInt).Value = request.EmployeeId;
        command.Parameters.Add("@type", SqlDbType.NVarChar, 30).Value = request.SupervisorType.Trim();
        command.Parameters.Add("@user", SqlDbType.BigInt).Value = CurrentUserId();
        await command.ExecuteNonQueryAsync(token);
        return Ok(new { message = "บันทึกผู้บังคับบัญชาสำเร็จ" });
    }

    [HttpGet("senior-tree")]
    public async Task<IActionResult> SeniorTree(CancellationToken token)
    {
        if (!TryCompany(out var companyId)) return Forbid();
        await using var db = await Open(token);
        if (!await CompanyProjectPermission.IsAllowedAsync(db, User, "10007", "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("""
SELECT E.EmployeeID,E.FullName,COALESCE(E.NickName,N''),COALESCE(NULLIF(L.ShortCode,N''),L.Name,N''),T.SupervisorEmployeeID
FROM dbo.TDADEmployee E
JOIN dbo.TDSTTravelPositionLevel P ON P.CompanyID=E.CompanyID AND P.PositionCode=E.PositionCode
JOIN dbo.TDSTMaster L ON L.OwnerType='C' AND ISNULL(L.OwnerPartnerID,0)=0 AND L.OwnerCompanyID=E.CompanyID AND L.MasterGroupCode='016' AND L.MasterCode=P.PositionLevelCode
LEFT JOIN dbo.TDADSeniorSupervisorTree T ON T.CompanyID=E.CompanyID AND T.EmployeeID=E.EmployeeID
WHERE E.CompanyID=@company AND E.IsActive=1
ORDER BY L.Seq,E.FullName,E.EmployeeID
""", db);
        q.Parameters.AddWithValue("@company", companyId);
        var employees = new List<object>();
        await using var reader = await q.ExecuteReaderAsync(token);
        while (await reader.ReadAsync(token))
            employees.Add(new { id=reader.GetInt64(0), name=reader.GetString(1), nickname=reader.GetString(2), level=reader.GetString(3), parentId=reader.IsDBNull(4)?(long?)null:reader.GetInt64(4) });
        return Ok(employees);
    }

    [HttpPut("senior-tree/{employeeId:long}")]
    public async Task<IActionResult> SaveSeniorTree(long employeeId, SeniorSupervisorRequest request, CancellationToken token, [FromQuery] long? divisionId=null)
    {
        if (!TryCompany(out var companyId)) return Forbid();
        await using var db = await Open(token);
        if (!await CompanyProjectPermission.IsAllowedAsync(db, User, "10007", "EDIT", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var command = new SqlCommand("""
IF @division IS NOT NULL AND NOT EXISTS(
 SELECT 1 FROM dbo.TDADOrganizationSupervisor S WITH(UPDLOCK,HOLDLOCK)
 JOIN dbo.TDADOrganizationUnit U ON U.CompanyID=S.CompanyID AND U.OrgUnitID=S.OrgUnitID AND U.IsActive=1 AND U.UnitType='DIV' AND U.OwnerType='C'
 WHERE S.CompanyID=@company AND S.OrgUnitID=@division AND S.EmployeeID=@employee AND S.SupervisorType='DIVISION_MANAGER' AND S.IsActive=1)
 THROW 50001,N'ผู้จัดการฝ่ายเปลี่ยนแล้ว กรุณาโหลดใหม่',1;
IF @parent IS NOT NULL AND NOT EXISTS(
 SELECT 1 FROM dbo.TDADEmployee E
 JOIN dbo.TDSTTravelPositionLevel EP ON EP.CompanyID=E.CompanyID AND EP.PositionCode=E.PositionCode
 JOIN dbo.TDSTMaster EL ON EL.OwnerType='C' AND ISNULL(EL.OwnerPartnerID,0)=0 AND EL.OwnerCompanyID=E.CompanyID AND EL.MasterGroupCode='016' AND EL.MasterCode=EP.PositionLevelCode
 JOIN dbo.TDADEmployee B ON B.CompanyID=E.CompanyID AND B.EmployeeID=@parent AND B.IsActive=1
 JOIN dbo.TDSTTravelPositionLevel BP ON BP.CompanyID=B.CompanyID AND BP.PositionCode=B.PositionCode
 JOIN dbo.TDSTMaster BL ON BL.OwnerType='C' AND ISNULL(BL.OwnerPartnerID,0)=0 AND BL.OwnerCompanyID=B.CompanyID AND BL.MasterGroupCode='016' AND BL.MasterCode=BP.PositionLevelCode
 WHERE E.CompanyID=@company AND E.EmployeeID=@employee AND E.IsActive=1 AND
 ((@division IS NOT NULL AND UPPER(COALESCE(NULLIF(EL.ShortCode,N''),EL.Name)) LIKE 'R[0-9]%' AND UPPER(COALESCE(NULLIF(BL.ShortCode,N''),BL.Name)) LIKE 'R[0-9]%'
 AND TRY_CONVERT(int,SUBSTRING(COALESCE(NULLIF(BL.ShortCode,N''),BL.Name),2,30)) = TRY_CONVERT(int,SUBSTRING(COALESCE(NULLIF(EL.ShortCode,N''),EL.Name),2,30))-1)
 OR (UPPER(COALESCE(NULLIF(EL.ShortCode,N''),EL.Name))='R2' AND UPPER(COALESCE(NULLIF(BL.ShortCode,N''),BL.Name))='R1')
 OR (UPPER(COALESCE(NULLIF(EL.ShortCode,N''),EL.Name))='R3' AND UPPER(COALESCE(NULLIF(BL.ShortCode,N''),BL.Name))='R2'))
) THROW 50001,N'กรุณาเลือกระดับผู้บังคับบัญชาให้ถูกต้อง',1;
IF @division IS NULL AND @parent IS NOT NULL AND EXISTS(SELECT 1 FROM dbo.TDADSeniorSupervisorTree WITH(UPDLOCK,HOLDLOCK)
 WHERE CompanyID=@company AND EmployeeID=@employee AND SupervisorEmployeeID<>@parent)
 THROW 50001,N'พนักงานคนนี้มีผู้บังคับบัญชาแล้ว กรุณานำออกจากสายเดิมก่อน',1;
DELETE dbo.TDADSeniorSupervisorTree WHERE CompanyID=@company AND EmployeeID=@employee;
IF @parent IS NOT NULL INSERT dbo.TDADSeniorSupervisorTree(CompanyID,EmployeeID,SupervisorEmployeeID,UpdatedBy) VALUES(@company,@employee,@parent,@user);
""", db, tx);
        command.Parameters.AddWithValue("@company",companyId);
        command.Parameters.AddWithValue("@employee",employeeId);
        command.Parameters.AddWithValue("@division",(object?)divisionId ?? DBNull.Value);
        command.Parameters.AddWithValue("@parent",(object?)request.SupervisorEmployeeId ?? DBNull.Value);
        command.Parameters.AddWithValue("@user",CurrentUserId());
        try { await command.ExecuteNonQueryAsync(token); await tx.CommitAsync(token); }
        catch (SqlException ex) when (ex.Number==50001) { await tx.RollbackAsync(token); return BadRequest(new { message=ex.Message }); }
        return Ok(new { saved=true });
    }

    private bool TryCompany(out long companyId) => long.TryParse(User.FindFirstValue("company_id"), out companyId) && User.FindFirstValue("user_type") == "COMPANY_USER";
    private long CurrentUserId() => long.TryParse(User.FindFirstValue("user_id"), out var id) ? id : 0;
    private async Task<SqlConnection> Open(CancellationToken token)
    {
        var connection = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await connection.OpenAsync(token);
        return connection;
    }
}

public sealed record SupervisorRequest(long EmployeeId, string SupervisorType);
public sealed record SeniorSupervisorRequest(long? SupervisorEmployeeId);
