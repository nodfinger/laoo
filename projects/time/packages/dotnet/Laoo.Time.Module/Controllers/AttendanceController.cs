using System.Data;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooTimeModule.Controllers;

[ApiController]
[Authorize]
[Route("api/time/attendance")]
public sealed class AttendanceController(IConfiguration configuration) : ControllerBase
{
    private const string MenuCode = "27001";
    private const string RawEventsMenuCode = "25001";
    private const string DailyResultsMenuCode = "25002";
    private const string SummaryReportMenuCode = "29004";
    public sealed record EventRequest(string SourceEventId, string DeviceCode, DateTime EventDateTime, string? PayloadHash);
    public sealed record ImportRequest(string IdempotencyKey, string SourceCode, IReadOnlyList<EventRequest> Events);
    public sealed record EventPeriod(long PatternId, DateOnly Start, DateOnly End);

    [HttpGet("events/rotation-period-options")]
    public async Task<IActionResult> RotationPeriodOptions(CancellationToken token, [FromQuery] string? screen = null)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var connection = await Open(token);
        if (screen is not (null or "results")) return BadRequest();
        if (!await Can(connection, screen == "results" ? DailyResultsMenuCode : RawEventsMenuCode, "VIEW", token)) return Forbid();
        await using var query = new SqlCommand("""
            SELECT P.RotationPatternID,P.PatternName,P.RuleCode,P.RuleAnchorDate,P.RuleIntervalDays,P.RuleBoundaries,
                   F.FirstDate,V.CycleDays
            FROM dbo.TDTMRotationPattern P
            OUTER APPLY (SELECT MIN(EffectiveFrom) FirstDate FROM dbo.TDTMRotationPatternVersion
              WHERE CompanyID=P.CompanyID AND RotationPatternID=P.RotationPatternID) F
            OUTER APPLY (SELECT TOP(1) CycleDays FROM dbo.TDTMRotationPatternVersion
              WHERE CompanyID=P.CompanyID AND RotationPatternID=P.RotationPatternID AND IsActive=1 AND EffectiveTo IS NULL
              ORDER BY EffectiveFrom DESC) V
            WHERE P.CompanyID=@C AND P.IsActive=1 ORDER BY P.PatternName,P.RotationPatternID;
            SELECT P.RotationPatternID,A.PeriodStartDate,A.PeriodEndDate
            FROM dbo.TDTMRotationPattern P JOIN dbo.TDTMAttendancePeriodScheme S
              ON S.CompanyID=P.CompanyID AND S.SchemeCode=CONCAT('WEEKLY-',P.RotationPatternID)
            JOIN dbo.TDTMAttendancePeriod A ON A.CompanyID=S.CompanyID AND A.AttendancePeriodSchemeID=S.AttendancePeriodSchemeID
            WHERE P.CompanyID=@C AND P.IsActive=1 AND P.RuleCode='WEEKLY'
            ORDER BY A.PeriodStartDate;
            """, connection);
        Add(query,"@C",SqlDbType.BigInt,company);
        await using var reader = await query.ExecuteReaderAsync(token);
        var patterns = new List<object>();
        while (await reader.ReadAsync(token)) patterns.Add(new {
            id=reader.GetInt64(0), name=reader.GetString(1), rule=reader.IsDBNull(2)?null:reader.GetString(2),
            anchor=reader.IsDBNull(3)?(DateOnly?)null:DateOnly.FromDateTime(reader.GetDateTime(3)),
            interval=reader.IsDBNull(4)?(int?)null:reader.GetInt32(4), boundaries=reader.IsDBNull(5)?null:reader.GetString(5),
            firstDate=reader.IsDBNull(6)?(DateOnly?)null:DateOnly.FromDateTime(reader.GetDateTime(6)),
            cycleDays=reader.IsDBNull(7)?(int?)null:reader.GetInt32(7)
        });
        await reader.NextResultAsync(token);
        var periods = new List<object>();
        while (await reader.ReadAsync(token)) periods.Add(new {
            patternId=reader.GetInt64(0), start=DateOnly.FromDateTime(reader.GetDateTime(1)), end=DateOnly.FromDateTime(reader.GetDateTime(2))
        });
        return Ok(new { patterns, periods });
    }

    [HttpPost("events/import")]
    public async Task<IActionResult> Import(ImportRequest request, CancellationToken token)
    {
        if (!Scope(out var companyId, out var userId)) return Forbid();
        if (string.IsNullOrWhiteSpace(request.IdempotencyKey) || request.IdempotencyKey.Trim().Length > 100 || string.IsNullOrWhiteSpace(request.SourceCode) || request.SourceCode.Trim().Length > 50 || request.Events is null || request.Events.Count is < 1 or > 1000) return BadRequest(new { message = "ข้อมูล Batch นำเข้าไม่ถูกต้อง" });
        await using var connection = await Open(token); if (!await Can(connection, "EDIT", token)) return Forbid();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable, token);
        try
        {
            if (string.Equals(request.SourceCode.Trim(), "TIME_CORRECTION", StringComparison.OrdinalIgnoreCase)) return BadRequest(new { message = "แหล่งข้อมูลนี้ใช้สำหรับคำขอปรับเวลา" });
            var previous = await Batch(connection, transaction, companyId, request.IdempotencyKey.Trim(), token);
            if (previous.HasValue) { await transaction.CommitAsync(token); return Ok(new { attendanceImportBatchId = previous.Value, replayed = true }); }
            var normalized = new List<(EventRequest Event, string Source, string Device, byte[] Payload, byte[] Fingerprint, long Employee)>();
            var seen = new HashSet<string>(StringComparer.Ordinal);
            foreach (var item in request.Events)
            {
                if (string.IsNullOrWhiteSpace(item.SourceEventId) || item.SourceEventId.Trim().Length > 150 || string.IsNullOrWhiteSpace(item.DeviceCode) || item.DeviceCode.Trim().Length > 100) throw new InvalidOperationException("รายการเวลาใน Batch ไม่ถูกต้อง");
                var source = request.SourceCode.Trim().ToUpperInvariant(); var device = item.DeviceCode.Trim(); var occurred = DateTime.SpecifyKind(item.EventDateTime, DateTimeKind.Unspecified);
                var payload = Hash(item.PayloadHash?.Trim() ?? string.Empty); var fingerprint = Hash($"{source}|{item.SourceEventId.Trim()}|{device}|{occurred:O}|{Convert.ToHexString(payload)}");
                if (!seen.Add(Convert.ToHexString(fingerprint))) throw new InvalidOperationException("มีข้อมูลเวลาซ้ำภายใน Batch เดียวกัน");
                var employee = await EmployeeForDevice(connection, transaction, companyId, device, occurred, token) ?? throw new InvalidOperationException($"ไม่พบรหัสที่เครื่อง {device} ที่มีผลในเวลาที่นำเข้า");
                normalized.Add((item, source, device, payload, fingerprint, employee));
            }
            var batchId = await InsertBatch(connection, transaction, companyId, request, userId, 0, 0, token);
            var accepted = 0; var skipped = 0; var affected = new HashSet<(long Employee, DateOnly Date)>();
            foreach (var item in normalized)
            {
                if (await Exists(connection, transaction, companyId, item.Fingerprint, token)) { skipped++; continue; }
                await InsertEvent(connection, transaction, batchId, companyId, userId, item, token); accepted++;
                var date = DateOnly.FromDateTime(item.Event.EventDateTime); affected.Add((item.Employee, date)); affected.Add((item.Employee, date.AddDays(-1)));
            }
            await UpdateBatch(connection, transaction, batchId, accepted, skipped, token);
            foreach (var work in affected) await AttendanceCalculator.RecalculateAsync(connection, transaction, companyId, work.Employee, work.Date, userId, token);
            await transaction.CommitAsync(token); return Ok(new { attendanceImportBatchId = batchId, acceptedCount = accepted, skippedCount = skipped });
        }
        catch (InvalidOperationException exception) { await transaction.RollbackAsync(token); return Conflict(new { message = exception.Message }); }
    }

    [HttpGet("results/actions")]
    public async Task<IActionResult> ResultActions(CancellationToken token)
    {
        if (!Scope(out _, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, DailyResultsMenuCode, "VIEW", token)) return Forbid();
        return Ok(new
        {
            menuCode = DailyResultsMenuCode,
            caption = await Caption(connection, DailyResultsMenuCode, token),
            screenType = 3,
            view = true,
            export = await CanExportAttendance(connection,token,DailyResultsMenuCode),
        });
    }

    [HttpGet("results")]
    public async Task<IActionResult> Results(
        [FromQuery] DateOnly? fromWorkDate,
        [FromQuery] DateOnly? toWorkDate,
        [FromQuery] long? employeeId,
        [FromQuery] DateOnly? workDate,
        [FromQuery] string? employee,
        [FromQuery] string? statusCode,
        [FromQuery] int page = 1,
        [FromQuery] int pageSize = 30,
        CancellationToken token = default,
        [FromQuery] string? employeeIds = null, [FromQuery] string? divisionIds = null,
        [FromQuery] string? departmentIds = null, [FromQuery] string? groupIds = null,
        [FromQuery] string? patternIds = null, [FromQuery] string? periodRanges = null, [FromQuery] bool pendingOnly = false, [FromQuery] bool correctionOnly = false, [FromQuery] string? sessionIssues = null, [FromQuery] long? payrollProfileId = null)
    {
        if (!Scope(out var companyId, out var userId)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, DailyResultsMenuCode, "VIEW", token)) return Forbid();

        if (payrollProfileId.HasValue && !await CanExportAttendance(connection,token,DailyResultsMenuCode)) return Forbid();
        var from = workDate ?? fromWorkDate ?? ThailandToday();
        var to = workDate ?? toWorkDate ?? ThailandToday();
        if (from > to) return BadRequest(new { message = "วันที่เริ่มต้นต้องไม่เกินวันที่สิ้นสุด" });
        if (page < 1) page = 1;
        pageSize = Math.Clamp(pageSize, 1, 30);

        var where = $"""
WHERE R.CompanyID=@CompanyID AND R.IsCurrent=1
  AND R.WorkDate>=@FromWorkDate AND R.WorkDate<=@ToWorkDate
  AND (@EmployeeID IS NULL OR R.EmployeeID=@EmployeeID)
  AND (@Employee IS NULL OR E.EmployeeCode LIKE N'%'+@Employee+'%' OR E.FullName LIKE N'%'+@Employee+'%')
  AND (@StatusCode IS NULL OR R.StatusCode=@StatusCode)
  AND
  (
    EXISTS(SELECT 1 FROM dbo.TDADUser U WHERE U.CompanyID=@CompanyID AND U.UserID=@UserID AND U.IsActive=1 AND U.IsCompanyAdmin=1)
    OR {ProxyRuleStore.ResponsibleEmployeeSql("E.EmployeeID","@CompanyID","@UserID")}
    OR EXISTS
    (
      SELECT 1 FROM dbo.TDTMEmployeeDataScopeGrant G
      WHERE G.CompanyID=@CompanyID AND G.IsActive=1
        AND G.EffectiveFrom<=@BusinessNow AND (G.EffectiveTo IS NULL OR G.EffectiveTo>@BusinessNow)
        AND
        (
          G.UserID=@UserID
          OR G.RoleGroupID IN
          (
            SELECT ERG.RoleGroupID
            FROM dbo.TDADUserEmployee UE
            JOIN dbo.TDADEmployeeRoleGroup ERG ON ERG.EmployeeID=UE.EmployeeID AND ERG.IsActive=1
              AND ERG.EffectiveFrom<=@BusinessDate AND (ERG.EffectiveTo IS NULL OR ERG.EffectiveTo>=@BusinessDate)
            WHERE UE.CompanyID=@CompanyID AND UE.UserID=@UserID AND UE.IsActive=1
          )
        )
        AND
        (
          G.ScopeTypeCode='ALL'
          OR (G.ScopeTypeCode='SELF' AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE WHERE UE.CompanyID=@CompanyID AND UE.UserID=@UserID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1))
          OR (G.ScopeTypeCode='DIVISION' AND G.ScopeReferenceID=E.DivisionOrgUnitID)
          OR (G.ScopeTypeCode='DEPARTMENT' AND G.ScopeReferenceID=E.DepartmentOrgUnitID)
        )
    )
  )
""";
        if (!string.IsNullOrWhiteSpace(periodRanges))
        {
            try {
                var ranges = System.Text.Json.JsonSerializer.Deserialize<EventPeriod[]>(periodRanges, new System.Text.Json.JsonSerializerOptions { PropertyNameCaseInsensitive = true });
                if (ranges is not { Length: > 0 } || ranges.Any(r => r is null || r.PatternId <= 0 || r.Start == default || r.End < r.Start)) return BadRequest(new { message = "ช่วงวันที่ที่เลือกไม่ถูกต้อง" });
            } catch (System.Text.Json.JsonException) { return BadRequest(new { message = "ช่วงวันที่ที่เลือกไม่ถูกต้อง" }); }
        }
        var filteredWhere = where + """
 AND (@EmployeeIds IS NULL OR E.EmployeeID IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@EmployeeIds,',')))
 AND (@DivisionIds IS NULL OR E.DivisionOrgUnitID IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@DivisionIds,',')))
 AND (@DepartmentIds IS NULL OR E.DepartmentOrgUnitID IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@DepartmentIds,',')))
 AND (@GroupIds IS NULL OR (SELECT TOP(1) GA.WorkScheduleGroupID FROM dbo.TDTMWorkScheduleGroupAssignment GA
     WHERE GA.CompanyID=R.CompanyID AND GA.EmployeeID=R.EmployeeID AND GA.IsActive=1
       AND GA.EffectiveFrom<=R.WorkDate AND (GA.EffectiveTo IS NULL OR GA.EffectiveTo>=R.WorkDate)
     ORDER BY GA.EffectiveFrom DESC,GA.WorkScheduleGroupAssignmentID DESC)
     IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@GroupIds,',')))
 AND ((@PatternIds IS NULL AND @PeriodRanges IS NULL) OR EXISTS (
   SELECT 1 FROM (
     SELECT TOP(1) P.RotationPatternID FROM dbo.TDTMWorkScheduleGroupAssignment GA
     CROSS APPLY (SELECT TOP(1) X.RotationPatternID FROM (
       SELECT RotationPatternID,CompanyID,WorkScheduleGroupID,EffectiveFrom,EffectiveTo,0 Priority FROM dbo.TDTMGroupShiftRotation WHERE IsActive=1
       UNION ALL SELECT RotationPatternID,CompanyID,WorkScheduleGroupID,PeriodStart,PeriodEnd,1 FROM dbo.TDTMPeriodGroupShift
     ) X JOIN dbo.TDTMRotationPattern P0 ON P0.CompanyID=X.CompanyID AND P0.RotationPatternID=X.RotationPatternID AND P0.IsActive=1
       WHERE X.CompanyID=GA.CompanyID AND X.WorkScheduleGroupID=GA.WorkScheduleGroupID AND X.EffectiveFrom<=R.WorkDate
       AND (X.EffectiveTo IS NULL OR X.EffectiveTo>=R.WorkDate) ORDER BY X.Priority DESC,X.EffectiveFrom DESC,X.RotationPatternID DESC) P
     WHERE GA.CompanyID=R.CompanyID AND GA.EmployeeID=R.EmployeeID AND GA.IsActive=1 AND GA.EffectiveFrom<=R.WorkDate
       AND (GA.EffectiveTo IS NULL OR GA.EffectiveTo>=R.WorkDate)
     ORDER BY GA.EffectiveFrom DESC,GA.WorkScheduleGroupAssignmentID DESC
   ) CurrentPattern WHERE (@PatternIds IS NULL OR CurrentPattern.RotationPatternID IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@PatternIds,',')))
     AND (@PeriodRanges IS NULL OR EXISTS(SELECT 1 FROM OPENJSON(@PeriodRanges) WITH(PatternId bigint '$.patternId',StartDate date '$.start',EndDate date '$.end') PR
       WHERE PR.PatternId=CurrentPattern.RotationPatternID AND R.WorkDate BETWEEN PR.StartDate AND PR.EndDate))
  ) OR EXISTS (
   SELECT 1 FROM dbo.VWTMEffectivePeriodAssignment A
   JOIN dbo.TDTMAttendancePeriodScheme S ON S.CompanyID=A.CompanyID AND S.AttendancePeriodSchemeID=A.AttendancePeriodSchemeID
   JOIN dbo.TDTMRotationPattern P ON P.CompanyID=S.CompanyID AND P.RuleCode='WEEKLY' AND P.IsActive=1
     AND S.SchemeCode=CONCAT('WEEKLY-',P.RotationPatternID)
   WHERE A.CompanyID=R.CompanyID AND A.EmployeeID=R.EmployeeID AND A.EffectiveFrom<=R.WorkDate
     AND (A.EffectiveTo IS NULL OR A.EffectiveTo>=R.WorkDate)
     AND (@PatternIds IS NULL OR P.RotationPatternID IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@PatternIds,',')))
     AND (@PeriodRanges IS NULL OR EXISTS(SELECT 1 FROM OPENJSON(@PeriodRanges) WITH(PatternId bigint '$.patternId',StartDate date '$.start',EndDate date '$.end') PR
       WHERE PR.PatternId=P.RotationPatternID AND R.WorkDate BETWEEN PR.StartDate AND PR.EndDate))
  ))
""";
        var issues = (sessionIssues ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).ToHashSet(StringComparer.OrdinalIgnoreCase);
        if (issues.Any(issue => issue is not ("ABSENT" or "NO_IN" or "NO_OUT" or "DAY_OFF"))) return BadRequest(new { message = "ตัวกรองสถานะช่วงเวลาไม่ถูกต้อง" });
        if (issues.Count > 0)
        {
            var conditions = new List<string>();
            if (issues.Contains("ABSENT")) conditions.Add("(S.ActualInDateTime IS NULL AND S.ActualOutDateTime IS NULL AND R.StatusCode NOT IN ('LEAVE','LEAVE_PARTIAL'))");
            if (issues.Contains("NO_IN")) conditions.Add("(S.ActualInDateTime IS NULL AND S.ActualOutDateTime IS NOT NULL)");
            if (issues.Contains("NO_OUT")) conditions.Add("(S.ActualInDateTime IS NOT NULL AND S.ActualOutDateTime IS NULL)");
            var filters = new List<string>();
            if (issues.Contains("DAY_OFF")) filters.Add("R.StatusCode='DAY_OFF'");
            if (conditions.Count > 0)
                filters.Add("EXISTS (SELECT 1 FROM dbo.TDTMAttendanceSessionResult S JOIN dbo.TDTMAttendanceSessionRule SR ON SR.AttendanceSessionRuleID=S.AttendanceSessionRuleID AND SR.CompanyID=R.CompanyID WHERE S.AttendanceResultID=R.AttendanceResultID AND SR.SessionTypeCode='WORK' AND (" + string.Join(" OR ", conditions) + "))");
            filteredWhere += " AND (" + string.Join(" OR ", filters) + ")";
        }
        var total = await CountResults(connection, filteredWhere, companyId, userId, from, to, employeeId, employee, statusCode, token, employeeIds, divisionIds, departmentIds, groupIds, patternIds, periodRanges);
        await using var command = new SqlCommand($"""
SELECT R.AttendanceResultID,R.EmployeeID,E.EmployeeCode,E.FullName,R.WorkDate,R.StatusCode,
       R.ScheduledWorkMinutes,R.ActualWorkMinutes,R.LateMinutes,R.EarlyMinutes,R.UnresolvedReason,R.ResultVersion,
       LA.LeaveMinutes,LA.LeaveTypeNames,R.ActualOvertimeMinutes,
       (SELECT S.SequenceNo AS sequence, SR.RuleName AS name, S.ActualInDateTime AS actualIn,
               S.ActualOutDateTime AS actualOut, S.SessionStatusCode AS status
        FROM dbo.TDTMAttendanceSessionResult S
        JOIN dbo.TDTMAttendanceSessionRule SR ON SR.AttendanceSessionRuleID=S.AttendanceSessionRuleID AND SR.CompanyID=R.CompanyID
        WHERE S.AttendanceResultID=R.AttendanceResultID AND SR.SessionTypeCode='WORK'
        ORDER BY S.SequenceNo FOR JSON PATH, INCLUDE_NULL_VALUES) AS SessionsJson,
       (SELECT S.SequenceNo AS sequence,SR.RuleName AS name,S.ActualInDateTime AS actualIn,
               S.ActualOutDateTime AS actualOut,S.WorkMinutes AS minutes,
               S.SessionStatusCode AS status
        FROM dbo.TDTMAttendanceSessionResult S
        JOIN dbo.TDTMAttendanceSessionRule SR ON SR.AttendanceSessionRuleID=S.AttendanceSessionRuleID AND SR.CompanyID=R.CompanyID
        WHERE S.AttendanceResultID=R.AttendanceResultID AND SR.SessionTypeCode='OT'
        ORDER BY S.SequenceNo FOR JSON PATH, INCLUDE_NULL_VALUES) AS OtSessionsJson
       {(payrollProfileId.HasValue ? ",(SELECT TOP (1) D.DeviceCode FROM dbo.TDTMAttendanceDeviceCodeAssignment D WHERE D.CompanyID=R.CompanyID AND D.EmployeeID=R.EmployeeID AND D.EffectiveFromDateTime<DATEADD(day,1,R.WorkDate) AND (D.EffectiveToDateTime IS NULL OR D.EffectiveToDateTime>R.WorkDate) ORDER BY D.EffectiveFromDateTime DESC,D.DeviceCodeAssignmentID DESC)" : "")}
FROM dbo.TDTMAttendanceResult R
JOIN dbo.TDADEmployee E ON E.EmployeeID=R.EmployeeID AND E.CompanyID=R.CompanyID
OUTER APPLY(SELECT SUM(A.AppliedLeaveMinutes) LeaveMinutes,STRING_AGG(T.LeaveTypeName,N', ') LeaveTypeNames FROM dbo.TDTMAttendanceLeaveApplication A JOIN dbo.TDTMLeaveRequest L ON L.RequestID=A.LeaveRequestID JOIN dbo.TDTMLeaveType T ON T.LeaveTypeID=L.LeaveTypeID WHERE A.AttendanceResultID=R.AttendanceResultID AND A.IsActive=1)LA
{filteredWhere}
ORDER BY R.WorkDate DESC,E.EmployeeCode,R.AttendanceResultID DESC
{(payrollProfileId.HasValue ? "" : "OFFSET @Offset ROWS FETCH NEXT @PageSize ROWS ONLY")};
""", connection);
        BindResultFilters(command, companyId, userId, from, to, employeeId, employee, statusCode, page, pageSize);
        BindEventMultiFilters(command, employeeIds, divisionIds, departmentIds, groupIds);
        Add(command,"@PatternIds",SqlDbType.NVarChar,Clean(patternIds),-1); Add(command,"@PeriodRanges",SqlDbType.NVarChar,Clean(periodRanges),-1);
        await using var reader = await command.ExecuteReaderAsync(token);
        if (payrollProfileId is long profileId)
        {
            var rows=new List<PayrollExportsController.DailyExportRow>();
            while(await reader.ReadAsync(token)) rows.Add(new(reader.GetString(2),reader.GetString(3),reader.IsDBNull(17)?"":reader.GetString(17),reader.GetDateTime(4),System.Text.Json.JsonSerializer.Deserialize<System.Text.Json.JsonElement>(reader.GetString(15)),reader.GetString(5),reader.GetInt32(6),reader.GetInt32(7),reader.GetInt32(8),reader.GetInt32(9),reader.GetInt32(14)));
            await reader.CloseAsync();
            try
            {
                var file=await PayrollExportsController.DailyFile(connection,companyId,profileId,rows,token);
                return file is null ? BadRequest(new {message="รูปแบบส่งออกไม่พร้อมใช้งาน"}) : Ok(file);
            }
            catch(InvalidDataException e){return BadRequest(new {message=e.Message});}
        }
        var items = new List<object>();
        while (await reader.ReadAsync(token))
        {
            items.Add(new
            {
                attendanceResultId = reader.GetInt64(0),
                employeeId = reader.GetInt64(1),
                employeeCode = reader.GetString(2),
                fullName = reader.GetString(3),
                workDate = DateOnly.FromDateTime(reader.GetDateTime(4)),
                statusCode = reader.GetString(5),
                scheduledWorkMinutes = reader.GetInt32(6),
                actualWorkMinutes = reader.GetInt32(7),
                actualOvertimeMinutes = reader.GetInt32(14),
                lateMinutes = reader.GetInt32(8),
                earlyMinutes = reader.GetInt32(9),
                unresolvedReason = reader.IsDBNull(10) ? null : reader.GetString(10),
                sessions = System.Text.Json.JsonSerializer.Deserialize<System.Text.Json.JsonElement>(reader.IsDBNull(15) ? "[]" : reader.GetString(15)),
                otSessions = System.Text.Json.JsonSerializer.Deserialize<System.Text.Json.JsonElement>(reader.IsDBNull(16) ? "[]" : reader.GetString(16)),
                resultVersion = reader.GetInt32(11), leaveMinutes = reader.IsDBNull(12)?0:reader.GetInt32(12), leaveTypeNames = reader.IsDBNull(13)?null:reader.GetString(13),
            });
        }
        await reader.CloseAsync();
        var scopeIndex = where.IndexOf("EXISTS(SELECT 1 FROM dbo.TDADUser U", StringComparison.Ordinal);
        if (scopeIndex < 0) throw new InvalidOperationException("ไม่สามารถตรวจสอบขอบเขตข้อมูลพนักงาน");
        var scopeWhere = "WHERE E.CompanyID=@CompanyID AND (" + where[scopeIndex..];
        await using var lookup = new SqlCommand($"""
SELECT DISTINCT E.EmployeeID,E.EmployeeCode,E.FullName,E.NickName,E.DivisionOrgUnitID,DV.NameTH,
 E.DepartmentOrgUnitID,DP.NameTH,WG.WorkScheduleGroupID,WG.GroupName
FROM dbo.TDADEmployee E
LEFT JOIN dbo.TDADOrganizationUnit DV ON DV.OrgUnitID=E.DivisionOrgUnitID AND DV.CompanyID=E.CompanyID
LEFT JOIN dbo.TDADOrganizationUnit DP ON DP.OrgUnitID=E.DepartmentOrgUnitID AND DP.CompanyID=E.CompanyID
LEFT JOIN dbo.TDTMWorkScheduleGroupAssignment GA ON GA.CompanyID=E.CompanyID AND GA.EmployeeID=E.EmployeeID AND GA.IsActive=1
 AND GA.EffectiveFrom<=@ToWorkDate AND (GA.EffectiveTo IS NULL OR GA.EffectiveTo>=@FromWorkDate)
LEFT JOIN dbo.TDTMWorkScheduleGroup WG ON WG.WorkScheduleGroupID=GA.WorkScheduleGroupID AND WG.CompanyID=E.CompanyID
{scopeWhere}
""", connection);
        BindResultFilters(lookup, companyId, userId, from, to, null, null, null, 1, 30);
        var employees=new Dictionary<long,object>();
        var divisions=new Dictionary<long,string>(); var departments=new Dictionary<long,string>(); var groups=new Dictionary<long,string>();
        await using (var r=await lookup.ExecuteReaderAsync(token)) {
            while(await r.ReadAsync(token)) {
                employees[r.GetInt64(0)]=new {id=r.GetInt64(0),code=r.GetString(1),name=r.GetString(2),nickName=r.IsDBNull(3)?null:r.GetString(3)};
                if(!r.IsDBNull(4)&&!r.IsDBNull(5)) divisions[r.GetInt64(4)]=r.GetString(5);
                if(!r.IsDBNull(6)&&!r.IsDBNull(7)) departments[r.GetInt64(6)]=r.GetString(7);
                if(!r.IsDBNull(8)&&!r.IsDBNull(9)) groups[r.GetInt64(8)]=r.GetString(9);
            }
        }
        return Ok(new { total, page, pageSize, items, employees=employees.Values,
            divisions=divisions.Select(x=>new {id=x.Key,name=x.Value}),
            departments=departments.Select(x=>new {id=x.Key,name=x.Value}),
            groups=groups.Select(x=>new {id=x.Key,name=x.Value}) });
    }

    [HttpGet("results/{resultId:long}/punches")]
    public async Task<IActionResult> ResultPunches(long resultId, CancellationToken token)
    {
        if (!Scope(out var companyId, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, DailyResultsMenuCode, "VIEW", token) ||
            !await Can(connection, RawEventsMenuCode, "VIEW", token)) return Forbid();

        await using var resultQuery = new SqlCommand("""
SELECT R.EmployeeID,R.WorkDate,E.EmployeeCode,E.FullName,E.NickName,
       COALESCE((SELECT TOP(1) EmployeeNameDisplay FROM dbo.TDSTCompanySetUp WHERE CompanyID=R.CompanyID AND OwnerType='C' AND IsActive=1),'FULL'),
       DV.NameTH,DP.NameTH,POS.Name
FROM dbo.TDTMAttendanceResult R
JOIN dbo.TDADEmployee E ON E.CompanyID=R.CompanyID AND E.EmployeeID=R.EmployeeID
LEFT JOIN dbo.TDADOrganizationUnit DV ON DV.CompanyID=E.CompanyID AND DV.OrgUnitID=E.DivisionOrgUnitID
LEFT JOIN dbo.TDADOrganizationUnit DP ON DP.CompanyID=E.CompanyID AND DP.OrgUnitID=E.DepartmentOrgUnitID
OUTER APPLY (SELECT TOP(1) M.Name FROM dbo.TDSTMaster M WHERE M.OwnerType=N'C' AND ISNULL(M.OwnerPartnerID,0)=0 AND M.OwnerCompanyID=E.CompanyID AND M.MasterGroupCode=N'008' AND M.MasterCode=E.PositionCode) POS
WHERE R.CompanyID=@C AND R.AttendanceResultID=@R AND R.IsCurrent=1
""", connection);
        Add(resultQuery,"@C",SqlDbType.BigInt,companyId); Add(resultQuery,"@R",SqlDbType.BigInt,resultId);
        long employeeId; DateOnly workDate; string employeeCode; string fullName; string nickName; string nameDisplay;
        string? divisionName, departmentName, positionName;
        await using (var reader = await resultQuery.ExecuteReaderAsync(token))
        {
            if (!await reader.ReadAsync(token)) return NotFound();
            employeeId=reader.GetInt64(0); workDate=DateOnly.FromDateTime(reader.GetDateTime(1));
            employeeCode=reader.GetString(2); fullName=reader.GetString(3);
            nickName=reader.IsDBNull(4)?"":reader.GetString(4).Trim(); nameDisplay=reader.GetString(5);
            divisionName=reader.IsDBNull(6)?null:reader.GetString(6);
            departmentName=reader.IsDBNull(7)?null:reader.GetString(7);
            positionName=reader.IsDBNull(8)?null:reader.GetString(8);
        }

        // Reuse the daily-results scope check so a caller cannot inspect another employee by guessing an ID.
        var scoped = await Results(null,null,employeeId,workDate,null,null,1,30,token);
        if (scoped is not OkObjectResult ok || ok.Value is null) return scoped;
        var authorized = System.Text.Json.JsonSerializer.SerializeToElement(ok.Value)
            .GetProperty("items").EnumerateArray()
            .Any(item => item.GetProperty("attendanceResultId").GetInt64() == resultId);
        if (!authorized) return NotFound();

        await using var rangeQuery = new SqlCommand("""
SELECT MIN(DATEADD(day,DATEDIFF(day,0,R.WorkDate)+S.InWindowStartDayOffset,CAST(S.InWindowStartTime AS datetime2))),
       MAX(DATEADD(day,DATEDIFF(day,0,R.WorkDate)+S.OutWindowEndDayOffset,CAST(S.OutWindowEndTime AS datetime2)))
FROM dbo.TDTMAttendanceResult R
JOIN dbo.TDTMAttendanceSessionRule S ON S.CompanyID=R.CompanyID AND S.ShiftTemplateVersionID=R.ShiftTemplateVersionID
WHERE R.CompanyID=@C AND R.AttendanceResultID=@R AND R.EmployeeID=@E AND R.IsCurrent=1
""",connection);
        Add(rangeQuery,"@C",SqlDbType.BigInt,companyId); Add(rangeQuery,"@R",SqlDbType.BigInt,resultId); Add(rangeQuery,"@E",SqlDbType.BigInt,employeeId);
        var start=workDate.ToDateTime(TimeOnly.MinValue); var end=start.AddDays(1); var hasSchedule=false;
        await using (var reader=await rangeQuery.ExecuteReaderAsync(token))
        {
            if (await reader.ReadAsync(token) && !reader.IsDBNull(0) && !reader.IsDBNull(1))
            { start=reader.GetDateTime(0); end=reader.GetDateTime(1); hasSchedule=true; }
        }
        await using var eventsQuery = new SqlCommand("""
SELECT A.EventDateTime FROM dbo.VWTMAttendanceEventStatus A
WHERE A.IsEffective=1 AND A.CompanyID=@C AND A.EmployeeID=@E AND A.EventDateTime>=@F
  AND (A.EventDateTime<@T OR (@InclusiveEnd=1 AND A.EventDateTime=@T))
  AND EXISTS(SELECT 1 FROM dbo.TDTMAttendanceResult R WHERE R.CompanyID=@C AND R.AttendanceResultID=@R AND R.EmployeeID=@E AND R.IsCurrent=1)
ORDER BY A.EventDateTime,A.AttendanceEventID
""",connection);
        Add(eventsQuery,"@C",SqlDbType.BigInt,companyId); Add(eventsQuery,"@E",SqlDbType.BigInt,employeeId); Add(eventsQuery,"@R",SqlDbType.BigInt,resultId);
        Add(eventsQuery,"@F",SqlDbType.DateTime2,start); Add(eventsQuery,"@T",SqlDbType.DateTime2,end); Add(eventsQuery,"@InclusiveEnd",SqlDbType.Bit,hasSchedule);
        var punches=new List<DateTime>();
        await using (var reader=await eventsQuery.ExecuteReaderAsync(token))
            while(await reader.ReadAsync(token)) punches.Add(reader.GetDateTime(0));
        var displayName = nameDisplay == "NICK" && nickName.Length > 0 ? nickName : fullName;
        if (nameDisplay != "FULL" && nameDisplay != "NICK" && nickName.Length > 0) displayName += $" ({nickName})";
        return Ok(new { employeeCode,fullName,displayName,divisionName,departmentName,positionName,workDate,rangeStart=start,rangeEnd=end,hasSchedule,punches });
    }

    private static async Task<long> CountResults(SqlConnection connection, string where,
        long companyId, long userId, DateOnly from, DateOnly to, long? employeeId, string? employee,
        string? statusCode, CancellationToken token, string? employeeIds, string? divisionIds, string? departmentIds, string? groupIds, string? patternIds, string? periodRanges)
    {
        await using var command = new SqlCommand($"""
SELECT COUNT_BIG(1)
FROM dbo.TDTMAttendanceResult R
JOIN dbo.TDADEmployee E ON E.EmployeeID=R.EmployeeID AND E.CompanyID=R.CompanyID
{where}
""", connection);
        BindResultFilters(command, companyId, userId, from, to, employeeId, employee, statusCode, 1, 30);
        BindEventMultiFilters(command, employeeIds, divisionIds, departmentIds, groupIds);
        Add(command,"@PatternIds",SqlDbType.NVarChar,Clean(patternIds),-1); Add(command,"@PeriodRanges",SqlDbType.NVarChar,Clean(periodRanges),-1);
        return Convert.ToInt64(await command.ExecuteScalarAsync(token));
    }

    private static void BindResultFilters(SqlCommand command, long companyId, long userId,
        DateOnly from, DateOnly to, long? employeeId, string? employee, string? statusCode, int page, int pageSize)
    {
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(command, "@UserID", SqlDbType.BigInt, userId);
        Add(command, "@FromWorkDate", SqlDbType.Date, from.ToDateTime(TimeOnly.MinValue));
        Add(command, "@ToWorkDate", SqlDbType.Date, to.ToDateTime(TimeOnly.MinValue));
        Add(command, "@EmployeeID", SqlDbType.BigInt, employeeId);
        Add(command, "@Employee", SqlDbType.NVarChar, Clean(employee), 150);
        Add(command, "@StatusCode", SqlDbType.VarChar, Clean(statusCode)?.ToUpperInvariant(), 20);
        Add(command, "@BusinessNow", SqlDbType.DateTime2, ThailandNow());
        Add(command, "@BusinessDate", SqlDbType.Date, ThailandToday().ToDateTime(TimeOnly.MinValue));
        Add(command, "@Offset", SqlDbType.Int, (page - 1) * pageSize);
        Add(command, "@PageSize", SqlDbType.Int, pageSize);
    }

    [HttpGet("summary/actions")]
    public async Task<IActionResult> SummaryActions(CancellationToken token)
    {
        if (!Scope(out _, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, SummaryReportMenuCode, "VIEW", token)) return Forbid();
        return Ok(new
        {
            menuCode = SummaryReportMenuCode,
            caption = await Caption(connection, SummaryReportMenuCode, token),
            screenType = 3,
            view = true,
        });
    }

    [HttpGet("summary")]
    public async Task<IActionResult> Summary(
        [FromQuery] DateOnly? fromWorkDate,
        [FromQuery] DateOnly? toWorkDate,
        [FromQuery] string? employee,
        [FromQuery] long? branchId,
        [FromQuery] long? divisionOrgUnitId,
        [FromQuery] long? departmentOrgUnitId,
        [FromQuery] int page = 1,
        [FromQuery] int pageSize = 30,
        CancellationToken token = default)
    {
        if (!Scope(out var companyId, out var userId)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, SummaryReportMenuCode, "VIEW", token)) return Forbid();

        var from = fromWorkDate ?? ThailandToday().AddDays(-30);
        var to = toWorkDate ?? ThailandToday();
        if (page < 1 || pageSize is < 1 or > 100)
            return BadRequest(new { message = "Invalid pagination" });
        if (from > to)
            return BadRequest(new { message = "วันที่เริ่มต้นต้องไม่เกินวันที่สิ้นสุด" });

        const string sql = """
SELECT E.EmployeeID,E.EmployeeCode,E.FullName,
       COUNT_BIG(1) WorkDayCount,
       SUM(CASE WHEN R.StatusCode='COMPLETE' THEN 1 ELSE 0 END) CompleteDayCount,
       SUM(CASE WHEN R.StatusCode='UNRESOLVED' THEN 1 ELSE 0 END) UnresolvedDayCount,
       SUM(CASE WHEN R.StatusCode='LEAVE' THEN 1 ELSE 0 END) LeaveDayCount,
       SUM(CASE WHEN R.StatusCode='LEAVE_PARTIAL' THEN 1 ELSE 0 END) PartialLeaveDayCount,
       SUM(R.ScheduledWorkMinutes) ScheduledWorkMinutes,
       SUM(R.ActualWorkMinutes) ActualWorkMinutes,
       SUM(R.LateMinutes) LateMinutes,
       SUM(R.EarlyMinutes) EarlyMinutes,
       COUNT_BIG(1) OVER() TotalCount
FROM dbo.TDTMAttendanceResult R
JOIN dbo.TDADEmployee E ON E.EmployeeID=R.EmployeeID AND E.CompanyID=R.CompanyID
JOIN dbo.VWTMEffectivePeriodAssignment A ON A.CompanyID=R.CompanyID AND A.EmployeeID=R.EmployeeID
  AND A.EffectiveFrom<=R.WorkDate AND(A.EffectiveTo IS NULL OR A.EffectiveTo>=R.WorkDate)
JOIN dbo.TDTMAttendancePeriod P ON P.CompanyID=R.CompanyID AND P.AttendancePeriodSchemeID=A.AttendancePeriodSchemeID
  AND R.WorkDate BETWEEN P.PeriodStartDate AND P.PeriodEndDate AND P.PeriodStatusCode='FINALIZED'
WHERE R.CompanyID=@CompanyID AND R.IsCurrent=1
  AND R.WorkDate BETWEEN @FromWorkDate AND @ToWorkDate
  AND (@Employee IS NULL OR E.EmployeeCode LIKE N'%'+@Employee+'%' OR E.FullName LIKE N'%'+@Employee+'%')
  AND (@BranchID IS NULL OR E.BranchID=@BranchID)
  AND (@DivisionOrgUnitID IS NULL OR E.DivisionOrgUnitID=@DivisionOrgUnitID)
  AND (@DepartmentOrgUnitID IS NULL OR E.DepartmentOrgUnitID=@DepartmentOrgUnitID)
  AND
  (
    EXISTS(SELECT 1 FROM dbo.TDADUser U WHERE U.CompanyID=@CompanyID AND U.UserID=@UserID AND U.IsActive=1 AND U.IsCompanyAdmin=1)
    OR EXISTS
    (
      SELECT 1 FROM dbo.TDTMEmployeeDataScopeGrant G
      WHERE G.CompanyID=@CompanyID AND G.IsActive=1
        AND G.EffectiveFrom<=@BusinessNow AND(G.EffectiveTo IS NULL OR G.EffectiveTo>@BusinessNow)
        AND(G.UserID=@UserID OR G.RoleGroupID IN
          (SELECT ERG.RoleGroupID FROM dbo.TDADUserEmployee UE
           JOIN dbo.TDADEmployeeRoleGroup ERG ON ERG.EmployeeID=UE.EmployeeID AND ERG.IsActive=1
             AND ERG.EffectiveFrom<=@BusinessDate AND(ERG.EffectiveTo IS NULL OR ERG.EffectiveTo>=@BusinessDate)
           WHERE UE.CompanyID=@CompanyID AND UE.UserID=@UserID AND UE.IsActive=1))
        AND(G.ScopeTypeCode='ALL'
          OR(G.ScopeTypeCode='SELF' AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE WHERE UE.CompanyID=@CompanyID AND UE.UserID=@UserID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1))
          OR(G.ScopeTypeCode='DIVISION' AND G.ScopeReferenceID=E.DivisionOrgUnitID)
          OR(G.ScopeTypeCode='DEPARTMENT' AND G.ScopeReferenceID=E.DepartmentOrgUnitID))
    )
  )
GROUP BY E.EmployeeID,E.EmployeeCode,E.FullName
ORDER BY E.EmployeeCode,E.EmployeeID
OFFSET @Offset ROWS FETCH NEXT @Take ROWS ONLY;
""";
        await using var command = new SqlCommand(sql, connection);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(command, "@UserID", SqlDbType.BigInt, userId);
        Add(command, "@FromWorkDate", SqlDbType.Date, from.ToDateTime(TimeOnly.MinValue));
        Add(command, "@ToWorkDate", SqlDbType.Date, to.ToDateTime(TimeOnly.MinValue));
        Add(command, "@Employee", SqlDbType.NVarChar, Clean(employee), 150);
        Add(command, "@BranchID", SqlDbType.BigInt, branchId);
        Add(command, "@DivisionOrgUnitID", SqlDbType.BigInt, divisionOrgUnitId);
        Add(command, "@DepartmentOrgUnitID", SqlDbType.BigInt, departmentOrgUnitId);
        Add(command, "@BusinessNow", SqlDbType.DateTime2, ThailandNow());
        Add(command, "@BusinessDate", SqlDbType.Date, ThailandToday().ToDateTime(TimeOnly.MinValue));
        Add(command, "@Offset", SqlDbType.Int, (page - 1) * pageSize);
        Add(command, "@Take", SqlDbType.Int, pageSize);
        await using var reader = await command.ExecuteReaderAsync(token);
        var items = new List<object>();
        long total = 0;
        while (await reader.ReadAsync(token))
        {
            total = reader.GetInt64(12);
            items.Add(new
            {
                employeeId = reader.GetInt64(0),
                employeeCode = reader.GetString(1),
                fullName = reader.GetString(2),
                workDayCount = reader.GetInt64(3),
                completeDayCount = reader.GetInt32(4),
                unresolvedDayCount = reader.GetInt32(5),
                leaveDayCount = reader.GetInt32(6),
                partialLeaveDayCount = reader.GetInt32(7),
                scheduledWorkMinutes = reader.GetInt32(8),
                actualWorkMinutes = reader.GetInt32(9),
                lateMinutes = reader.GetInt32(10),
                earlyMinutes = reader.GetInt32(11),
            });
        }
        return Ok(new { total, page, pageSize, items });
    }

    [HttpGet("summary/organization-units")]
    public async Task<IActionResult> SummaryOrganizationUnits(CancellationToken token)
    {
        if (!Scope(out var companyId, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, SummaryReportMenuCode, "VIEW", token)) return Forbid();
        await using var command = new SqlCommand("""
SELECT OrgUnitID,UnitType,UnitCode,NameTH
FROM dbo.TDADOrganizationUnit
WHERE CompanyID=@CompanyID AND IsActive=1 AND UnitType IN('DIV','DEP')
ORDER BY UnitType,UnitCode,OrgUnitID;
""", connection);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        await using var reader = await command.ExecuteReaderAsync(token);
        var items = new List<object>();
        while (await reader.ReadAsync(token))
            items.Add(new { orgUnitId = reader.GetInt64(0), unitType = reader.GetString(1), unitCode = reader.GetString(2), name = reader.GetString(3) });
        return Ok(new { items });
    }

    [HttpGet("summary/branches")]
    public async Task<IActionResult> SummaryBranches(CancellationToken token)
    {
        if (!Scope(out var companyId, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, SummaryReportMenuCode, "VIEW", token)) return Forbid();
        await using var command = new SqlCommand("""
SELECT BranchID,BranchCode,BranchNameTH
FROM dbo.TDADBranch
WHERE CompanyID=@CompanyID AND IsActive=1
ORDER BY BranchCode,BranchID;
""", connection);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        await using var reader = await command.ExecuteReaderAsync(token);
        var items = new List<object>();
        while (await reader.ReadAsync(token))
            items.Add(new { branchId = reader.GetInt64(0), branchCode = reader.GetString(1), branchName = reader.GetString(2) });
        return Ok(new { items });
    }

    private async Task<bool> CanExportAttendance(SqlConnection connection, CancellationToken token, string menu = RawEventsMenuCode)
    {
        using var cmd = new SqlCommand("SELECT AllowExport FROM dbo.TDADMainMenu WHERE MenuCode=@Menu AND IsActive=1", connection);
        Add(cmd, "@Menu", SqlDbType.NVarChar, menu, 20);
        return await cmd.ExecuteScalarAsync(token) is true && await Can(connection, menu, "EXPORT", token);
    }

    [HttpGet("events/payroll-profiles")]
    public Task<IActionResult> EventPayrollProfiles(CancellationToken token) => ProfilesForScreen(RawEventsMenuCode,"events",token);

    [HttpGet("results/payroll-profiles")]
    public Task<IActionResult> ResultPayrollProfiles(CancellationToken token) => ProfilesForScreen(DailyResultsMenuCode,"daily",token);

    private async Task<IActionResult> ProfilesForScreen(string menu,string source,CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, menu, "VIEW", token) || !await CanExportAttendance(c, token,menu)) return Forbid();
        await using var q = new SqlCommand("""
            SELECT PayrollExportProfileID, ProfileName FROM dbo.TDTMPayrollExportProfile
            WHERE CompanyID=@C AND IsActive=1 AND FormatCode IN ('TEXT','EXCEL')
              AND JSON_VALUE(CASE WHEN ISJSON(ColumnMapJson)=1 THEN ColumnMapJson END,'$.source')=@Source
            ORDER BY ProfileName, PayrollExportProfileID
            """, c);
        Add(q,"@Source",SqlDbType.VarChar,source,10);
        Add(q,"@C",SqlDbType.BigInt,company);
        await using var r = await q.ExecuteReaderAsync(token);
        var items = new List<object>();
        while(await r.ReadAsync(token)) items.Add(new { id=r.GetInt64(0), name=r.GetString(1) });
        return Ok(new { items });
    }

    [HttpGet("events/actions")]
    public async Task<IActionResult> EventActions(CancellationToken token)
    {
        if (!Scope(out var companyId, out var userId)) return Forbid();
        await using var connection = await Open(token);
        var canView = await Can(connection, RawEventsMenuCode, "VIEW", token);
        if (!canView) return Forbid();
        return Ok(new
        {
            menuCode = RawEventsMenuCode,
            caption = await Caption(connection, RawEventsMenuCode, token),
            screenType = 3,
            view = true,
            export = await CanExportAttendance(connection, token),
            companyId, userId,
        });
    }

    [HttpGet("events")]
    public async Task<IActionResult> Events(
        [FromQuery] DateTime? fromDateTime,
        [FromQuery] DateTime? toDateTime,
        [FromQuery] string? employee,
        [FromQuery] string? deviceCode,
        [FromQuery] string? sourceCode,
        [FromQuery] int page = 1,
        [FromQuery] int pageSize = 30,
        CancellationToken token = default,
        [FromQuery] string? employeeIds = null,
        [FromQuery] string? divisionIds = null,
        [FromQuery] string? departmentIds = null,
        [FromQuery] string? groupIds = null,
        [FromQuery] string view = "detail",
        [FromQuery] string? sort = null,
        [FromQuery] bool forExport = false, [FromQuery] long? payrollProfileId = null,
        [FromQuery] string? patternIds = null, [FromQuery] string? periodRanges = null, [FromQuery] bool pendingOnly = false, [FromQuery] bool correctionOnly = false)
    {
        if (!Scope(out var companyId, out var userId)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, RawEventsMenuCode, "VIEW", token)) return Forbid();

        if (payrollProfileId.HasValue && (!forExport || view != "detail")) return BadRequest();
        if (forExport && !await CanExportAttendance(connection, token)) return Forbid();

        var canDeleteCorrection = await Can(connection, "26001", "DELETE", token);
        var businessToday = ThailandToday();
        var from = DateTime.SpecifyKind(
            fromDateTime ?? businessToday.ToDateTime(TimeOnly.MinValue),
            DateTimeKind.Unspecified);
        var to = DateTime.SpecifyKind(
            toDateTime ?? businessToday.AddDays(1).ToDateTime(TimeOnly.MinValue).AddTicks(-1),
            DateTimeKind.Unspecified);
        if (from > to) return BadRequest(new { message = "วันเวลาเริ่มต้นต้องไม่เกินวันเวลาสิ้นสุด" });
        if (page < 1) page = 1;
        pageSize = Math.Clamp(pageSize, 1, 30);

        if (forExport) { page = 1; pageSize = int.MaxValue; }

        if (view is not ("detail" or "daily" or "firstLast")) return BadRequest();
        var grouped = view != "detail";
        if (!string.IsNullOrWhiteSpace(periodRanges))
        {
            try
            {
                var ranges = System.Text.Json.JsonSerializer.Deserialize<EventPeriod[]>(periodRanges,
                    new System.Text.Json.JsonSerializerOptions { PropertyNameCaseInsensitive = true });
                if (ranges is not { Length: > 0 } || ranges.Any(r => r is null || r.PatternId <= 0 || r.Start == default || r.End < r.Start))
                    return BadRequest(new { message = "ช่วงวันที่ที่เลือกไม่ถูกต้อง" });
            }
            catch (System.Text.Json.JsonException) { return BadRequest(new { message = "ช่วงวันที่ที่เลือกไม่ถูกต้อง" }); }
        }
        var sortColumns = grouped
            ? new Dictionary<string, string> { ["date"]="WorkDate", ["pattern"]="PatternName", ["group"]="GroupName", ["division"]="DivisionName", ["department"]="DepartmentName", ["code"]="EmployeeCode", ["name"]="FullName", ["times"]="PunchTimes", ["first"]="FirstTime", ["last"]="LastTime", ["count"]="PunchCount" }
            : new Dictionary<string, string> { ["event"]="A.EventDateTime", ["pattern"]="COALESCE(WP.PatternName,RP.PatternName)", ["group"]="WG.GroupName", ["division"]="DV.NameTH", ["department"]="DP.NameTH", ["code"]="E.EmployeeCode", ["name"]="E.FullName", ["imported"]="A.CreateDate" };
        var orderTerms = new List<string>();
        var seenSorts = new HashSet<string>(StringComparer.Ordinal);
        if (!string.IsNullOrWhiteSpace(sort))
        {
            foreach (var term in sort.Split(','))
            {
                var parts = term.Split(':');
                if (parts.Length != 2 || !sortColumns.TryGetValue(parts[0], out var column) ||
                    (parts[1] != "asc" && parts[1] != "desc") || !seenSorts.Add(parts[0]) ||
                    (parts[0] == "times" && view != "daily") ||
                    ((parts[0] == "first" || parts[0] == "last") && view != "firstLast"))
                    return BadRequest(new { message = "การเรียงข้อมูลไม่ถูกต้อง" });
                orderTerms.Add(column + (parts[1] == "asc" ? " ASC" : " DESC"));
            }
        }
        var ordering = orderTerms.Count == 0
            ? (grouped ? "WorkDate ASC,EmployeeCode,EmployeeID" : "A.EventDateTime DESC,A.AttendanceEventID DESC")
            : string.Join(",", orderTerms) + (grouped
                ? (seenSorts.Contains("date") ? ",EmployeeID" : ",WorkDate,EmployeeID")
                : ",A.AttendanceEventID");

        var datePredicate = "A.EventDateTime>=@FromDateTime AND A.EventDateTime<=@ToDateTime";
        var where = $"""
WHERE A.CompanyID=@CompanyID
  AND {datePredicate}
  {(pendingOnly && !grouped ? "AND A.CorrectionStatus='PENDING'" : "")}
  {(correctionOnly && !grouped ? "AND A.SourceCode='TIME_CORRECTION'" : "")}
  {(grouped || payrollProfileId.HasValue ? "AND A.IsEffective=1" : "")}
  AND (@Employee IS NULL OR E.EmployeeCode LIKE N'%'+@Employee+'%' OR E.FullName LIKE N'%'+@Employee+'%')
  AND (@DeviceCode IS NULL OR A.DeviceCode=@DeviceCode)
  AND (@SourceCode IS NULL OR A.SourceCode=@SourceCode)
  AND (@EmployeeIds IS NULL OR E.EmployeeID IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@EmployeeIds,',')))
  AND (@DivisionIds IS NULL OR E.DivisionOrgUnitID IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@DivisionIds,',')))
  AND (@DepartmentIds IS NULL OR E.DepartmentOrgUnitID IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@DepartmentIds,',')))
  AND ((@PatternIds IS NULL AND @PeriodRanges IS NULL) OR EXISTS (
    SELECT 1 FROM (VALUES(RP.RotationPatternID),(WP.RotationPatternID)) Patterns(PatternID)
    WHERE Patterns.PatternID IS NOT NULL
      AND (@PatternIds IS NULL OR Patterns.PatternID IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@PatternIds,',')))
      AND (@PeriodRanges IS NULL OR EXISTS(SELECT 1 FROM OPENJSON(@PeriodRanges)
        WITH(PatternId bigint '$.patternId', StartDate date '$.start', EndDate date '$.end') PR
        WHERE PR.PatternId=Patterns.PatternID AND CONVERT(date,A.EventDateTime) BETWEEN PR.StartDate AND PR.EndDate))
  ))
  AND (@GroupIds IS NULL OR (SELECT TOP(1) GA.WorkScheduleGroupID
      FROM dbo.TDTMWorkScheduleGroupAssignment GA
      WHERE GA.CompanyID=E.CompanyID AND GA.EmployeeID=E.EmployeeID AND GA.IsActive=1
        AND GA.EffectiveFrom<=CONVERT(date,A.EventDateTime)
        AND (GA.EffectiveTo IS NULL OR GA.EffectiveTo>=CONVERT(date,A.EventDateTime))
      ORDER BY GA.EffectiveFrom DESC,GA.WorkScheduleGroupAssignmentID DESC)
      IN (SELECT TRY_CONVERT(bigint,value) FROM STRING_SPLIT(@GroupIds,',')))
  AND
  (
    EXISTS(SELECT 1 FROM dbo.TDADUser U WHERE U.CompanyID=@CompanyID AND U.UserID=@UserID AND U.IsActive=1 AND U.IsCompanyAdmin=1)
    OR {ProxyRuleStore.ResponsibleEmployeeSql("E.EmployeeID","@CompanyID","@UserID")}
    OR EXISTS
    (
      SELECT 1
      FROM dbo.TDTMEmployeeDataScopeGrant G
      WHERE G.CompanyID=@CompanyID AND G.IsActive=1
        AND G.EffectiveFrom<=@BusinessNow AND (G.EffectiveTo IS NULL OR G.EffectiveTo>@BusinessNow)
        AND
        (
          G.UserID=@UserID
          OR G.RoleGroupID IN
          (
            SELECT ERG.RoleGroupID
            FROM dbo.TDADUserEmployee UE
            JOIN dbo.TDADEmployeeRoleGroup ERG ON ERG.EmployeeID=UE.EmployeeID AND ERG.IsActive=1
              AND ERG.EffectiveFrom<=@BusinessDate AND (ERG.EffectiveTo IS NULL OR ERG.EffectiveTo>=@BusinessDate)
            WHERE UE.CompanyID=@CompanyID AND UE.UserID=@UserID AND UE.IsActive=1
          )
        )
        AND
        (
          G.ScopeTypeCode='ALL'
          OR (G.ScopeTypeCode='SELF' AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE WHERE UE.CompanyID=@CompanyID AND UE.UserID=@UserID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1))
          OR (G.ScopeTypeCode='DIVISION' AND G.ScopeReferenceID=E.DivisionOrgUnitID)
          OR (G.ScopeTypeCode='DEPARTMENT' AND G.ScopeReferenceID=E.DepartmentOrgUnitID)
        )
    )
  )
""";
        const string joins = """
FROM dbo.VWTMAttendanceEventStatus A
JOIN dbo.TDADEmployee E ON E.CompanyID=A.CompanyID AND E.EmployeeID=A.EmployeeID
LEFT JOIN dbo.TDADOrganizationUnit DV ON DV.CompanyID=E.CompanyID AND DV.OrgUnitID=E.DivisionOrgUnitID
LEFT JOIN dbo.TDADOrganizationUnit DP ON DP.CompanyID=E.CompanyID AND DP.OrgUnitID=E.DepartmentOrgUnitID
""";
        const string groupLookup = """
OUTER APPLY (
 SELECT TOP(1) G.GroupName,G.WorkScheduleGroupID FROM dbo.TDTMWorkScheduleGroupAssignment GA
 JOIN dbo.TDTMWorkScheduleGroup G ON G.CompanyID=GA.CompanyID AND G.WorkScheduleGroupID=GA.WorkScheduleGroupID
 WHERE GA.CompanyID=E.CompanyID AND GA.EmployeeID=E.EmployeeID AND GA.IsActive=1
   AND GA.EffectiveFrom<=@WORKDATE@
   AND (GA.EffectiveTo IS NULL OR GA.EffectiveTo>=@WORKDATE@)
 ORDER BY GA.EffectiveFrom DESC,GA.WorkScheduleGroupAssignmentID DESC
) WG
OUTER APPLY (
 SELECT TOP(1) P.RotationPatternID,P.PatternName FROM (
   SELECT RotationPatternID,CompanyID,WorkScheduleGroupID,EffectiveFrom,EffectiveTo,0 Priority FROM dbo.TDTMGroupShiftRotation WHERE IsActive=1
   UNION ALL
   SELECT RotationPatternID,CompanyID,WorkScheduleGroupID,PeriodStart,PeriodEnd,1 FROM dbo.TDTMPeriodGroupShift
 ) R JOIN dbo.TDTMRotationPattern P ON P.CompanyID=R.CompanyID AND P.RotationPatternID=R.RotationPatternID AND P.IsActive=1
 WHERE R.CompanyID=E.CompanyID AND R.WorkScheduleGroupID=WG.WorkScheduleGroupID AND R.EffectiveFrom<=@WORKDATE@
   AND (R.EffectiveTo IS NULL OR R.EffectiveTo>=@WORKDATE@)
 ORDER BY R.Priority DESC,R.EffectiveFrom DESC,R.RotationPatternID DESC
) RP
OUTER APPLY (
 SELECT TOP(1) P.RotationPatternID,P.PatternName FROM dbo.VWTMEffectivePeriodAssignment PA
 JOIN dbo.TDTMAttendancePeriodScheme S ON S.CompanyID=PA.CompanyID AND S.AttendancePeriodSchemeID=PA.AttendancePeriodSchemeID
 JOIN dbo.TDTMRotationPattern P ON P.CompanyID=S.CompanyID AND P.RuleCode='WEEKLY' AND P.IsActive=1
   AND S.SchemeCode=CONCAT('WEEKLY-',P.RotationPatternID)
 WHERE PA.CompanyID=E.CompanyID AND PA.EmployeeID=E.EmployeeID AND PA.EffectiveFrom<=@WORKDATE@
   AND (PA.EffectiveTo IS NULL OR PA.EffectiveTo>=@WORKDATE@)
 ORDER BY PA.EffectiveFrom DESC,P.RotationPatternID DESC
) WP
""";
        var detailGroupLookup = groupLookup.Replace("@WORKDATE@", "CONVERT(date,A.EventDateTime)");
        var dailyGroupLookup = groupLookup.Replace("@WORKDATE@", "CONVERT(date,A.EventDateTime)");
        var detailSql = $"""
SELECT COUNT_BIG(*) {joins} {detailGroupLookup} {where};
SELECT A.AttendanceEventID,A.EventDateTime,A.DeviceCode,E.EmployeeCode,E.FullName,A.SourceCode,A.SourceEventID,A.CreateDate,E.NickName,
       WG.GroupName,DV.NameTH,DP.NameTH,COALESCE(WP.PatternName,RP.PatternName),A.CorrectionStatus,
       COALESCE(NULLIF(U.DisplayName,N''),U.Username),C.RequestRemark,AR.ReasonName,E.EmployeeID,CR.RequestID,CONVERT(varchar(32),CR.RowVersion,2),CR.ActorUserID,C.WorkDate
{joins}
LEFT JOIN dbo.TDTMTimeCorrectionDetail CD ON A.SourceCode='TIME_CORRECTION' AND CD.CompanyID=A.CompanyID
  AND A.SourceEventID=CONCAT(N'TIME_CORRECTION:',CD.RequestID,N':',CD.TimeCorrectionDetailID)
LEFT JOIN dbo.TDTMRequest CR ON CR.CompanyID=CD.CompanyID AND CR.RequestID=CD.RequestID
LEFT JOIN dbo.TDADUser U ON U.CompanyID=CR.CompanyID AND U.UserID=CR.ActorUserID
LEFT JOIN dbo.TDTMTimeCorrectionRequest C ON C.RequestID=CR.RequestID AND C.CompanyID=CR.CompanyID
LEFT JOIN dbo.TDTMTimeAdjustmentReason AR ON AR.CompanyID=C.CompanyID AND AR.TimeAdjustmentReasonID=C.TimeAdjustmentReasonID
{detailGroupLookup}
{where}
ORDER BY {ordering}
OFFSET @Offset ROWS FETCH NEXT @PageSize ROWS ONLY;
""";
        // Display punches on their actual calendar date, independent of calculated shifts.
        var timeList = view == "daily"
            ? "STRING_AGG(CONVERT(varchar(max),EventDateTime,126), ',') WITHIN GROUP (ORDER BY EventDateTime,AttendanceEventID)"
            : "CAST(NULL AS varchar(max))";
        var dailySql = $"""
;WITH Assigned AS (
 SELECT A.EmployeeID,A.AttendanceEventID,A.EventDateTime,E.EmployeeCode,E.FullName,E.NickName,
        DV.NameTH DivisionName,DP.NameTH DepartmentName,WG.GroupName,COALESCE(WP.PatternName,RP.PatternName) PatternName,
        CONVERT(date,A.EventDateTime) WorkDate
 {joins}
 {dailyGroupLookup}
 {where}
)
SELECT EmployeeID,WorkDate,MAX(EmployeeCode) EmployeeCode,MAX(FullName) FullName,MAX(NickName) NickName,
       MAX(DivisionName) DivisionName,MAX(DepartmentName) DepartmentName,MAX(GroupName) GroupName,MAX(PatternName) PatternName,
       MIN(EventDateTime) FirstTime,CASE WHEN COUNT_BIG(*)>1 THEN MAX(EventDateTime) END LastTime,COUNT_BIG(*) PunchCount,{timeList} PunchTimes
INTO #EmployeeDays FROM Assigned
WHERE WorkDate BETWEEN CONVERT(date,@FromDateTime) AND CONVERT(date,@ToDateTime)
GROUP BY EmployeeID,WorkDate;
SELECT COUNT_BIG(*) FROM #EmployeeDays;
SELECT WorkDate,EmployeeCode,FullName,NickName,DivisionName,DepartmentName,GroupName,FirstTime,LastTime,PunchCount,PunchTimes,PatternName,EmployeeID
FROM #EmployeeDays ORDER BY {ordering} OFFSET @Offset ROWS FETCH NEXT @PageSize ROWS ONLY;
""";
        await using var command = new SqlCommand(grouped ? dailySql : detailSql, connection);
        BindEventFilters(command, companyId, userId, from, to, employee, deviceCode, sourceCode, page, pageSize);
        BindEventMultiFilters(command,employeeIds,divisionIds,departmentIds,groupIds);
        Add(command,"@PatternIds",SqlDbType.NVarChar,Clean(patternIds),-1);
        Add(command,"@PeriodRanges",SqlDbType.NVarChar,Clean(periodRanges),-1);
        await using var reader = await command.ExecuteReaderAsync(token);
        await reader.ReadAsync(token);
        var total = reader.GetInt64(0);
        await reader.NextResultAsync(token);
        var punches = new List<(string Employee,string Device,string Name,DateTime Time)>();
        var items = new List<object>();
        while (await reader.ReadAsync(token))
        {
            if (payrollProfileId.HasValue) { punches.Add((reader.GetString(3),reader.GetString(2),reader.GetString(4),reader.GetDateTime(1))); continue; }
            string? OptionalText(int index) => reader.IsDBNull(index) ? null : reader.GetString(index);
            if (grouped)
            {
                items.Add(new {
                    workDate = reader.GetDateTime(0), employeeCode = reader.GetString(1), fullName = reader.GetString(2),
                    nickName = OptionalText(3), divisionName = OptionalText(4), departmentName = OptionalText(5),
                    groupName = OptionalText(6), firstTime = reader.GetDateTime(7), lastTime = reader.IsDBNull(8) ? (DateTime?)null : reader.GetDateTime(8),
                    punchCount = reader.GetInt64(9), punchTimes = OptionalText(10)?.Split(','), patternName=OptionalText(11), employeeId=reader.GetInt64(12)
                });
                continue;
            }
            items.Add(new
            {
                attendanceEventId = reader.GetInt64(0),
                eventDateTime = reader.GetDateTime(1),
                deviceCode = reader.GetString(2),
                employeeCode = reader.GetString(3),
                fullName = reader.GetString(4),
                sourceCode = reader.GetString(5),
                sourceEventId = reader.GetString(6),
                importedDateTime = reader.GetDateTime(7),
                nickName = reader.IsDBNull(8) ? null : reader.GetString(8),
                groupName = OptionalText(9), divisionName = OptionalText(10), departmentName = OptionalText(11), patternName=OptionalText(12), correctionStatus=OptionalText(13), recordedBy=OptionalText(14), correctionRemark=OptionalText(15), correctionReason=OptionalText(16), employeeId=reader.GetInt64(17), correctionRequestId=reader.IsDBNull(18)?(long?)null:reader.GetInt64(18), correctionRowVersion=OptionalText(19), canDeleteCorrection=!reader.IsDBNull(20) && reader.GetInt64(20)==userId && canDeleteCorrection, correctionWorkDate=reader.IsDBNull(21)?(DateTime?)null:reader.GetDateTime(21),
            });
        }
        await reader.CloseAsync();
        if (payrollProfileId is long id) {
            var file = await PayrollExportsController.EventFile(connection, companyId, id, punches, token);
            if (file is null) return BadRequest(new { message="กรุณาเลือกรูปแบบส่งออกเวลาที่ลงจริงที่เปิดใช้งาน" });
            return Ok(file);
        }
        if (forExport) return Ok(new { items });
        var scopeStart = where.IndexOf("EXISTS(SELECT 1 FROM dbo.TDADUser U", StringComparison.Ordinal);
        if (scopeStart < 0) throw new InvalidOperationException("ไม่สามารถตรวจสอบขอบเขตข้อมูลพนักงาน");
        var lookupScope = " AND ( " + where[scopeStart..];
        await using var lookup = new SqlCommand($"""
            SELECT DISTINCT E.EmployeeID,E.EmployeeCode,E.FullName,E.NickName,
                   E.DivisionOrgUnitID,DV.NameTH,E.DepartmentOrgUnitID,DP.NameTH,WG.WorkScheduleGroupID,WG.GroupName
            FROM dbo.TDADEmployee E
            LEFT JOIN dbo.TDADOrganizationUnit DV ON DV.CompanyID=E.CompanyID AND DV.OrgUnitID=E.DivisionOrgUnitID
            LEFT JOIN dbo.TDADOrganizationUnit DP ON DP.CompanyID=E.CompanyID AND DP.OrgUnitID=E.DepartmentOrgUnitID
            LEFT JOIN dbo.TDTMWorkScheduleGroupAssignment AG
              ON AG.CompanyID=E.CompanyID AND AG.EmployeeID=E.EmployeeID AND AG.IsActive=1
              AND AG.EffectiveFrom<=CONVERT(date,@ToDateTime)
              AND (AG.EffectiveTo IS NULL OR AG.EffectiveTo>=CONVERT(date,@FromDateTime))
            LEFT JOIN dbo.TDTMWorkScheduleGroup WG ON WG.CompanyID=E.CompanyID AND WG.WorkScheduleGroupID=AG.WorkScheduleGroupID
            WHERE E.CompanyID=@CompanyID
            {lookupScope}
            ORDER BY E.EmployeeCode
            """,connection);
        BindEventFilters(lookup,companyId,userId,from,to,null,null,null,1,30);
        BindEventMultiFilters(lookup,null,null,null,null);
        var employees = new List<object>();
        var divisions = new Dictionary<long,string>();
        var departments = new Dictionary<long,string>();
        var groups = new Dictionary<long,string>();
        var employeeSeen = new HashSet<long>();
        await using (var r = await lookup.ExecuteReaderAsync(token))
            while (await r.ReadAsync(token))
            {
                if (employeeSeen.Add(r.GetInt64(0))) employees.Add(new { id=r.GetInt64(0),code=r.GetString(1),name=r.GetString(2),nickName=r.IsDBNull(3)?null:r.GetString(3) });
                if (!r.IsDBNull(4) && !r.IsDBNull(5)) divisions[r.GetInt64(4)] = r.GetString(5);
                if (!r.IsDBNull(6) && !r.IsDBNull(7)) departments[r.GetInt64(6)] = r.GetString(7);
                if (!r.IsDBNull(8) && !r.IsDBNull(9)) groups[r.GetInt64(8)] = r.GetString(9);
            }
        return Ok(new { total, page, pageSize, items, employees,
            divisions=divisions.Select(x=>new { id=x.Key,name=x.Value }),
            departments=departments.Select(x=>new { id=x.Key,name=x.Value }),
            groups=groups.Select(x=>new { id=x.Key,name=x.Value }) });
    }

    private static void BindEventMultiFilters(SqlCommand command, string? employees, string? divisions, string? departments, string? groups)
    {
        Add(command,"@EmployeeIds",SqlDbType.VarChar,Clean(employees),-1);
        Add(command,"@DivisionIds",SqlDbType.VarChar,Clean(divisions),-1);
        Add(command,"@DepartmentIds",SqlDbType.VarChar,Clean(departments),-1);
        Add(command,"@GroupIds",SqlDbType.VarChar,Clean(groups),-1);
    }

    private static void BindEventFilters(SqlCommand command, long companyId, long userId,
        DateTime from, DateTime to, string? employee, string? deviceCode, string? sourceCode,
        int page, int pageSize)
    {
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        Add(command, "@UserID", SqlDbType.BigInt, userId);
        Add(command, "@FromDateTime", SqlDbType.DateTime2, from);
        Add(command, "@ToDateTime", SqlDbType.DateTime2, to);
        Add(command, "@Employee", SqlDbType.NVarChar, Clean(employee), 150);
        Add(command, "@DeviceCode", SqlDbType.NVarChar, Clean(deviceCode), 100);
        Add(command, "@SourceCode", SqlDbType.VarChar, Clean(sourceCode)?.ToUpperInvariant(), 50);
        Add(command, "@BusinessNow", SqlDbType.DateTime2, ThailandNow());
        Add(command, "@BusinessDate", SqlDbType.Date, ThailandToday().ToDateTime(TimeOnly.MinValue));
        Add(command, "@Offset", SqlDbType.Int, (page - 1) * pageSize);
        Add(command, "@PageSize", SqlDbType.Int, pageSize);
    }
    private async Task<long?> Batch(SqlConnection c,SqlTransaction tx,long company,string key,CancellationToken t){await using var q=new SqlCommand("SELECT AttendanceImportBatchID FROM dbo.TDTMAttendanceImportBatch WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND IdempotencyKey=@K",c,tx);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@K",SqlDbType.NVarChar,key,100);var x=await q.ExecuteScalarAsync(t);return x is null?null:Convert.ToInt64(x);}
    private static async Task<long?> EmployeeForDevice(SqlConnection c,SqlTransaction tx,long company,string device,DateTime at,CancellationToken t){await using var q=new SqlCommand("SELECT TOP(1) EmployeeID FROM dbo.TDTMAttendanceDeviceCodeAssignment WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND DeviceCode=@D AND EffectiveFromDateTime<=@T AND(EffectiveToDateTime IS NULL OR EffectiveToDateTime>@T) ORDER BY EffectiveFromDateTime DESC",c,tx);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@D",SqlDbType.NVarChar,device,100);Add(q,"@T",SqlDbType.DateTime2,at);var x=await q.ExecuteScalarAsync(t);return x is null?null:Convert.ToInt64(x);}
    private static async Task<long> InsertBatch(SqlConnection c,SqlTransaction tx,long company,ImportRequest x,long user,int accepted,int skipped,CancellationToken t){await using var q=new SqlCommand("INSERT dbo.TDTMAttendanceImportBatch(CompanyID,SourceCode,IdempotencyKey,EventCount,AcceptedCount,SkippedCount,CreateBy) OUTPUT INSERTED.AttendanceImportBatchID VALUES(@C,@S,@K,@N,@A,@X,@U)",c,tx);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@S",SqlDbType.VarChar,x.SourceCode.Trim().ToUpperInvariant(),50);Add(q,"@K",SqlDbType.NVarChar,x.IdempotencyKey.Trim(),100);Add(q,"@N",SqlDbType.Int,x.Events.Count);Add(q,"@A",SqlDbType.Int,accepted);Add(q,"@X",SqlDbType.Int,skipped);Add(q,"@U",SqlDbType.BigInt,user);return Convert.ToInt64(await q.ExecuteScalarAsync(t));}
    private static async Task UpdateBatch(SqlConnection c,SqlTransaction tx,long id,int accepted,int skipped,CancellationToken t){await using var q=new SqlCommand("UPDATE dbo.TDTMAttendanceImportBatch SET AcceptedCount=@A,SkippedCount=@S WHERE AttendanceImportBatchID=@I",c,tx);Add(q,"@A",SqlDbType.Int,accepted);Add(q,"@S",SqlDbType.Int,skipped);Add(q,"@I",SqlDbType.BigInt,id);await q.ExecuteNonQueryAsync(t);}
    private static async Task<bool> Exists(SqlConnection c,SqlTransaction tx,long company,byte[] fingerprint,CancellationToken t){await using var q=new SqlCommand("SELECT COUNT_BIG(1) FROM dbo.TDTMAttendanceEvent WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND EventFingerprint=@F",c,tx);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@F",SqlDbType.VarBinary,fingerprint,32);return Convert.ToInt64(await q.ExecuteScalarAsync(t))>0;}
    private static async Task InsertEvent(SqlConnection c,SqlTransaction tx,long batch,long company,long user,(EventRequest Event,string Source,string Device,byte[] Payload,byte[] Fingerprint,long Employee) x,CancellationToken t){await using var q=new SqlCommand("INSERT dbo.TDTMAttendanceEvent(AttendanceImportBatchID,CompanyID,EmployeeID,SourceCode,SourceEventID,DeviceCode,EventDateTime,PayloadHash,EventFingerprint,CreateBy)VALUES(@B,@C,@E,@S,@I,@D,@T,@P,@F,@U)",c,tx);Add(q,"@B",SqlDbType.BigInt,batch);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@E",SqlDbType.BigInt,x.Employee);Add(q,"@S",SqlDbType.VarChar,x.Source,50);Add(q,"@I",SqlDbType.NVarChar,x.Event.SourceEventId.Trim(),150);Add(q,"@D",SqlDbType.NVarChar,x.Device,100);Add(q,"@T",SqlDbType.DateTime2,DateTime.SpecifyKind(x.Event.EventDateTime,DateTimeKind.Unspecified));Add(q,"@P",SqlDbType.VarBinary,x.Payload,32);Add(q,"@F",SqlDbType.VarBinary,x.Fingerprint,32);Add(q,"@U",SqlDbType.BigInt,user);await q.ExecuteNonQueryAsync(t);}
    private async Task<bool> Can(SqlConnection c, string action, CancellationToken t) =>
        await Can(c, MenuCode, action, t);

    private async Task<bool> Can(SqlConnection c, string menuCode, string action, CancellationToken t) =>
        await CompanyMenuAccess.IsAllowedAsync(c, User, menuCode, action, t);

    private async Task<SqlConnection> Open(CancellationToken t)
    {
        var c = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await c.OpenAsync(t);
        return c;
    }

    private bool Scope(out long company, out long user)
    {
        company = 0;
        user = 0;
        return string.Equals(User.FindFirstValue("user_type"), "COMPANY_USER", StringComparison.OrdinalIgnoreCase) &&
               long.TryParse(User.FindFirstValue("company_id"), out company) &&
               long.TryParse(User.FindFirstValue("user_id"), out user) && company > 0 && user > 0;
    }

    private static async Task<string> Caption(SqlConnection connection, string menuCode, CancellationToken token)
    {
        await using var command = new SqlCommand(
            "SELECT TOP(1) MenuName FROM dbo.TDADMainMenu WHERE MenuCode=@MenuCode", connection);
        Add(command, "@MenuCode", SqlDbType.Char, menuCode, 5);
        return Convert.ToString(await command.ExecuteScalarAsync(token)) ?? menuCode;
    }

    private static DateTime ThailandNow() => TimeZoneInfo.ConvertTimeFromUtc(
        DateTime.UtcNow, TimeZoneInfo.FindSystemTimeZoneById("Asia/Bangkok"));

    private static DateOnly ThailandToday() => DateOnly.FromDateTime(ThailandNow());

    private static string? Clean(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();

    private static byte[] Hash(string x) => SHA256.HashData(Encoding.UTF8.GetBytes(x));

    private static void Add(SqlCommand q, string n, SqlDbType t, object? v, int s = 0)
    {
        var p = s == 0 ? q.Parameters.Add(n, t) : q.Parameters.Add(n, t, s);
        p.Value = v ?? DBNull.Value;
    }
}
