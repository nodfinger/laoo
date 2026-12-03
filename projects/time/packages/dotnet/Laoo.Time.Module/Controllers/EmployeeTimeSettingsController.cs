using System.Data;
using System.Security.Claims;
using System.Text.Json;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooTimeModule.Controllers;

[ApiController]
[Authorize]
[Route("api/time/employee-settings")]
public sealed class EmployeeTimeSettingsController(IConfiguration configuration)
    : ControllerBase
{
    private const string MenuCode = "28001";

    public sealed record EmployeeTimeSettingsUpdateRequest(
        bool RequiresAttendance,
        string? DeviceCode,
        DateOnly EffectiveFrom,
        string? Reason,
        string? RequirementRowVersion,
        string? DeviceCodeRowVersion,
        bool UpdateCard = false,
        string? CardNumber = null,
        string? CardRowVersion = null);

    [HttpGet("actions")]
    public async Task<IActionResult> Actions(CancellationToken token)
    {
        if (!TryScope(out _, out _)) return Forbid();
        await using var connection = await Open(token);
        return Ok(new
        {
            menuCode = MenuCode,
            caption = await Caption(connection, token),
            screenType = 2,
            view = await CompanyMenuAccess.IsAllowedAsync(
                connection, User, MenuCode, "VIEW", token),
            edit = await CompanyMenuAccess.IsAllowedAsync(
                connection, User, MenuCode, "EDIT", token),
            create = false,
            delete = false,
        });
    }

    [HttpGet]
    public async Task<IActionResult> List(
        [FromQuery] string? search,
        [FromQuery] bool? isActive,
        [FromQuery] string? requirementCode,
        [FromQuery] long? divisionOrgUnitId,
        [FromQuery] long? departmentOrgUnitId,
        [FromQuery] int page = 1,
        [FromQuery] int pageSize = 30,
        CancellationToken token = default,
        [FromQuery] string? activeValues = null,
        [FromQuery] string? requirementValues = null,
        [FromQuery] string? divisionValues = null,
        [FromQuery] string? departmentValues = null)
    {
        if (!TryScope(out var companyId, out var userId)) return Forbid();
        if (page < 1 || pageSize is < 1 or > 100)
            return BadRequest(new { message = "หน้าหรือจำนวนรายการต่อหน้าไม่ถูกต้อง" });

        requirementCode = Clean(requirementCode)?.ToUpperInvariant();
        if (requirementCode is not null and not "REQUIRED" and not "EXEMPT")
            return BadRequest(new { message = "สถานะการลงเวลาทำงานไม่ถูกต้อง" });

        await using var connection = await Open(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(
                connection, User, MenuCode, "VIEW", token))
            return Forbid();

        search = Clean(search);
        const string fromSql = """
FROM dbo.TDADEmployee E
LEFT JOIN dbo.TDADOrganizationUnit DV
  ON DV.OrgUnitID=E.DivisionOrgUnitID AND DV.CompanyID=E.CompanyID
LEFT JOIN dbo.TDADOrganizationUnit DP
  ON DP.OrgUnitID=E.DepartmentOrgUnitID AND DP.CompanyID=E.CompanyID
LEFT JOIN dbo.TDTMEmployeeAttendanceCard EC
  ON EC.CompanyID=E.CompanyID AND EC.EmployeeID=E.EmployeeID
OUTER APPLY
(
    SELECT TOP (1) R.AttendanceRequirementID,R.RequirementCode,
           R.EffectiveFrom,R.EffectiveTo,R.Reason,
           CONVERT(varchar(32),R.RowVersion,2) RowVersion
    FROM dbo.TDTMAttendanceRequirement R
    WHERE R.CompanyID=E.CompanyID AND R.EmployeeID=E.EmployeeID
      AND R.EffectiveFrom<=@BusinessDate
      AND (R.EffectiveTo IS NULL OR R.EffectiveTo>=@BusinessDate)
    ORDER BY R.EffectiveFrom DESC,R.AttendanceRequirementID DESC
) AR
OUTER APPLY
(
    SELECT TOP (1) D.DeviceCodeAssignmentID,D.DeviceCode,
           D.EffectiveFromDateTime,D.EffectiveToDateTime,
           CONVERT(varchar(32),D.RowVersion,2) RowVersion
    FROM dbo.TDTMAttendanceDeviceCodeAssignment D
    WHERE D.CompanyID=E.CompanyID AND D.EmployeeID=E.EmployeeID
      AND D.EffectiveFromDateTime<=@BusinessNow
      AND (D.EffectiveToDateTime IS NULL OR D.EffectiveToDateTime>@BusinessNow)
    ORDER BY D.EffectiveFromDateTime DESC,D.DeviceCodeAssignmentID DESC
) DC
WHERE E.CompanyID=@CompanyID
  AND (@IsActive IS NULL OR E.IsActive=@IsActive)
  AND (@RequirementCode IS NULL OR ISNULL(AR.RequirementCode,'REQUIRED')=@RequirementCode)
  AND (@DivisionOrgUnitID IS NULL OR E.DivisionOrgUnitID=@DivisionOrgUnitID)
  AND (@DepartmentOrgUnitID IS NULL OR E.DepartmentOrgUnitID=@DepartmentOrgUnitID)
  AND (@ActiveValues IS NULL OR CONVERT(varchar(1),E.IsActive) IN (SELECT value FROM STRING_SPLIT(@ActiveValues,',')))
  AND (@RequirementValues IS NULL OR ISNULL(AR.RequirementCode,'REQUIRED') IN (SELECT value FROM STRING_SPLIT(@RequirementValues,',')))
  AND (@DivisionValues IS NULL OR E.DivisionOrgUnitID IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@DivisionValues,',')))
  AND (@DepartmentValues IS NULL OR E.DepartmentOrgUnitID IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@DepartmentValues,',')))
  AND (@Search IS NULL OR E.EmployeeCode LIKE N'%'+@Search+N'%'
       OR E.FullName LIKE N'%'+@Search+N'%'
       OR E.NickName LIKE N'%'+@Search+N'%'
       OR DV.NameTH LIKE N'%'+@Search+N'%'
       OR DP.NameTH LIKE N'%'+@Search+N'%'
       OR DC.DeviceCode LIKE N'%'+@Search+N'%')
  AND
  (
      EXISTS
      (
          SELECT 1 FROM dbo.TDADUser U
          WHERE U.CompanyID=@CompanyID AND U.UserID=@UserID
            AND U.IsActive=1 AND U.IsCompanyAdmin=1
      )
      OR EXISTS
      (
          SELECT 1
          FROM dbo.TDTMEmployeeDataScopeGrant G
          WHERE G.CompanyID=@CompanyID AND G.IsActive=1
            AND G.EffectiveFrom<=@BusinessNow
            AND (G.EffectiveTo IS NULL OR G.EffectiveTo>@BusinessNow)
            AND
            (
                G.UserID=@UserID
                OR G.RoleGroupID IN
                (
                    SELECT ERG.RoleGroupID
                    FROM dbo.TDADUserEmployee UE
                    JOIN dbo.TDADEmployeeRoleGroup ERG
                      ON ERG.EmployeeID=UE.EmployeeID AND ERG.IsActive=1
                     AND ERG.EffectiveFrom<=@BusinessDate
                     AND (ERG.EffectiveTo IS NULL OR ERG.EffectiveTo>=@BusinessDate)
                    WHERE UE.CompanyID=@CompanyID AND UE.UserID=@UserID
                      AND UE.IsActive=1
                )
            )
            AND
            (
                G.ScopeTypeCode='ALL'
                OR
                (
                    G.ScopeTypeCode='SELF' AND EXISTS
                    (
                        SELECT 1 FROM dbo.TDADUserEmployee UE
                        WHERE UE.CompanyID=@CompanyID AND UE.UserID=@UserID
                          AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
                    )
                )
            )
      )
  )
""";

        await using var count = new SqlCommand(
            $"SELECT COUNT_BIG(1) {fromSql}", connection);
        BindFilters(count, companyId, userId, search, isActive, requirementCode,
            divisionOrgUnitId, departmentOrgUnitId);
        BindMultipleFilters(count, activeValues, requirementValues, divisionValues, departmentValues);
        var total = Convert.ToInt64(await count.ExecuteScalarAsync(token));

        await using var command = new SqlCommand($"""
SELECT E.EmployeeID,E.EmployeeCode,E.FullName,E.NickName,
       E.DivisionOrgUnitID,DV.NameTH DivisionName,
       E.DepartmentOrgUnitID,DP.NameTH DepartmentName,E.IsActive,
       ISNULL(AR.RequirementCode,'REQUIRED') RequirementCode,
       AR.EffectiveFrom,AR.EffectiveTo,AR.Reason,AR.RowVersion RequirementRowVersion,
       DC.DeviceCode,DC.EffectiveFromDateTime,DC.RowVersion DeviceCodeRowVersion,
       CASE WHEN EXISTS
       (
           SELECT 1 FROM dbo.TDADUserEmployee UE
           JOIN dbo.TDADUser U ON U.UserID=UE.UserID AND U.CompanyID=UE.CompanyID
           WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID
             AND UE.IsActive=1 AND U.IsActive=1
       ) THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END HasActiveLogin,
       EC.CardNumber,CONVERT(varchar(16),EC.RowVersion,2) CardRowVersion
{fromSql}
ORDER BY E.EmployeeCode,E.EmployeeID
OFFSET @Offset ROWS FETCH NEXT @Take ROWS ONLY;
""", connection);
        BindFilters(command, companyId, userId, search, isActive, requirementCode,
            divisionOrgUnitId, departmentOrgUnitId);
        BindMultipleFilters(command, activeValues, requirementValues, divisionValues, departmentValues);
        command.Parameters.Add("@Offset", SqlDbType.Int).Value = (page - 1) * pageSize;
        command.Parameters.Add("@Take", SqlDbType.Int).Value = pageSize;

        await using var reader = await command.ExecuteReaderAsync(token);
        var items = new List<object>();
        while (await reader.ReadAsync(token))
        {
            items.Add(new
            {
                employeeId = reader.GetInt64(0),
                employeeCode = reader.GetString(1),
                fullName = reader.GetString(2),
                nickName = Text(reader, 3),
                divisionOrgUnitId = Long(reader, 4),
                divisionName = Text(reader, 5),
                departmentOrgUnitId = Long(reader, 6),
                departmentName = Text(reader, 7),
                isActive = reader.GetBoolean(8),
                requiresAttendance = reader.GetString(9) == "REQUIRED",
                requirementCode = reader.GetString(9),
                requirementEffectiveFrom = Date(reader, 10),
                requirementEffectiveTo = Date(reader, 11),
                requirementReason = Text(reader, 12),
                requirementRowVersion = Text(reader, 13),
                deviceCode = Text(reader, 14),
                deviceCodeEffectiveFrom = DateTimeValue(reader, 15),
                deviceCodeRowVersion = Text(reader, 16),
                hasActiveLogin = reader.GetBoolean(17),
                cardNumber = Text(reader, 18),
                cardRowVersion = Text(reader, 19),
            });
        }

        return Ok(new { total, page, pageSize, items });
    }

    [HttpGet("organization-filters")]
    public async Task<IActionResult> OrganizationFilters(CancellationToken token)
    {
        if (!TryScope(out var companyId, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(
                connection, User, MenuCode, "VIEW", token))
            return Forbid();

        await using var command = new SqlCommand("""
SELECT OrgUnitID,UnitType,NameTH,UnitCode
FROM dbo.TDADOrganizationUnit
WHERE CompanyID=@CompanyID AND IsActive=1 AND UnitType IN(N'DIV',N'DEP')
ORDER BY UnitType,NameTH,UnitCode,OrgUnitID;
""", connection);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        await using var reader = await command.ExecuteReaderAsync(token);
        var divisions = new List<object>();
        var departments = new List<object>();
        while (await reader.ReadAsync(token))
        {
            var item = new { id = reader.GetInt64(0), name = reader.GetString(2) };
            if (string.Equals(reader.GetString(1), "DIV", StringComparison.OrdinalIgnoreCase))
                divisions.Add(item);
            else
                departments.Add(item);
        }
        return Ok(new { divisions, departments });
    }

    [HttpGet("{employeeId:long}/history")]
    public async Task<IActionResult> History(long employeeId, CancellationToken token)
    {
        if (!TryScope(out var companyId, out var userId)) return Forbid();
        if (employeeId <= 0) return BadRequest();
        await using var connection = await Open(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(connection, User, MenuCode, "VIEW", token) ||
            !await EmployeeInScope(connection, companyId, userId, employeeId, token)) return Forbid();
        await using var command = new SqlCommand("""
SELECT A.OccurredDate, COALESCE(NULLIF(E.FullName,N''),NULLIF(U.DisplayName,N''),U.Username,N'-'), A.Reason
FROM dbo.TDTMEmployeeTimeSettingAudit A
LEFT JOIN dbo.TDADUser U ON U.CompanyID=A.CompanyID AND U.UserID=A.ActorUserID
OUTER APPLY (SELECT TOP(1) EMP.FullName FROM dbo.TDADUserEmployee UE
 JOIN dbo.TDADEmployee EMP ON EMP.EmployeeID=UE.EmployeeID AND EMP.CompanyID=UE.CompanyID
 WHERE UE.CompanyID=A.CompanyID AND UE.UserID=A.ActorUserID AND UE.IsActive=1 ORDER BY UE.EmployeeID) E
WHERE A.CompanyID=@CompanyID AND A.EmployeeID=@EmployeeID AND A.SettingTypeCode='EMPLOYEE_TIME_SETTINGS'
ORDER BY A.OccurredDate DESC,A.EmployeeTimeSettingAuditID DESC;
""", connection);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(command, "@EmployeeID", SqlDbType.BigInt, employeeId);
        await using var reader = await command.ExecuteReaderAsync(token);
        var items = new List<object>();
        while (await reader.ReadAsync(token)) items.Add(new {
            occurredAt = DateTime.SpecifyKind(reader.GetDateTime(0), DateTimeKind.Utc),
            actorName = reader.GetString(1), reason = reader.GetString(2),
        });
        return Ok(new { items });
    }

    [HttpPut("{employeeId:long}")]
    public async Task<IActionResult> Update(
        long employeeId,
        EmployeeTimeSettingsUpdateRequest request,
        CancellationToken token)
    {
        if (!TryScope(out var companyId, out var userId)) return Forbid();
        if (employeeId <= 0) return BadRequest(new { message = "รหัสพนักงานไม่ถูกต้อง" });
        var reason = Clean(request.Reason);
        var auditReason = reason ?? "ไม่ระบุเหตุผล";
        var deviceCode = Clean(request.DeviceCode);
        var cardNumber = Clean(request.CardNumber);
        if (auditReason.Length > 1000 || deviceCode?.Length > 100 || cardNumber?.Length > 100)
            return BadRequest(new { message = "ข้อมูลยาวเกินกำหนด" });
        if (request.EffectiveFrom < ThailandBusinessDate())
            return BadRequest(new { message = "วันที่เริ่มใช้ต้องไม่ย้อนหลัง" });

        await using var connection = await Open(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(
                connection, User, MenuCode, "EDIT", token))
            return Forbid();
        if (!await EmployeeInScope(connection, companyId, userId, employeeId, token))
            return Forbid();

        await using var transaction =
            (SqlTransaction)await connection.BeginTransactionAsync(
                IsolationLevel.Serializable, token);
        try
        {
            var current = await LoadCurrent(
                connection, transaction, companyId, employeeId, token);
            if (current is null) return NotFound();
            if (!Matches(request.RequirementRowVersion, current.RequirementRowVersion) ||
                !Matches(request.DeviceCodeRowVersion, current.DeviceCodeRowVersion))
            {
                await transaction.RollbackAsync(token);
                return Conflict(new { message = "ข้อมูลถูกแก้ไขโดยผู้ใช้อื่น กรุณาโหลดใหม่" });
            }

            var requirementCode = request.RequiresAttendance ? "REQUIRED" : "EXEMPT";
            var effectiveAt = request.EffectiveFrom.ToDateTime(TimeOnly.MinValue);
            await SaveRequirement(connection, transaction, companyId, employeeId,
                requirementCode, request.EffectiveFrom, reason, userId, current, token);
            if (request.RequiresAttendance)
                await EnsureDefaultPeriodAssignment(connection, transaction,
                    companyId, employeeId, request.EffectiveFrom, userId, token);
            await SaveDeviceCode(connection, transaction, companyId, employeeId,
                deviceCode, effectiveAt, userId, current, token);
            string? previousCardNumber = null;
            if (request.UpdateCard)
            {
                await using (var previousCard = new SqlCommand("""
                    SELECT CardNumber FROM dbo.TDTMEmployeeAttendanceCard WITH (UPDLOCK,HOLDLOCK)
                    WHERE CompanyID=@CompanyID AND EmployeeID=@EmployeeID
                    """, connection, transaction))
                {
                    Add(previousCard, "@CompanyID", SqlDbType.BigInt, companyId);
                    Add(previousCard, "@EmployeeID", SqlDbType.BigInt, employeeId);
                    previousCardNumber = (await previousCard.ExecuteScalarAsync(token)) as string;
                }
                await using var card = new SqlCommand("""
                    DECLARE @ExistingVersion varchar(16);
                    SELECT @ExistingVersion=CONVERT(varchar(16),RowVersion,2)
                    FROM dbo.TDTMEmployeeAttendanceCard WITH (UPDLOCK,HOLDLOCK)
                    WHERE CompanyID=@CompanyID AND EmployeeID=@EmployeeID;
                    IF ISNULL(@ExistingVersion,'')<>ISNULL(@Version,'')
                        THROW 52901,N'ข้อมูลบัตรเปลี่ยนแล้ว กรุณาโหลดข้อมูลใหม่',1;
                    IF @ExistingVersion IS NULL
                        INSERT dbo.TDTMEmployeeAttendanceCard(CompanyID,EmployeeID,CardNumber,UpdateBy)
                        VALUES(@CompanyID,@EmployeeID,@CardNumber,@UserID);
                    ELSE
                        UPDATE dbo.TDTMEmployeeAttendanceCard SET CardNumber=@CardNumber,UpdateBy=@UserID,UpdateDate=SYSDATETIME()
                        WHERE CompanyID=@CompanyID AND EmployeeID=@EmployeeID;
                    """, connection, transaction);
                Add(card, "@CompanyID", SqlDbType.BigInt, companyId);
                Add(card, "@EmployeeID", SqlDbType.BigInt, employeeId);
                Add(card, "@UserID", SqlDbType.BigInt, userId);
                Add(card, "@CardNumber", SqlDbType.NVarChar, cardNumber, 100);
                Add(card, "@Version", SqlDbType.VarChar, request.CardRowVersion, 16);
                await card.ExecuteNonQueryAsync(token);
            }

            var before = JsonSerializer.Serialize(new
            {
                requiresAttendance = current.RequirementCode != "EXEMPT",
                current.DeviceCode,
                cardNumber = previousCardNumber,
            });
            var after = JsonSerializer.Serialize(new
            {
                request.RequiresAttendance,
                deviceCode,
                cardNumber = request.UpdateCard ? cardNumber : null,
                effectiveFrom = request.EffectiveFrom,
            });
            await using var audit = new SqlCommand("""
INSERT dbo.TDTMEmployeeTimeSettingAudit
    (CompanyID,EmployeeID,SettingTypeCode,BeforeJson,AfterJson,Reason,ActorUserID,OccurredDate)
VALUES
    (@CompanyID,@EmployeeID,'EMPLOYEE_TIME_SETTINGS',@BeforeJson,@AfterJson,@Reason,@UserID,SYSUTCDATETIME());
""", connection, transaction);
            Add(audit, "@CompanyID", SqlDbType.BigInt, companyId);
            Add(audit, "@EmployeeID", SqlDbType.BigInt, employeeId);
            Add(audit, "@BeforeJson", SqlDbType.NVarChar, before, -1);
            Add(audit, "@AfterJson", SqlDbType.NVarChar, after, -1);
            Add(audit, "@Reason", SqlDbType.NVarChar, auditReason, 1000);
            Add(audit, "@UserID", SqlDbType.BigInt, userId);
            await audit.ExecuteNonQueryAsync(token);

            await transaction.CommitAsync(token);
            return NoContent();
        }
        catch (SqlException exception) when (exception.Number is 2601 or 2627 or 52405 or 52406)
        {
            await transaction.RollbackAsync(token);
            return Conflict(new
            {
                message = "รหัสที่เครื่องหรือช่วงวันที่ซ้ำกับข้อมูลที่มีอยู่",
            });
        }
        catch (SqlException exception) when (exception.Number == 52901)
        {
            await transaction.RollbackAsync(token);
            return Conflict(new { message = exception.Message });
        }
    }

    private async Task<SqlConnection> Open(CancellationToken token)
    {
        var connection = new SqlConnection(
            configuration.GetConnectionString("LaooDatabase"));
        await connection.OpenAsync(token);
        return connection;
    }

    private bool TryScope(out long companyId, out long userId)
    {
        companyId = 0;
        userId = 0;
        return string.Equals(User.FindFirstValue("user_type"), "COMPANY_USER",
                   StringComparison.OrdinalIgnoreCase) &&
               long.TryParse(User.FindFirstValue("company_id"), out companyId) &&
               long.TryParse(User.FindFirstValue("user_id"), out userId) &&
               companyId > 0 && userId > 0;
    }

    private static async Task<string> Caption(
        SqlConnection connection,
        CancellationToken token)
    {
        await using var command = new SqlCommand(
            "SELECT TOP (1) MenuName FROM dbo.TDADMainMenu WHERE MenuCode=@MenuCode",
            connection);
        Add(command, "@MenuCode", SqlDbType.Char, MenuCode, 5);
        return Convert.ToString(await command.ExecuteScalarAsync(token)) ??
               "พนักงาน–ลงเวลาทำงาน";
    }

    private static async Task<bool> EmployeeInScope(
        SqlConnection connection,
        long companyId,
        long userId,
        long employeeId,
        CancellationToken token)
    {
        await using var command = new SqlCommand("""
SELECT CASE WHEN EXISTS
(
    SELECT 1 FROM dbo.TDADEmployee E
    WHERE E.CompanyID=@CompanyID AND E.EmployeeID=@EmployeeID
      AND
      (
          EXISTS
          (
              SELECT 1 FROM dbo.TDADUser U
              WHERE U.CompanyID=@CompanyID AND U.UserID=@UserID
                AND U.IsActive=1 AND U.IsCompanyAdmin=1
          )
          OR EXISTS
          (
              SELECT 1 FROM dbo.TDTMEmployeeDataScopeGrant G
              WHERE G.CompanyID=@CompanyID AND G.IsActive=1
                AND G.EffectiveFrom<=@BusinessNow
                AND (G.EffectiveTo IS NULL OR G.EffectiveTo>@BusinessNow)
                AND
                (
                    G.UserID=@UserID
                    OR G.RoleGroupID IN
                    (
                        SELECT ERG.RoleGroupID
                        FROM dbo.TDADUserEmployee UE
                        JOIN dbo.TDADEmployeeRoleGroup ERG
                          ON ERG.EmployeeID=UE.EmployeeID AND ERG.IsActive=1
                         AND ERG.EffectiveFrom<=@BusinessDate
                         AND (ERG.EffectiveTo IS NULL OR ERG.EffectiveTo>=@BusinessDate)
                        WHERE UE.CompanyID=@CompanyID AND UE.UserID=@UserID AND UE.IsActive=1
                    )
                )
                AND
                (
                    G.ScopeTypeCode='ALL'
                    OR
                    (
                        G.ScopeTypeCode='SELF' AND EXISTS
                        (
                            SELECT 1 FROM dbo.TDADUserEmployee UE
                            WHERE UE.CompanyID=@CompanyID AND UE.UserID=@UserID
                              AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
                        )
                    )
                )
          )
      )
) THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END;
""", connection);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(command, "@UserID", SqlDbType.BigInt, userId);
        Add(command, "@EmployeeID", SqlDbType.BigInt, employeeId);
        AddBusinessTime(command);
        return Convert.ToBoolean(await command.ExecuteScalarAsync(token));
    }

    private sealed record CurrentSettings(
        long? RequirementId,
        string? RequirementCode,
        DateOnly? RequirementEffectiveFrom,
        string? RequirementRowVersion,
        long? DeviceCodeId,
        string? DeviceCode,
        DateTime? DeviceCodeEffectiveFrom,
        string? DeviceCodeRowVersion);

    private static async Task<CurrentSettings?> LoadCurrent(
        SqlConnection connection,
        SqlTransaction transaction,
        long companyId,
        long employeeId,
        CancellationToken token)
    {
        await using var command = new SqlCommand("""
SELECT E.EmployeeID,
       AR.AttendanceRequirementID,AR.RequirementCode,AR.EffectiveFrom,
       CONVERT(varchar(32),AR.RowVersion,2),
       DC.DeviceCodeAssignmentID,DC.DeviceCode,DC.EffectiveFromDateTime,
       CONVERT(varchar(32),DC.RowVersion,2)
FROM dbo.TDADEmployee E
OUTER APPLY
(
    SELECT TOP (1) R.* FROM dbo.TDTMAttendanceRequirement R WITH (UPDLOCK,HOLDLOCK)
    WHERE R.CompanyID=E.CompanyID AND R.EmployeeID=E.EmployeeID AND R.EffectiveTo IS NULL
    ORDER BY R.EffectiveFrom DESC,R.AttendanceRequirementID DESC
) AR
OUTER APPLY
(
    SELECT TOP (1) D.* FROM dbo.TDTMAttendanceDeviceCodeAssignment D WITH (UPDLOCK,HOLDLOCK)
    WHERE D.CompanyID=E.CompanyID AND D.EmployeeID=E.EmployeeID AND D.EffectiveToDateTime IS NULL
    ORDER BY D.EffectiveFromDateTime DESC,D.DeviceCodeAssignmentID DESC
) DC
WHERE E.CompanyID=@CompanyID AND E.EmployeeID=@EmployeeID;
""", connection, transaction);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(command, "@EmployeeID", SqlDbType.BigInt, employeeId);
        await using var reader = await command.ExecuteReaderAsync(token);
        if (!await reader.ReadAsync(token)) return null;
        return new CurrentSettings(
            Long(reader, 1), Text(reader, 2), Date(reader, 3), Text(reader, 4),
            Long(reader, 5), Text(reader, 6), DateTimeValue(reader, 7), Text(reader, 8));
    }

    private static async Task SaveRequirement(
        SqlConnection connection,
        SqlTransaction transaction,
        long companyId,
        long employeeId,
        string requirementCode,
        DateOnly effectiveFrom,
        string? reason,
        long userId,
        CurrentSettings current,
        CancellationToken token)
    {
        if (current.RequirementId.HasValue &&
            current.RequirementEffectiveFrom == effectiveFrom)
        {
            await using var update = new SqlCommand("""
UPDATE dbo.TDTMAttendanceRequirement
SET RequirementCode=@RequirementCode,Reason=@Reason,
    UpdateDate=SYSDATETIME(),UpdateBy=@UserID
WHERE AttendanceRequirementID=@ID AND CompanyID=@CompanyID;
""", connection, transaction);
            Add(update, "@RequirementCode", SqlDbType.VarChar, requirementCode, 20);
            Add(update, "@Reason", SqlDbType.NVarChar, reason, 500);
            Add(update, "@UserID", SqlDbType.BigInt, userId);
            Add(update, "@ID", SqlDbType.BigInt, current.RequirementId.Value);
            Add(update, "@CompanyID", SqlDbType.BigInt, companyId);
            await update.ExecuteNonQueryAsync(token);
            return;
        }

        if (current.RequirementId.HasValue)
        {
            if (current.RequirementEffectiveFrom > effectiveFrom)
                throw new InvalidOperationException("Effective date precedes the current version.");
            await using var close = new SqlCommand("""
UPDATE dbo.TDTMAttendanceRequirement
SET EffectiveTo=DATEADD(day,-1,@EffectiveFrom),UpdateDate=SYSDATETIME(),UpdateBy=@UserID
WHERE AttendanceRequirementID=@ID AND CompanyID=@CompanyID;
""", connection, transaction);
            Add(close, "@EffectiveFrom", SqlDbType.Date, effectiveFrom.ToDateTime(TimeOnly.MinValue));
            Add(close, "@UserID", SqlDbType.BigInt, userId);
            Add(close, "@ID", SqlDbType.BigInt, current.RequirementId.Value);
            Add(close, "@CompanyID", SqlDbType.BigInt, companyId);
            await close.ExecuteNonQueryAsync(token);
        }

        await using var insert = new SqlCommand("""
INSERT dbo.TDTMAttendanceRequirement
    (CompanyID,EmployeeID,RequirementCode,EffectiveFrom,Reason,CreateBy)
VALUES
    (@CompanyID,@EmployeeID,@RequirementCode,@EffectiveFrom,@Reason,@UserID);
""", connection, transaction);
        Add(insert, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(insert, "@EmployeeID", SqlDbType.BigInt, employeeId);
        Add(insert, "@RequirementCode", SqlDbType.VarChar, requirementCode, 20);
        Add(insert, "@EffectiveFrom", SqlDbType.Date, effectiveFrom.ToDateTime(TimeOnly.MinValue));
        Add(insert, "@Reason", SqlDbType.NVarChar, reason, 500);
        Add(insert, "@UserID", SqlDbType.BigInt, userId);
        await insert.ExecuteNonQueryAsync(token);
    }

    private static async Task SaveDeviceCode(
        SqlConnection connection,
        SqlTransaction transaction,
        long companyId,
        long employeeId,
        string? deviceCode,
        DateTime effectiveAt,
        long userId,
        CurrentSettings current,
        CancellationToken token)
    {
        if (string.Equals(deviceCode, current.DeviceCode, StringComparison.OrdinalIgnoreCase))
            return;

        if (current.DeviceCodeId.HasValue)
        {
            if (current.DeviceCodeEffectiveFrom >= effectiveAt)
                throw new InvalidOperationException("Effective date precedes the current device-code version.");
            await using var close = new SqlCommand("""
UPDATE dbo.TDTMAttendanceDeviceCodeAssignment
SET EffectiveToDateTime=@EffectiveAt,UpdateDate=SYSDATETIME(),UpdateBy=@UserID
WHERE DeviceCodeAssignmentID=@ID AND CompanyID=@CompanyID;
""", connection, transaction);
            Add(close, "@EffectiveAt", SqlDbType.DateTime2, effectiveAt);
            Add(close, "@UserID", SqlDbType.BigInt, userId);
            Add(close, "@ID", SqlDbType.BigInt, current.DeviceCodeId.Value);
            Add(close, "@CompanyID", SqlDbType.BigInt, companyId);
            await close.ExecuteNonQueryAsync(token);
        }

        if (deviceCode is null) return;
        await using var insert = new SqlCommand("""
INSERT dbo.TDTMAttendanceDeviceCodeAssignment
    (CompanyID,EmployeeID,DeviceCode,EffectiveFromDateTime,CreateBy)
VALUES
    (@CompanyID,@EmployeeID,@DeviceCode,@EffectiveAt,@UserID);
""", connection, transaction);
        Add(insert, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(insert, "@EmployeeID", SqlDbType.BigInt, employeeId);
        Add(insert, "@DeviceCode", SqlDbType.NVarChar, deviceCode, 100);
        Add(insert, "@EffectiveAt", SqlDbType.DateTime2, effectiveAt);
        Add(insert, "@UserID", SqlDbType.BigInt, userId);
        await insert.ExecuteNonQueryAsync(token);
    }

    /// The default is deliberately materialized as an assignment.  Changing the
    /// company default later therefore never moves an existing employee.
    private static async Task EnsureDefaultPeriodAssignment(
        SqlConnection connection,
        SqlTransaction transaction,
        long companyId,
        long employeeId,
        DateOnly effectiveFrom,
        long userId,
        CancellationToken token)
    {
        await using var defaultCommand = new SqlCommand("""
SELECT TOP (1) AttendancePeriodSchemeID
FROM dbo.TDTMDefaultAttendancePeriodSchemeVersion WITH (UPDLOCK,HOLDLOCK)
WHERE CompanyID=@CompanyID AND IsActive=1 AND EffectiveFrom<=@EffectiveFrom
  AND (EffectiveTo IS NULL OR EffectiveTo>=@EffectiveFrom)
ORDER BY EffectiveFrom DESC,DefaultAttendancePeriodSchemeVersionID DESC;
""", connection, transaction);
        Add(defaultCommand, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(defaultCommand, "@EffectiveFrom", SqlDbType.Date,
            effectiveFrom.ToDateTime(TimeOnly.MinValue));
        var selected = await defaultCommand.ExecuteScalarAsync(token);
        if (selected is null || selected is DBNull) return;
        var schemeId = Convert.ToInt64(selected);

        await using var assigned = new SqlCommand("""
SELECT COUNT_BIG(1)
FROM dbo.TDTMEmployeeAttendancePeriodAssignment WITH (UPDLOCK,HOLDLOCK)
WHERE CompanyID=@CompanyID AND EmployeeID=@EmployeeID
  AND EffectiveFrom<=@EffectiveFrom
  AND (EffectiveTo IS NULL OR EffectiveTo>=@EffectiveFrom);
""", connection, transaction);
        Add(assigned, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(assigned, "@EmployeeID", SqlDbType.BigInt, employeeId);
        Add(assigned, "@EffectiveFrom", SqlDbType.Date,
            effectiveFrom.ToDateTime(TimeOnly.MinValue));
        if (Convert.ToInt64(await assigned.ExecuteScalarAsync(token)) > 0) return;

        await using var insert = new SqlCommand("""
INSERT dbo.TDTMEmployeeAttendancePeriodAssignment
    (CompanyID,EmployeeID,AttendancePeriodSchemeID,EffectiveFrom,
     AssignmentSourceCode,Reason,CreateBy)
VALUES
    (@CompanyID,@EmployeeID,@SchemeID,@EffectiveFrom,'DEFAULT',
     N'สร้างจากงวดลงเวลาเริ่มต้นของบริษัท',@UserID);
""", connection, transaction);
        Add(insert, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(insert, "@EmployeeID", SqlDbType.BigInt, employeeId);
        Add(insert, "@SchemeID", SqlDbType.BigInt, schemeId);
        Add(insert, "@EffectiveFrom", SqlDbType.Date,
            effectiveFrom.ToDateTime(TimeOnly.MinValue));
        Add(insert, "@UserID", SqlDbType.BigInt, userId);
        await insert.ExecuteNonQueryAsync(token);
    }

    private static bool Matches(string? supplied, string? current) =>
        supplied is null || string.Equals(supplied, current, StringComparison.OrdinalIgnoreCase);

    private static void BindMultipleFilters(SqlCommand command, string? active, string? requirement, string? division, string? department)
    {
        Add(command, "@ActiveValues", SqlDbType.VarChar, Clean(active), -1);
        Add(command, "@RequirementValues", SqlDbType.VarChar, Clean(requirement), -1);
        Add(command, "@DivisionValues", SqlDbType.VarChar, Clean(division), -1);
        Add(command, "@DepartmentValues", SqlDbType.VarChar, Clean(department), -1);
    }

    private static void BindFilters(
        SqlCommand command,
        long companyId,
        long userId,
        string? search,
        bool? isActive,
        string? requirementCode,
        long? divisionOrgUnitId,
        long? departmentOrgUnitId)
    {
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(command, "@UserID", SqlDbType.BigInt, userId);
        Add(command, "@Search", SqlDbType.NVarChar, search, 200);
        Add(command, "@IsActive", SqlDbType.Bit, isActive);
        Add(command, "@RequirementCode", SqlDbType.VarChar, requirementCode, 20);
        Add(command, "@DivisionOrgUnitID", SqlDbType.BigInt, divisionOrgUnitId);
        Add(command, "@DepartmentOrgUnitID", SqlDbType.BigInt, departmentOrgUnitId);
        AddBusinessTime(command);
    }

    private static readonly TimeSpan ThailandOffset = TimeSpan.FromHours(7);

    private static DateTime ThailandBusinessNow() =>
        DateTime.SpecifyKind(DateTime.UtcNow.Add(ThailandOffset), DateTimeKind.Unspecified);

    private static DateOnly ThailandBusinessDate() =>
        DateOnly.FromDateTime(ThailandBusinessNow());

    private static void AddBusinessTime(SqlCommand command)
    {
        var now = ThailandBusinessNow();
        Add(command, "@BusinessNow", SqlDbType.DateTime2, now);
        Add(command, "@BusinessDate", SqlDbType.Date,
            DateOnly.FromDateTime(now).ToDateTime(TimeOnly.MinValue));
    }

    private static string? Clean(string? value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();

    private static string? Text(SqlDataReader reader, int ordinal) =>
        reader.IsDBNull(ordinal) ? null : reader.GetString(ordinal);

    private static long? Long(SqlDataReader reader, int ordinal) =>
        reader.IsDBNull(ordinal) ? null : reader.GetInt64(ordinal);

    private static DateOnly? Date(SqlDataReader reader, int ordinal) =>
        reader.IsDBNull(ordinal) ? null : DateOnly.FromDateTime(reader.GetDateTime(ordinal));

    private static DateTime? DateTimeValue(SqlDataReader reader, int ordinal) =>
        reader.IsDBNull(ordinal) ? null : reader.GetDateTime(ordinal);

    private static void Add(
        SqlCommand command,
        string name,
        SqlDbType type,
        object? value,
        int size = 0)
    {
        var parameter = size != 0
            ? command.Parameters.Add(name, type, size)
            : command.Parameters.Add(name, type);
        parameter.Value = value ?? DBNull.Value;
    }
}
