using System.Data;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooTimeModule.Controllers;

[ApiController]
[Authorize]
[Route("api/time/system-settings")]
public sealed partial class TimeSystemSettingsController(IConfiguration configuration)
    : ControllerBase
{
    private const string MenuCode = "28002";
    private static readonly TimeSpan ThailandOffset = TimeSpan.FromHours(7);
    private static readonly string[] ApprovalProcesses =
        ["LEAVE", "TIME", "OT", "ENTITLEMENT", "PERIOD"];
    private static readonly string[] RequestProcesses =
        ["LEAVE_REQUEST", "LEAVE_CANCELLATION", "TIME_CORRECTION", "RECONFIRMATION"];

    public sealed record TimeSystemSettingsUpdateRequest(
        DateOnly EffectiveFrom,
        string DefaultProfileCode,
        Dictionary<string, string> ProcessProfiles,
        Dictionary<string, string> RequestPolicies,
        long? DefaultAttendancePeriodSchemeId,
        long? DefaultHolidayCalendarId,
        string Reason,
        string StateToken, Dictionary<string, int>? ProxyRules = null);

    private sealed record State(
        string DefaultProfileCode,
        Dictionary<string, string> ProcessProfiles,
        Dictionary<string, string> RequestPolicies,
        long? DefaultAttendancePeriodSchemeId,
        string? DefaultAttendancePeriodSchemeCode,
        string? DefaultAttendancePeriodSchemeName,
        long? DefaultHolidayCalendarId,
        string? DefaultHolidayCalendarCode,
        string? DefaultHolidayCalendarName,
        int ActiveEmployeeCount,
        int EmployeeWithoutLoginCount, Dictionary<string,int> ProxyRules);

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
            view = await Can(connection, "VIEW", token),
            edit = await Can(connection, "EDIT", token),
            manageApprovalProfile = await Can(
                connection, "MANAGE_APPROVAL_PROFILE", token),
            create = false,
            delete = false,
        });
    }

    [HttpGet]
    public async Task<IActionResult> Get(
        [FromQuery] DateOnly? effectiveDate,
        CancellationToken token)
    {
        if (!TryScope(out var companyId, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, "VIEW", token)) return Forbid();
        var date = effectiveDate ?? ThailandBusinessDate();
        var state = await LoadState(connection, null, companyId, date, token);
        return Ok(new
        {
            effectiveDate = date,
            state.DefaultProfileCode,
            state.ProcessProfiles,
            state.ProxyRules,
            state.RequestPolicies,
            state.DefaultAttendancePeriodSchemeId,
            state.DefaultAttendancePeriodSchemeCode,
            state.DefaultAttendancePeriodSchemeName,
            state.DefaultHolidayCalendarId,
            state.DefaultHolidayCalendarCode,
            state.DefaultHolidayCalendarName,
            state.ActiveEmployeeCount,
            state.EmployeeWithoutLoginCount,
            selfServiceReady = state.EmployeeWithoutLoginCount == 0,
            stateToken = Token(state),
        });
    }

    [HttpGet("holiday-calendars")]
    public async Task<IActionResult> HolidayCalendars(CancellationToken token)
    {
        if (!TryScope(out var companyId, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, "VIEW", token)) return Forbid();
        await using var command = new SqlCommand("""
SELECT HolidayCalendarID,CalendarCode,CalendarName
FROM dbo.TDTMHolidayCalendar
WHERE CompanyID=@CompanyID AND IsActive=1
ORDER BY CalendarCode,HolidayCalendarID;
""", connection);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        await using var reader = await command.ExecuteReaderAsync(token);
        var items = new List<object>();
        while (await reader.ReadAsync(token)) items.Add(new
        {
            holidayCalendarId = reader.GetInt64(0),
            calendarCode = reader.GetString(1),
            calendarName = reader.GetString(2),
        });
        return Ok(new { items });
    }

    [HttpGet("history")]
    public async Task<IActionResult> History(CancellationToken token)
    {
        if (!TryScope(out var companyId, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, "VIEW", token)) return Forbid();
        await using var command = new SqlCommand("""
SELECT A.OccurredDate, COALESCE(NULLIF(E.FullName,N''),NULLIF(U.DisplayName,N''),U.Username,N'-'), A.Reason
FROM dbo.TDTMAdministrativeOverride A
LEFT JOIN dbo.TDADUser U ON U.UserID=A.ActorUserID AND U.CompanyID=A.CompanyID
OUTER APPLY (SELECT TOP(1) EMP.FullName FROM dbo.TDADUserEmployee UE
    JOIN dbo.TDADEmployee EMP ON EMP.EmployeeID=UE.EmployeeID AND EMP.CompanyID=UE.CompanyID
    WHERE UE.CompanyID=A.CompanyID AND UE.UserID=A.ActorUserID AND UE.IsActive=1
    ORDER BY UE.EmployeeID) E
WHERE A.CompanyID=@CompanyID AND A.TargetTypeCode='TIME_SYSTEM_SETTINGS'
  AND A.OverrideTypeCode='APPROVAL_PROFILE_CHANGE'
ORDER BY A.OccurredDate DESC, A.AdministrativeOverrideID DESC;
""", connection);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        await using var reader = await command.ExecuteReaderAsync(token);
        var items = new List<object>();
        while (await reader.ReadAsync(token)) items.Add(new
        {
            occurredAt = DateTime.SpecifyKind(reader.GetDateTime(0), DateTimeKind.Utc),
            actorName = reader.GetString(1),
            reason = reader.GetString(2),
        });
        return Ok(new { items });
    }

    [HttpPut]
    public async Task<IActionResult> Update(
        TimeSystemSettingsUpdateRequest request,
        CancellationToken token)
    {
        if (!TryScope(out var companyId, out var userId)) return Forbid();
        var reason = Clean(request.Reason);
        var defaultProfile = Normalize(request.DefaultProfileCode);
        if (request.EffectiveFrom < ThailandBusinessDate())
            return BadRequest(new { message = "วันที่เริ่มใช้ต้องไม่ย้อนหลัง" });
        if (reason is null || reason.Length > 1000)
            return BadRequest(new { message = "กรุณาระบุเหตุผลไม่เกิน 1,000 ตัวอักษร" });
        if (request.ProxyRules is not null && !ProxyRuleStore.Valid(request.ProxyRules)) return BadRequest();
        if (!IsBaseProfile(defaultProfile) ||
            !ValidMap(request.ProcessProfiles, ApprovalProcesses, IsProfile) ||
            !ValidMap(request.RequestPolicies, RequestProcesses, IsRequestPolicy))
            return BadRequest(new { message = "ค่ารูปแบบอนุมัติหรือนโยบายคำขอไม่ถูกต้อง" });

        await using var connection = await Open(token);
        if (!await Can(connection, "EDIT", token)) return Forbid();

        await using var transaction =
            (SqlTransaction)await connection.BeginTransactionAsync(
                IsolationLevel.Serializable, token);
        try
        {
            var before = await LoadState(
                connection, transaction, companyId, request.EffectiveFrom, token);
            if (!string.Equals(request.StateToken, Token(before),
                    StringComparison.Ordinal))
            {
                await transaction.RollbackAsync(token);
                return Conflict(new { message = "การตั้งค่าถูกแก้ไขแล้ว กรุณาโหลดข้อมูลใหม่" });
            }
            if (request.RequestPolicies.Values.Any(
                    value => Normalize(value) == "SELF_SERVICE_ONLY") &&
                before.EmployeeWithoutLoginCount > 0)
            {
                await transaction.RollbackAsync(token);
                return Conflict(new
                {
                    message = "ยังเปิด SELF_SERVICE_ONLY ไม่ได้",
                    employeeWithoutLoginCount = before.EmployeeWithoutLoginCount,
                });
            }

            if (request.ProxyRules is { } rules && !rules.OrderBy(x=>x.Key).SequenceEqual(before.ProxyRules.OrderBy(x=>x.Key)))
            {
                await ProxyRuleStore.Save(connection, transaction, companyId, request.EffectiveFrom, rules, token);
            }
            await SaveDefaultProfile(connection, transaction, companyId,
                request.EffectiveFrom, defaultProfile, userId, token);
            foreach (var process in ApprovalProcesses)
            {
                await SaveProcessProfile(connection, transaction, companyId,
                    process, request.EffectiveFrom,
                    Normalize(request.ProcessProfiles[process]), userId, token);
            }
            foreach (var process in RequestProcesses)
            {
                await SaveRequestPolicy(connection, transaction, companyId,
                    process, request.EffectiveFrom,
                    Normalize(request.RequestPolicies[process]), userId, token);
            }
            if (request.DefaultAttendancePeriodSchemeId !=
                before.DefaultAttendancePeriodSchemeId)
            {
                await SaveDefaultAttendancePeriodScheme(connection, transaction,
                    companyId, request.DefaultAttendancePeriodSchemeId,
                    request.EffectiveFrom, userId, token);
            }
            if (request.DefaultHolidayCalendarId != before.DefaultHolidayCalendarId)
            {
                await using var cutover = new SqlCommand("SELECT CASE WHEN OBJECT_ID(N'dbo.TDTMBranchHoliday',N'U') IS NULL THEN 0 ELSE 1 END", connection, transaction);
                if (Convert.ToInt32(await cutover.ExecuteScalarAsync(token)) == 1)
                {
                    await transaction.RollbackAsync(token);
                    return Conflict(new { message = "โปรดจัดการวันหยุดที่เมนูปฏิทินวันหยุดสาขา" });
                }
                await SaveDefaultHolidayCalendar(connection, transaction, companyId,
                    request.DefaultHolidayCalendarId, request.EffectiveFrom,
                    userId, token);
            }

            var after = new
            {
                defaultProfileCode = defaultProfile,
                proxyRules = request.ProxyRules ?? before.ProxyRules,
                processProfiles = NormalizeMap(request.ProcessProfiles),
                requestPolicies = NormalizeMap(request.RequestPolicies),
                request.DefaultAttendancePeriodSchemeId,
                request.DefaultHolidayCalendarId,
                effectiveFrom = request.EffectiveFrom,
            };
            await using var audit = new SqlCommand("""
INSERT dbo.TDTMAdministrativeOverride
    (CompanyID,OverrideTypeCode,TargetTypeCode,BeforeJson,AfterJson,Reason,
     ActorUserID,CorrelationID,OccurredDate)
VALUES
    (@CompanyID,'APPROVAL_PROFILE_CHANGE','TIME_SYSTEM_SETTINGS',
     @BeforeJson,@AfterJson,@Reason,@UserID,NEWID(),SYSUTCDATETIME());
""", connection, transaction);
            Add(audit, "@CompanyID", SqlDbType.BigInt, companyId);
            Add(audit, "@BeforeJson", SqlDbType.NVarChar,
                JsonSerializer.Serialize(before), -1);
            Add(audit, "@AfterJson", SqlDbType.NVarChar,
                JsonSerializer.Serialize(after), -1);
            Add(audit, "@Reason", SqlDbType.NVarChar, reason, 1000);
            Add(audit, "@UserID", SqlDbType.BigInt, userId);
            await audit.ExecuteNonQueryAsync(token);

            await transaction.CommitAsync(token);
            return NoContent();
        }
        catch (InvalidOperationException exception)
        {
            await transaction.RollbackAsync(token);
            return Conflict(new { message = exception.Message });
        }
        catch (SqlException exception) when (exception.Number is 2601 or 2627 or 52401 or 52402 or 52403)
        {
            await transaction.RollbackAsync(token);
            return Conflict(new { message = "ช่วงวันที่ตั้งค่าซ้ำกับ Version ที่มีอยู่" });
        }
    }

    private async Task<bool> Can(
        SqlConnection connection,
        string action,
        CancellationToken token) =>
        await CompanyMenuAccess.IsAllowedAsync(
            connection, User, MenuCode, action, token);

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

    private static async Task<State> LoadState(
        SqlConnection connection,
        SqlTransaction? transaction,
        long companyId,
        DateOnly date,
        CancellationToken token)
    {
        var defaultProfile = "OWNER_OPERATED";
        var processProfiles = ApprovalProcesses.ToDictionary(
            key => key, _ => "DEFAULT", StringComparer.OrdinalIgnoreCase);
        var requestPolicies = RequestProcesses.ToDictionary(
            key => key, _ => "SELF_SERVICE_AND_PROXY", StringComparer.OrdinalIgnoreCase);

        await using (var command = new SqlCommand("""
SELECT TOP (1) ProfileCode
FROM dbo.TDTMApprovalProfileVersion
WHERE CompanyID=@CompanyID AND IsActive=1 AND EffectiveFrom<=@Date
  AND (EffectiveTo IS NULL OR EffectiveTo>=@Date)
ORDER BY EffectiveFrom DESC,ApprovalProfileVersionID DESC;
""", connection, transaction))
        {
            Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
            Add(command, "@Date", SqlDbType.Date, date.ToDateTime(TimeOnly.MinValue));
            defaultProfile = Convert.ToString(await command.ExecuteScalarAsync(token)) ??
                             defaultProfile;
        }

        await using (var command = new SqlCommand("""
SELECT ProcessCode,ProfileCode
FROM dbo.TDTMProcessApprovalPolicyVersion
WHERE CompanyID=@CompanyID AND IsActive=1 AND EffectiveFrom<=@Date
  AND (EffectiveTo IS NULL OR EffectiveTo>=@Date);
""", connection, transaction))
        {
            Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
            Add(command, "@Date", SqlDbType.Date, date.ToDateTime(TimeOnly.MinValue));
            await using var reader = await command.ExecuteReaderAsync(token);
            while (await reader.ReadAsync(token))
                processProfiles[reader.GetString(0)] = reader.GetString(1);
        }

        await using (var command = new SqlCommand("""
SELECT ProcessCode,PolicyCode
FROM dbo.TDTMEmployeeRequestPolicyVersion
WHERE CompanyID=@CompanyID AND IsActive=1 AND EffectiveFrom<=@Date
  AND (EffectiveTo IS NULL OR EffectiveTo>=@Date);
""", connection, transaction))
        {
            Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
            Add(command, "@Date", SqlDbType.Date, date.ToDateTime(TimeOnly.MinValue));
            await using var reader = await command.ExecuteReaderAsync(token);
            while (await reader.ReadAsync(token))
                requestPolicies[reader.GetString(0)] = reader.GetString(1);
        }

        var activeEmployees = 0;
        var withoutLogin = 0;
        await using (var command = new SqlCommand("""
SELECT COUNT_BIG(1),COALESCE(SUM(CASE WHEN LoginUser.EmployeeID IS NULL THEN 1 ELSE 0 END),0)
FROM dbo.TDADEmployee E
OUTER APPLY
(
    SELECT TOP (1) UE.EmployeeID
    FROM dbo.TDADUserEmployee UE
    JOIN dbo.TDADUser U ON U.UserID=UE.UserID AND U.CompanyID=UE.CompanyID AND U.IsActive=1
    WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
) LoginUser
WHERE E.CompanyID=@CompanyID AND E.IsActive=1;
""", connection, transaction))
        {
            Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
            await using var reader = await command.ExecuteReaderAsync(token);
            if (await reader.ReadAsync(token))
            {
                activeEmployees = Convert.ToInt32(reader.GetInt64(0));
                withoutLogin = reader.IsDBNull(1) ? 0 : reader.GetInt32(1);
            }
        }
        long? defaultSchemeId = null;
        string? defaultSchemeCode = null;
        string? defaultSchemeName = null;
        await using (var command = new SqlCommand("""
SELECT TOP (1) D.AttendancePeriodSchemeID,S.SchemeCode,S.SchemeName
FROM dbo.TDTMDefaultAttendancePeriodSchemeVersion D
JOIN dbo.TDTMAttendancePeriodScheme S
  ON S.AttendancePeriodSchemeID=D.AttendancePeriodSchemeID AND S.CompanyID=D.CompanyID
WHERE D.CompanyID=@CompanyID AND D.IsActive=1 AND D.EffectiveFrom<=@Date
  AND (D.EffectiveTo IS NULL OR D.EffectiveTo>=@Date)
ORDER BY D.EffectiveFrom DESC,D.DefaultAttendancePeriodSchemeVersionID DESC;
""", connection, transaction))
        {
            Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
            Add(command, "@Date", SqlDbType.Date, date.ToDateTime(TimeOnly.MinValue));
            await using var reader = await command.ExecuteReaderAsync(token);
            if (await reader.ReadAsync(token))
            {
                defaultSchemeId = reader.GetInt64(0);
                defaultSchemeCode = reader.GetString(1);
                defaultSchemeName = reader.GetString(2);
            }
        }
        long? defaultHolidayCalendarId = null;
        string? defaultHolidayCalendarCode = null;
        string? defaultHolidayCalendarName = null;
        await using (var command = new SqlCommand("""
SELECT TOP (1) D.HolidayCalendarID,C.CalendarCode,C.CalendarName
FROM dbo.TDTMDefaultHolidayCalendarVersion D
JOIN dbo.TDTMHolidayCalendar C
  ON C.HolidayCalendarID=D.HolidayCalendarID AND C.CompanyID=D.CompanyID
WHERE D.CompanyID=@CompanyID AND D.IsActive=1 AND D.EffectiveFrom<=@Date
  AND (D.EffectiveTo IS NULL OR D.EffectiveTo>=@Date)
ORDER BY D.EffectiveFrom DESC,D.DefaultHolidayCalendarVersionID DESC;
""", connection, transaction))
        {
            Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
            Add(command, "@Date", SqlDbType.Date, date.ToDateTime(TimeOnly.MinValue));
            await using var reader = await command.ExecuteReaderAsync(token);
            if (await reader.ReadAsync(token))
            {
                defaultHolidayCalendarId = reader.GetInt64(0);
                defaultHolidayCalendarCode = reader.GetString(1);
                defaultHolidayCalendarName = reader.GetString(2);
            }
        }
        return new State(defaultProfile, processProfiles, requestPolicies,
            defaultSchemeId, defaultSchemeCode, defaultSchemeName,
            defaultHolidayCalendarId, defaultHolidayCalendarCode,
            defaultHolidayCalendarName,
            activeEmployees, withoutLogin, await ProxyRuleStore.Load(connection, transaction, companyId, date, token));
    }

    private static async Task SaveDefaultHolidayCalendar(
        SqlConnection connection, SqlTransaction transaction, long companyId,
        long? calendarId, DateOnly effectiveFrom, long userId,
        CancellationToken token)
    {
        if (calendarId.HasValue)
        {
            await using var exists = new SqlCommand("""
SELECT COUNT_BIG(1) FROM dbo.TDTMHolidayCalendar WITH (UPDLOCK,HOLDLOCK)
WHERE CompanyID=@CompanyID AND HolidayCalendarID=@CalendarID AND IsActive=1;
""", connection, transaction);
            Add(exists, "@CompanyID", SqlDbType.BigInt, companyId);
            Add(exists, "@CalendarID", SqlDbType.BigInt, calendarId);
            if (Convert.ToInt64(await exists.ExecuteScalarAsync(token)) == 0)
                throw new InvalidOperationException("ไม่พบปฏิทินวันหยุดที่เลือก");
        }
        await using var current = new SqlCommand("""
SELECT TOP (1) DefaultHolidayCalendarVersionID,EffectiveFrom
FROM dbo.TDTMDefaultHolidayCalendarVersion WITH (UPDLOCK,HOLDLOCK)
WHERE CompanyID=@CompanyID AND IsActive=1 AND EffectiveTo IS NULL
ORDER BY EffectiveFrom DESC,DefaultHolidayCalendarVersionID DESC;
""", connection, transaction);
        Add(current, "@CompanyID", SqlDbType.BigInt, companyId);
        await using var reader = await current.ExecuteReaderAsync(token);
        long? currentId = null; DateOnly? currentStart = null;
        if (await reader.ReadAsync(token))
        {
            currentId = reader.GetInt64(0);
            currentStart = DateOnly.FromDateTime(reader.GetDateTime(1));
        }
        await reader.CloseAsync();
        if (currentId.HasValue)
        {
            if (currentStart > effectiveFrom)
                throw new InvalidOperationException("วันที่เริ่มใช้ต้องไม่ก่อนค่าตั้งต้นเดิม");
            await using var close = new SqlCommand("UPDATE dbo.TDTMDefaultHolidayCalendarVersion SET EffectiveTo=DATEADD(day,-1,@EffectiveFrom),UpdateDate=SYSUTCDATETIME(),UpdateBy=@UserID WHERE DefaultHolidayCalendarVersionID=@ID;", connection, transaction);
            Add(close, "@EffectiveFrom", SqlDbType.Date, effectiveFrom.ToDateTime(TimeOnly.MinValue));
            Add(close, "@UserID", SqlDbType.BigInt, userId);
            Add(close, "@ID", SqlDbType.BigInt, currentId);
            await close.ExecuteNonQueryAsync(token);
        }
        if (!calendarId.HasValue) return;
        await using var insert = new SqlCommand("INSERT dbo.TDTMDefaultHolidayCalendarVersion(CompanyID,HolidayCalendarID,EffectiveFrom,CreateBy) VALUES(@CompanyID,@CalendarID,@EffectiveFrom,@UserID);", connection, transaction);
        Add(insert, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(insert, "@CalendarID", SqlDbType.BigInt, calendarId);
        Add(insert, "@EffectiveFrom", SqlDbType.Date, effectiveFrom.ToDateTime(TimeOnly.MinValue));
        Add(insert, "@UserID", SqlDbType.BigInt, userId);
        await insert.ExecuteNonQueryAsync(token);
    }

    private static async Task SaveDefaultAttendancePeriodScheme(
        SqlConnection connection, SqlTransaction transaction, long companyId,
        long? schemeId, DateOnly effectiveFrom, long userId,
        CancellationToken token)
    {
        if (schemeId.HasValue)
        {
            await using var exists = new SqlCommand("""
SELECT COUNT_BIG(1) FROM dbo.TDTMAttendancePeriodScheme WITH (UPDLOCK,HOLDLOCK)
WHERE CompanyID=@CompanyID AND AttendancePeriodSchemeID=@SchemeID AND IsActive=1;
""", connection, transaction);
            Add(exists, "@CompanyID", SqlDbType.BigInt, companyId);
            Add(exists, "@SchemeID", SqlDbType.BigInt, schemeId);
            if (Convert.ToInt64(await exists.ExecuteScalarAsync(token)) == 0)
                throw new InvalidOperationException("ไม่พบรูปแบบงวดลงเวลาที่เลือก");
        }
        await using var current = new SqlCommand("""
SELECT TOP (1) DefaultAttendancePeriodSchemeVersionID,EffectiveFrom
FROM dbo.TDTMDefaultAttendancePeriodSchemeVersion WITH (UPDLOCK,HOLDLOCK)
WHERE CompanyID=@CompanyID AND IsActive=1 AND EffectiveTo IS NULL
ORDER BY EffectiveFrom DESC,DefaultAttendancePeriodSchemeVersionID DESC;
""", connection, transaction);
        Add(current, "@CompanyID", SqlDbType.BigInt, companyId);
        await using var reader = await current.ExecuteReaderAsync(token);
        long? currentId = null; DateOnly? currentStart = null;
        if (await reader.ReadAsync(token)) { currentId = reader.GetInt64(0); currentStart = DateOnly.FromDateTime(reader.GetDateTime(1)); }
        await reader.CloseAsync();
        if (currentId.HasValue)
        {
            if (currentStart > effectiveFrom) throw new InvalidOperationException("วันที่เริ่มใช้ต้องไม่ก่อนค่าตั้งต้นเดิม");
            await using var close = new SqlCommand("UPDATE dbo.TDTMDefaultAttendancePeriodSchemeVersion SET EffectiveTo=DATEADD(day,-1,@EffectiveFrom),UpdateDate=SYSUTCDATETIME(),UpdateBy=@UserID WHERE DefaultAttendancePeriodSchemeVersionID=@ID;", connection, transaction);
            Add(close, "@EffectiveFrom", SqlDbType.Date, effectiveFrom.ToDateTime(TimeOnly.MinValue)); Add(close, "@UserID", SqlDbType.BigInt, userId); Add(close, "@ID", SqlDbType.BigInt, currentId); await close.ExecuteNonQueryAsync(token);
        }
        if (!schemeId.HasValue) return;
        await using var insert = new SqlCommand("INSERT dbo.TDTMDefaultAttendancePeriodSchemeVersion(CompanyID,AttendancePeriodSchemeID,EffectiveFrom,CreateBy) VALUES(@CompanyID,@SchemeID,@EffectiveFrom,@UserID);", connection, transaction);
        Add(insert, "@CompanyID", SqlDbType.BigInt, companyId); Add(insert, "@SchemeID", SqlDbType.BigInt, schemeId); Add(insert, "@EffectiveFrom", SqlDbType.Date, effectiveFrom.ToDateTime(TimeOnly.MinValue)); Add(insert, "@UserID", SqlDbType.BigInt, userId); await insert.ExecuteNonQueryAsync(token);
    }

    private static async Task SaveDefaultProfile(
        SqlConnection connection, SqlTransaction transaction,
        long companyId, DateOnly effectiveFrom, string value,
        long userId, CancellationToken token) =>
        await SaveVersion(connection, transaction,
            "TDTMApprovalProfileVersion", "ApprovalProfileVersionID",
            companyId, null, "ProfileCode", value, effectiveFrom, userId, token);

    private static async Task SaveProcessProfile(
        SqlConnection connection, SqlTransaction transaction,
        long companyId, string process, DateOnly effectiveFrom, string value,
        long userId, CancellationToken token)
    {
        if (value == "DEFAULT")
        {
            await CloseVersion(connection, transaction,
                "TDTMProcessApprovalPolicyVersion", "ProcessApprovalPolicyVersionID",
                companyId, process, effectiveFrom, userId, token);
            return;
        }
        await SaveVersion(connection, transaction,
            "TDTMProcessApprovalPolicyVersion", "ProcessApprovalPolicyVersionID",
            companyId, process, "ProfileCode", value, effectiveFrom, userId, token);
    }

    private static async Task SaveRequestPolicy(
        SqlConnection connection, SqlTransaction transaction,
        long companyId, string process, DateOnly effectiveFrom, string value,
        long userId, CancellationToken token) =>
        await SaveVersion(connection, transaction,
            "TDTMEmployeeRequestPolicyVersion", "RequestPolicyVersionID",
            companyId, process, "PolicyCode", value, effectiveFrom, userId, token);

    private static async Task SaveVersion(
        SqlConnection connection, SqlTransaction transaction,
        string table, string idColumn, long companyId, string? process,
        string valueColumn, string value, DateOnly effectiveFrom,
        long userId, CancellationToken token)
    {
        var current = await CurrentVersion(connection, transaction,
            table, idColumn, companyId, process, effectiveFrom, token);
        if (current is { } row && row.Start == effectiveFrom)
        {
            await using var update = new SqlCommand($"""
UPDATE dbo.{table}
SET {valueColumn}=@Value,UpdateDate=SYSUTCDATETIME(),UpdateBy=@UserID
WHERE {idColumn}=@ID AND CompanyID=@CompanyID;
""", connection, transaction);
            BindVersion(update, companyId, process, effectiveFrom, userId);
            Add(update, "@Value", SqlDbType.VarChar, value, 30);
            Add(update, "@ID", SqlDbType.BigInt, row.Id);
            await update.ExecuteNonQueryAsync(token);
            return;
        }
        if (current is { } existing)
        {
            if (existing.Start > effectiveFrom)
                throw new InvalidOperationException(
                    "วันที่เริ่มใช้ต้องไม่ก่อน Version ที่บันทึกไว้");
            await CloseById(connection, transaction, table, idColumn,
                companyId, existing.Id, effectiveFrom, userId, token);
        }

        var futureWhere = process is null ? "" : " AND ProcessCode=@ProcessCode";
        await using (var future = new SqlCommand($"""
SELECT COUNT(*) FROM dbo.{table} WITH (UPDLOCK,HOLDLOCK)
WHERE CompanyID=@CompanyID AND IsActive=1 AND EffectiveFrom>@EffectiveFrom{futureWhere};
""", connection, transaction))
        {
            BindVersion(future, companyId, process, effectiveFrom, userId);
            if (Convert.ToInt32(await future.ExecuteScalarAsync(token)) > 0)
                throw new InvalidOperationException("มี Version ในอนาคตอยู่แล้ว กรุณาตรวจสอบวันที่เริ่มใช้");
        }

        var processColumns = process is null ? "" : ",ProcessCode";
        var processValues = process is null ? "" : ",@ProcessCode";
        await using var insert = new SqlCommand($"""
INSERT dbo.{table}
    (CompanyID{processColumns},{valueColumn},EffectiveFrom,EffectiveTo,IsActive,CreateBy)
VALUES
    (@CompanyID{processValues},@Value,@EffectiveFrom,@EffectiveTo,1,@UserID);
""", connection, transaction);
        BindVersion(insert, companyId, process, effectiveFrom, userId);
        Add(insert, "@Value", SqlDbType.VarChar, value, 30);
        Add(insert, "@EffectiveTo", SqlDbType.Date,
            current?.End?.ToDateTime(TimeOnly.MinValue));
        await insert.ExecuteNonQueryAsync(token);
    }

    private static async Task CloseVersion(
        SqlConnection connection, SqlTransaction transaction,
        string table, string idColumn, long companyId, string process,
        DateOnly effectiveFrom, long userId, CancellationToken token)
    {
        var current = await CurrentVersion(connection, transaction,
            table, idColumn, companyId, process, effectiveFrom, token);
        if (current is null) return;
        if (current.Value.Start > effectiveFrom)
            throw new InvalidOperationException(
                "วันที่เริ่มใช้ต้องไม่ก่อน Version ที่บันทึกไว้");
        if (current.Value.Start == effectiveFrom)
        {
            await using var deactivate = new SqlCommand($"""
UPDATE dbo.{table}
SET EffectiveTo=@EffectiveFrom,IsActive=0,
    UpdateDate=SYSUTCDATETIME(),UpdateBy=@UserID
WHERE {idColumn}=@ID AND CompanyID=@CompanyID;
""", connection, transaction);
            BindVersion(deactivate, companyId, null, effectiveFrom, userId);
            Add(deactivate, "@ID", SqlDbType.BigInt, current.Value.Id);
            await deactivate.ExecuteNonQueryAsync(token);
            return;
        }
        await CloseById(connection, transaction, table, idColumn,
            companyId, current.Value.Id, effectiveFrom, userId, token);
    }

    private static async Task CloseById(
        SqlConnection connection, SqlTransaction transaction,
        string table, string idColumn, long companyId, long id,
        DateOnly effectiveFrom, long userId, CancellationToken token)
    {
        await using var command = new SqlCommand($"""
UPDATE dbo.{table}
SET EffectiveTo=DATEADD(day,-1,@EffectiveFrom),
    UpdateDate=SYSUTCDATETIME(),UpdateBy=@UserID
WHERE {idColumn}=@ID AND CompanyID=@CompanyID;
""", connection, transaction);
        BindVersion(command, companyId, null, effectiveFrom, userId);
        Add(command, "@ID", SqlDbType.BigInt, id);
        await command.ExecuteNonQueryAsync(token);
    }

    private static async Task<(long Id, DateOnly Start, DateOnly? End)?> CurrentVersion(
        SqlConnection connection, SqlTransaction transaction,
        string table, string idColumn, long companyId, string? process, DateOnly effectiveFrom,
        CancellationToken token)
    {
        var processWhere = process is null ? "" : " AND ProcessCode=@ProcessCode";
        await using var command = new SqlCommand($"""
SELECT TOP (1) {idColumn},EffectiveFrom,EffectiveTo
FROM dbo.{table} WITH (UPDLOCK,HOLDLOCK)
WHERE CompanyID=@CompanyID AND IsActive=1 AND EffectiveFrom<=@EffectiveFrom
  AND (EffectiveTo IS NULL OR EffectiveTo>=@EffectiveFrom){processWhere}
ORDER BY EffectiveFrom DESC,{idColumn} DESC;
""", connection, transaction);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(command, "@EffectiveFrom", SqlDbType.Date, effectiveFrom.ToDateTime(TimeOnly.MinValue));
        if (process is not null)
            Add(command, "@ProcessCode", SqlDbType.VarChar, process, 30);
        await using var reader = await command.ExecuteReaderAsync(token);
        return await reader.ReadAsync(token)
            ? (reader.GetInt64(0), DateOnly.FromDateTime(reader.GetDateTime(1)),
                reader.IsDBNull(2) ? null : DateOnly.FromDateTime(reader.GetDateTime(2)))
            : null;
    }

    private static void BindVersion(
        SqlCommand command, long companyId, string? process,
        DateOnly effectiveFrom, long userId)
    {
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        if (process is not null)
            Add(command, "@ProcessCode", SqlDbType.VarChar, process, 30);
        Add(command, "@EffectiveFrom", SqlDbType.Date,
            effectiveFrom.ToDateTime(TimeOnly.MinValue));
        Add(command, "@UserID", SqlDbType.BigInt, userId);
    }

    private static bool ValidMap(
        Dictionary<string, string>? values,
        IEnumerable<string> required,
        Func<string, bool> validator) =>
        values is not null && required.All(key =>
            values.TryGetValue(key, out var value) && validator(Normalize(value)));

    private static bool IsProfile(string value) =>
        value is "OWNER_OPERATED" or "SEGREGATED_WORKFLOW" or "DEFAULT";

    private static bool IsBaseProfile(string value) =>
        value is "OWNER_OPERATED" or "SEGREGATED_WORKFLOW";

    private static bool IsRequestPolicy(string value) =>
        value is "SELF_SERVICE_AND_PROXY" or "PROXY_ONLY" or "SELF_SERVICE_ONLY";

    private static Dictionary<string, string> NormalizeMap(
        Dictionary<string, string> values) =>
        values.OrderBy(entry => entry.Key).ToDictionary(
            entry => Normalize(entry.Key), entry => Normalize(entry.Value));

    private static string Normalize(string value) => value.Trim().ToUpperInvariant();

    private static DateOnly ThailandBusinessDate() =>
        DateOnly.FromDateTime(DateTime.UtcNow.Add(ThailandOffset));

    private static string? Clean(string? value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();

    private static string Token(State state)
    {
        var canonical = JsonSerializer.Serialize(new
        {
            state.DefaultProfileCode,
            ProxyRules = state.ProxyRules.OrderBy(x => x.Key),
            ProcessProfiles = state.ProcessProfiles.OrderBy(x => x.Key),
            RequestPolicies = state.RequestPolicies.OrderBy(x => x.Key),
            state.DefaultAttendancePeriodSchemeId,
            state.ActiveEmployeeCount,
            state.EmployeeWithoutLoginCount,
        });
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(canonical)));
    }

    private static async Task<string> Caption(
        SqlConnection connection, CancellationToken token)
    {
        await using var command = new SqlCommand(
            "SELECT TOP (1) MenuName FROM dbo.TDADMainMenu WHERE MenuCode=@MenuCode",
            connection);
        Add(command, "@MenuCode", SqlDbType.Char, MenuCode, 5);
        return Convert.ToString(await command.ExecuteScalarAsync(token)) ??
               "กำหนดค่าระบบเวลา";
    }

    private static void Add(
        SqlCommand command, string name, SqlDbType type,
        object? value, int size = 0)
    {
        var parameter = size != 0
            ? command.Parameters.Add(name, type, size)
            : command.Parameters.Add(name, type);
        parameter.Value = value ?? DBNull.Value;
    }
}
