using System.Data;
using Laoo.Shared.Contracts;
using LaooApi.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

public sealed partial class TravelClaimController
{
    public sealed record ConfirmPersonalApproval(IReadOnlyList<long> EmployeeIds, string? RouteKey=null);
    private sealed record Recipient(long EmployeeId, string Name, int Step, string? Position=null, string? Condition=null, string? PositionName=null);

    [HttpPost("{id:long}/withdraw-approval")]
    public async Task<IActionResult> WithdrawApproval(long id, CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Allowed(db, "EDIT", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        var owner = await ClaimOwner(db, tx, id, true, token);
        if (owner is null) return NotFound();
        if (owner != UserId || !await RowAllowed(db, tx, UserId, "EDIT", token)) return Forbid();
        var special = await LockSpecialIfAvailableAsync(db, tx, id, token);
        if (special is not null)
            await SpecialApprovalInstanceStore.CloseAsync(db, tx, CompanyId, "66001", id, special, "WITHDRAWN", token);
        await using var q = new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelClaim WHERE CompanyID=@company AND Id=@id AND ApprovalStatus='PENDING')
 THROW 54232,N'Approval is not pending.',1;
DELETE dbo.TDSTTravelApprovalStageCandidate WHERE CompanyID=@company AND ClaimID=@id; DELETE dbo.TDSTTravelApprovalStagePosition WHERE CompanyID=@company AND ClaimID=@id; DELETE dbo.TDSTTravelApprovalStage WHERE CompanyID=@company AND ClaimID=@id; DELETE FROM dbo.TDSTTravelApprovalStep WHERE CompanyID=@company AND ClaimID=@id;
UPDATE dbo.TDSTTravelClaim SET ApprovalStatus='DRAFT',SubmittedBy=NULL,UpdatedAt=SYSUTCDATETIME(),UpdatedBy=@user WHERE CompanyID=@company AND Id=@id;
INSERT dbo.TDSTTravelApprovalHistory(CompanyID,ClaimID,EventCode,ActorUserID) VALUES(@company,@id,N'WITHDRAWN',@user);
""", db, tx);
        q.Parameters.AddWithValue("@company", CompanyId);q.Parameters.AddWithValue("@user", UserId);q.Parameters.AddWithValue("@id", id);
        try { await q.ExecuteNonQueryAsync(token);await tx.CommitAsync(token);return Ok(new { status="DRAFT" }); }
        catch (SqlException ex) when(ex.Number==54232) { return Conflict(new {message="รายการไม่ได้อยู่ระหว่างรออนุมัติ"}); }
    }

    // Only the first undecided step belongs in an approver's queue.
    private const string InboxFrom = """
        FROM dbo.TDSTTravelClaim C
        CROSS APPLY (SELECT TOP(1) S.StepNo,S.PositionCode,S.ApproverEmployeeID
          FROM dbo.VTravelCurrentApprover S
          JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=S.CompanyID AND UE.EmployeeID=S.ApproverEmployeeID AND UE.IsActive=1
          JOIN dbo.TDADEmployee E ON E.CompanyID=S.CompanyID AND E.EmployeeID=S.ApproverEmployeeID AND E.IsActive=1
          WHERE S.CompanyID=C.CompanyID AND S.ClaimID=C.Id AND UE.UserID=@user
          ORDER BY S.PositionCode,S.ApproverEmployeeID) NextStep
        WHERE C.CompanyID=@company AND C.ApprovalStatus='PENDING' AND C.UserID<>@user
        """;

    [HttpGet("approval-inbox")]
    public async Task<IActionResult> ApprovalInbox(CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Allowed(db, "VIEW", token)) return Forbid();
        if (!await CompanyApprovalAvailability.IsEnabledAsync(db, null, CompanyId, "66001", token, includeDisabledMenu: true))
            return Ok(Array.Empty<object>());
        await using var cmd = new SqlCommand("""
SELECT C.Id,C.ClaimNo,C.Purpose,C.TotalAmount,NextStep.StepNo,C.Origin,C.Destination,C.WorkPlace,C.StartDate,C.EndDate,C.UserID,
 COALESCE((SELECT TOP(1) E.FullName FROM dbo.TDADUserEmployee UE
 JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1
 WHERE UE.CompanyID=C.CompanyID AND UE.UserID=C.UserID AND UE.IsActive=1 ORDER BY E.EmployeeID),N''),
 (SELECT TOP(1) H.EventAt FROM dbo.TDSTTravelApprovalHistory H WHERE H.CompanyID=C.CompanyID AND H.ClaimID=C.Id AND H.EventCode=N'SUBMITTED' ORDER BY H.HistoryID DESC),
 COALESCE((SELECT TOP(1) D.NameTH FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID LEFT JOIN dbo.TDADOrganizationUnit D ON D.CompanyID=E.CompanyID AND D.OrgUnitID=E.DepartmentOrgUnitID WHERE UE.CompanyID=C.CompanyID AND UE.UserID=C.UserID AND UE.IsActive=1 ORDER BY E.EmployeeID),N''),
 COALESCE((SELECT TOP(1) E.NickName FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID WHERE UE.CompanyID=C.CompanyID AND UE.UserID=C.UserID AND UE.IsActive=1 ORDER BY E.EmployeeID),N''),
 COALESCE((SELECT TOP(1) EmployeeNameDisplay FROM dbo.TDSTCompanySetUp WHERE CompanyID=C.CompanyID AND OwnerType='C' AND IsActive=1),N'FULL'),C.CreatedAt,
 COALESCE((SELECT AllowReturn FROM dbo.TDSTMenuApprovalSwitch WHERE CompanyID=C.CompanyID AND MenuCode=N'66001'),CAST(0 AS bit)),
 COALESCE((SELECT AllowCancel FROM dbo.TDSTMenuApprovalSwitch WHERE CompanyID=C.CompanyID AND MenuCode=N'66001'),CAST(0 AS bit)),
 COALESCE((SELECT AllowHold FROM dbo.TDSTMenuApprovalSwitch WHERE CompanyID=C.CompanyID AND MenuCode=N'66001'),CAST(0 AS bit)),
 COALESCE((SELECT ReturnRestartMode FROM dbo.TDSTMenuApprovalSwitch WHERE CompanyID=C.CompanyID AND MenuCode=N'66001'),'RESTART')
""" + " " + InboxFrom + " ORDER BY C.Id", db);
        cmd.Parameters.AddWithValue("@company", CompanyId);
        cmd.Parameters.AddWithValue("@user", UserId);
        var items = new List<object>();
        await using var reader = await cmd.ExecuteReaderAsync(token);
        while (await reader.ReadAsync(token))
            items.Add(new { id = reader.GetInt64(0), number = reader.GetString(1), purpose = reader.GetString(2),
                total = reader.GetDecimal(3), step = reader.GetInt32(4),
                origin=reader.GetString(5), destination=reader.GetString(6), workPlace=reader.GetString(7),
                start=reader.GetDateTime(8), end=reader.GetDateTime(9), ownerId=reader.GetInt64(10),
                ownerName=reader.GetString(15)=="NICK" && !string.IsNullOrWhiteSpace(reader.GetString(14)) ? reader.GetString(14) : reader.GetString(15)=="BOTH" && !string.IsNullOrWhiteSpace(reader.GetString(14)) ? $"{reader.GetString(11)} ({reader.GetString(14)})" : reader.GetString(11),
                ownerFullName=reader.GetString(11), ownerNickname=reader.GetString(14), submittedAt=reader.IsDBNull(12)?(DateTime?)null:DateTime.SpecifyKind(reader.GetDateTime(12),DateTimeKind.Utc), department=reader.GetString(13), createdAt=DateTime.SpecifyKind(reader.GetDateTime(16),DateTimeKind.Utc),allowReturn=reader.GetBoolean(17),allowCancel=reader.GetBoolean(18),allowHold=reader.GetBoolean(19),returnRestartMode=reader.GetString(20) });
        return Ok(items);
    }

    [HttpGet("my-pending-approvals")]
    public async Task<IActionResult> MyPendingApprovals(CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Allowed(db, "VIEW", token)) return Forbid();
        var ownerCanEdit=await Allowed(db,"EDIT",token) && await RowAllowed(db,null,UserId,"EDIT",token);
        await using var cmd = new SqlCommand("""
SELECT C.Id,C.ClaimNo,C.ClaimDate,C.CreatedAt,C.TotalAmount,
 (SELECT TOP(1) H.EventAt FROM dbo.TDSTTravelApprovalHistory H WHERE H.CompanyID=C.CompanyID AND H.ClaimID=C.Id AND H.EventCode=N'SUBMITTED' ORDER BY H.HistoryID DESC),
 NextStep.StepNo,COALESCE(NextStep.Names,N''),
 COALESCE((SELECT TOP(1) OE.FullName FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee OE ON OE.CompanyID=UE.CompanyID AND OE.EmployeeID=UE.EmployeeID WHERE UE.CompanyID=C.CompanyID AND UE.UserID=C.UserID AND UE.IsActive=1 ORDER BY OE.EmployeeID),N''),
 COALESCE((SELECT TOP(1) D.NameTH FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee OE ON OE.CompanyID=UE.CompanyID AND OE.EmployeeID=UE.EmployeeID LEFT JOIN dbo.TDADOrganizationUnit D ON D.CompanyID=OE.CompanyID AND D.OrgUnitID=OE.DepartmentOrgUnitID WHERE UE.CompanyID=C.CompanyID AND UE.UserID=C.UserID AND UE.IsActive=1 ORDER BY OE.EmployeeID),N''),
 C.ApprovalStatus,H.HistoryID,H.Reason,H.EventAt,COALESCE(Actor.FullName,U.Username,N''),CASE WHEN H.ActorUserID<>C.UserID THEN 1 ELSE 0 END
FROM dbo.TDSTTravelClaim C
OUTER APPLY (SELECT MIN(X.StepNo) StepNo,STRING_AGG(CONVERT(nvarchar(max),X.FullName),N', ') Names FROM
 (SELECT DISTINCT S.StepNo,E.EmployeeID,E.FullName FROM dbo.VTravelCurrentApprover S
 JOIN dbo.TDADEmployee E ON E.CompanyID=S.CompanyID AND E.EmployeeID=S.ApproverEmployeeID AND E.IsActive=1
 WHERE S.CompanyID=C.CompanyID AND S.ClaimID=C.Id) X) NextStep
OUTER APPLY (SELECT TOP(1) X.HistoryID,X.ActorUserID,X.Reason,X.EventAt FROM dbo.TDSTTravelApprovalHistory X WHERE X.CompanyID=C.CompanyID AND X.ClaimID=C.Id AND X.EventCode=CASE C.ApprovalStatus WHEN 'RETURNED' THEN 'RETURN' WHEN 'CANCELLED' THEN 'CANCEL' WHEN 'HOLD' THEN 'HOLD' END ORDER BY X.HistoryID DESC) H
LEFT JOIN dbo.TDADUser U ON U.CompanyID=C.CompanyID AND U.UserID=H.ActorUserID
OUTER APPLY (SELECT TOP(1) A.FullName FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee A ON A.CompanyID=UE.CompanyID AND A.EmployeeID=UE.EmployeeID WHERE UE.CompanyID=C.CompanyID AND UE.UserID=H.ActorUserID ORDER BY UE.IsActive DESC,A.EmployeeID) Actor
WHERE C.CompanyID=@company AND C.UserID=@user AND (C.ApprovalStatus='PENDING' OR (C.ApprovalStatus='RETURNED' AND H.HistoryID IS NOT NULL) OR (C.ApprovalStatus IN ('CANCELLED','HOLD') AND H.HistoryID IS NOT NULL AND (C.ApprovalStatus='HOLD' OR H.ActorUserID<>C.UserID) AND NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalAcknowledgement A WHERE A.CompanyID=C.CompanyID AND A.UserID=@user AND A.HistoryID=H.HistoryID)))
ORDER BY C.Id DESC
""",db);
        cmd.Parameters.AddWithValue("@company",CompanyId); cmd.Parameters.AddWithValue("@user",UserId);
        var items=new List<object>(); await using var r=await cmd.ExecuteReaderAsync(token);
        while(await r.ReadAsync(token)) items.Add(new { id=r.GetInt64(0), number=r.GetString(1), date=r.GetDateTime(2), createdAt=DateTime.SpecifyKind(r.GetDateTime(3),DateTimeKind.Utc), total=r.GetDecimal(4), submittedAt=r.IsDBNull(5)?(DateTime?)null:DateTime.SpecifyKind(r.GetDateTime(5),DateTimeKind.Utc), step=r.IsDBNull(6)?(int?)null:r.GetInt32(6), approverName=r.GetString(7), ownerName=r.GetString(8), department=r.GetString(9), status=r.GetString(10), historyId=r.IsDBNull(11)?(long?)null:r.GetInt64(11), reason=r.IsDBNull(12)?null:r.GetString(12), actionAt=r.IsDBNull(13)?(DateTime?)null:DateTime.SpecifyKind(r.GetDateTime(13),DateTimeKind.Utc), actionBy=r.GetString(14),canResume=ownerCanEdit && r.GetString(10)=="HOLD",canAcknowledge=r.GetInt32(15)==1 });
        await r.CloseAsync();
        await using var waiting = new SqlCommand("""
SELECT C.Id,C.ClaimNo,C.CreatedAt FROM dbo.TDSTTravelClaim C
JOIN dbo.TDSTDocumentWork W ON W.CompanyID=C.CompanyID AND W.MenuCode='66001' AND W.DocumentID=C.Id
WHERE C.CompanyID=@company AND C.UserID=@user AND C.ApprovalStatus='APPROVED'
AND EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationPostApprovalEvent E WHERE E.CompanyID=C.CompanyID AND E.MenuCode='66001' AND E.EventCode='ACKNOWLEDGED')
AND NOT EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationPostApprovalEvent E WHERE E.CompanyID=C.CompanyID AND E.MenuCode='66001' AND E.EventCode='REQUESTER_CLOSE')
AND JSON_VALUE(W.StateJson,'$.Status')='COMPLETED'
AND NOT EXISTS(SELECT 1 FROM OPENJSON(W.StateJson,'$.Done') J WHERE J.value='ACKNOWLEDGED')
ORDER BY C.Id DESC
""", db);
        waiting.Parameters.AddWithValue("@company",CompanyId);waiting.Parameters.AddWithValue("@user",UserId);
        await using var pending=await waiting.ExecuteReaderAsync(token);
        while(await pending.ReadAsync(token)) items.Add(new { id=pending.GetInt64(0),number=pending.GetString(1),createdAt=DateTime.SpecifyKind(pending.GetDateTime(2),DateTimeKind.Utc),status="WAITING_ACKNOWLEDGEMENT" });
        return Ok(items);
    }

    [HttpPost("{id:long}/acknowledge-approval-event/{historyId:long}")]
    public async Task<IActionResult> AcknowledgeApprovalEvent(long id,long historyId,CancellationToken token)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,token);
        if(CompanyId<=0 || UserId<=0 || !await Allowed(db,"VIEW",token)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,token);
        await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelClaim C WITH(UPDLOCK,HOLDLOCK) JOIN dbo.TDSTTravelApprovalHistory H ON H.CompanyID=C.CompanyID AND H.ClaimID=C.Id AND H.HistoryID=@history AND H.ActorUserID<>C.UserID AND H.EventCode=CASE C.ApprovalStatus WHEN 'CANCELLED' THEN 'CANCEL' WHEN 'HOLD' THEN 'HOLD' END WHERE C.CompanyID=@company AND C.Id=@id AND C.UserID=@user AND H.HistoryID=(SELECT MAX(X.HistoryID) FROM dbo.TDSTTravelApprovalHistory X WHERE X.CompanyID=C.CompanyID AND X.ClaimID=C.Id AND X.EventCode=H.EventCode)) THROW 54531,N'Event is unavailable',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalAcknowledgement WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND UserID=@user AND HistoryID=@history)
 INSERT dbo.TDSTTravelApprovalAcknowledgement(CompanyID,UserID,HistoryID) VALUES(@company,@user,@history);
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@user",UserId);q.Parameters.AddWithValue("@id",id);q.Parameters.AddWithValue("@history",historyId);
        try {await q.ExecuteNonQueryAsync(token);await tx.CommitAsync(token);return Ok(new {acknowledged=true});}
        catch(SqlException ex) when(ex.Number==54531){return NotFound();}
    }

    public sealed record ApprovalDecision(int Step, bool Approve, string? Reason, string? PositionCode=null);

    [HttpPost("{id:long}/approval-decision")]
    public async Task<IActionResult> Decide(long id, ApprovalDecision decision, CancellationToken token)
    {
        var reason = decision.Reason?.Trim();
        if (!decision.Approve && (string.IsNullOrEmpty(reason) || reason.Length > 500))
            return BadRequest(new { message = "กรุณาระบุเหตุผลไม่เกิน 500 ตัวอักษร" });
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Allowed(db, "VIEW", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        if (!await CompanyApprovalAvailability.IsEnabledAsync(db, tx, CompanyId, "66001", token, includeDisabledMenu: true)) return Forbid();
        if (await ClaimOwner(db, tx, id, true, token) is null) return NotFound();
        await using var cmd = new SqlCommand("SELECT NextStep.StepNo " + InboxFrom + " AND C.Id=@id", db, tx);
        cmd.Parameters.AddWithValue("@company", CompanyId);
        cmd.Parameters.AddWithValue("@user", UserId);
        cmd.Parameters.AddWithValue("@id", id);
        if (!Equals(await cmd.ExecuteScalarAsync(token), decision.Step))
            return Conflict(new { message = "รายการนี้ไม่ได้รอการพิจารณาของคุณแล้ว" });
        cmd.CommandText = """
            SELECT DISTINCT V.PositionCode,V.ApproverEmployeeID FROM dbo.VTravelCurrentApprover V
            JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=V.CompanyID AND UE.EmployeeID=V.ApproverEmployeeID AND UE.IsActive=1
            JOIN dbo.TDADEmployee E ON E.CompanyID=V.CompanyID AND E.EmployeeID=V.ApproverEmployeeID AND E.IsActive=1
            WHERE V.CompanyID=@company AND V.ClaimID=@id AND UE.UserID=@user AND (V.PositionCode=@position OR V.PositionCode IS NULL AND @position IS NULL)
            ORDER BY V.ApproverEmployeeID
            """;
        cmd.Parameters.Add("@position", SqlDbType.NVarChar,20).Value=(object?)decision.PositionCode ?? DBNull.Value;
        string? position;
        long employeeId;
        await using (var candidate = await cmd.ExecuteReaderAsync(token))
        {
            if (!await candidate.ReadAsync(token)) return Conflict();
            position = candidate.IsDBNull(0) ? null : candidate.GetString(0);
            employeeId = candidate.GetInt64(1);
        }
        var notifyNext = decision.Approve;
        var pendingStage = false;
        if (position is not null)
        {
            var result = await TravelApprovalStageStore.DecideAsync(db, tx, CompanyId, id,
                decision.Step, position, employeeId, UserId, decision.Approve, token);
            pendingStage = !result.AllComplete;
            notifyNext = decision.Approve && result.StageComplete && pendingStage;
            var special = await LockSpecialIfAvailableAsync(db, tx, id, token);
            if (special is not null)
            {
                try
                {
                    if (!decision.Approve)
                        await SpecialApprovalInstanceStore.CloseAsync(db, tx, CompanyId, "66001", id, special, "REJECTED", token);
                    else if (result.StageComplete && decision.Step == special.SegmentEndStep)
                    {
                        await SpecialApprovalInstanceStore.AdvanceAsync(db, tx, CompanyId, "66001", id, special, decision.Step, employeeId, token);
                        if (special.SegmentIndex + 1 < special.Definition.Segments.Count)
                        {
                            var next = special with { SegmentIndex = special.SegmentIndex + 1, SegmentEndStep = 0, FinalApproverEmployeeId = employeeId };
                            var owner = await ClaimOwner(db, tx, id, true, token) ?? throw new InvalidOperationException("ไม่พบเจ้าของเอกสาร");
                            var stages = await ResolveSpecialSegmentAsync(db, tx, id, owner, next, decision.Step + 1, token);
                            await TravelApprovalStageStore.AppendAsync(db, tx, CompanyId, id, stages, token);
                            await SpecialApprovalInstanceStore.SetSegmentEndAsync(db, tx, CompanyId, "66001", id, next, stages[^1].Number, token);
                            await using var submission = new SqlCommand("SELECT TOP(1) SubmissionID FROM dbo.TDSTTravelApprovalSubmission WHERE CompanyID=@company AND ClaimID=@id ORDER BY SubmissionID DESC", db, tx);
                            submission.Parameters.AddWithValue("@company", CompanyId); submission.Parameters.AddWithValue("@id", id);
                            var submissionId = await submission.ExecuteScalarAsync(token);
                            if (submissionId is null or DBNull) throw new InvalidOperationException("ไม่พบประวัติการส่งอนุมัติ");
                            await TravelApprovalStageStore.ArchiveResolvedAsync(db, tx, CompanyId, id, Convert.ToInt64(submissionId), stages, token);
                            pendingStage = true;
                            notifyNext = true;
                        }
                    }
                }
                catch (InvalidOperationException ex) { return Conflict(new { message = ex.Message }); }
            }
        }
        cmd.Parameters.AddWithValue("@pendingStage", pendingStage);
        cmd.CommandText = """
            UPDATE dbo.TDSTTravelApprovalStep SET Decision=@decision,DecidedAt=SYSUTCDATETIME(),DecidedBy=@user,Reason=@reason
            WHERE CompanyID=@company AND ClaimID=@id AND StepNo=@step AND Decision IS NULL;
            UPDATE dbo.TDSTTravelClaim SET ApprovalStatus=CASE WHEN @decision='REJECTED' THEN 'REJECTED'
              WHEN @pendingStage=1 OR EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalStep WHERE CompanyID=@company AND ClaimID=@id AND Decision IS NULL)
              THEN 'PENDING' ELSE 'APPROVED' END,UpdatedAt=SYSUTCDATETIME(),UpdatedBy=@user WHERE CompanyID=@company AND Id=@id;
            INSERT dbo.TDSTTravelApprovalHistory(CompanyID,ClaimID,EventCode,ActorUserID,StepNo,Reason)
              VALUES(@company,@id,@decision,@user,@step,@reason);
            """;
        cmd.Parameters.AddWithValue("@step", decision.Step);
        cmd.Parameters.AddWithValue("@decision", decision.Approve ? "APPROVED" : "REJECTED");
        cmd.Parameters.Add("@reason", SqlDbType.NVarChar, 500).Value = decision.Approve ? DBNull.Value : reason!;
        await cmd.ExecuteNonQueryAsync(token);
        if (notifyNext)
            await TravelApprovalNotification.EnqueueAsync(db, tx, CompanyId, id, UserId, token);
        await using (var completed = new SqlCommand("SELECT ApprovalStatus FROM dbo.TDSTTravelClaim WHERE CompanyID=@company AND Id=@id", db, tx))
        {
            completed.Parameters.AddWithValue("@company", CompanyId); completed.Parameters.AddWithValue("@id", id);
            if (Convert.ToString(await completed.ExecuteScalarAsync(token)) == "APPROVED")
                await PostApprovalWorkflow.BeginAsync(db, tx, CompanyId, "66001", id, UserId, null, token);
        }
        await tx.CommitAsync(token);
        return Ok(new { saved = true });
    }

    [HttpGet("{id:long}/personal-approval")]
    public Task<IActionResult> ReviewPersonalApproval(long id, CancellationToken token) =>
        PersonalApproval(id, null, token);

    [HttpPost("{id:long}/personal-approval")]
    public Task<IActionResult> SubmitPersonalApproval(long id, ConfirmPersonalApproval confirmation, CancellationToken token) =>
        PersonalApproval(id, confirmation, token);

    private async Task<IActionResult> PersonalApproval(long id, ConfirmPersonalApproval? confirmation, CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Allowed(db, "VIEW", token) || !await Allowed(db, "EDIT", token))
            return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        var owner = await ClaimOwner(db, tx, id, true, token);
        if (owner is null) return NotFound();
        if (!await CanSubmitForOwner(db, tx, owner.Value, token)) return Forbid();
        if (!await IsDraft(db, tx, id, token)) return Conflict(new { message = "เอกสารนี้พ้นสถานะฉบับร่างแล้ว" });
        if (!await CompanyApprovalAvailability.IsEnabledAsync(db, tx, CompanyId, "66001", token))
            return Conflict(new { message = "ปิดการอนุมัติสำหรับใบเบิกค่าเดินทาง" });
        await using var pattern = new SqlCommand("""
            SELECT C.PatternCode,C.PatternType,C.LevelsUp,COALESCE(C.LevelOrderMethod,O.OrderMethod,'SEQUENCE') FROM dbo.TDSTMenuApprovalAssignment A
            JOIN dbo.TDSTApprovalPatternCatalog C ON C.CompanyID=A.CompanyID AND C.PatternCode=A.PatternCode
            LEFT JOIN dbo.TDSTCompanyApprovalLevelOrder O ON O.CompanyID=A.CompanyID
            WHERE A.CompanyID=@company AND A.MenuCode='66001'
            """, db, tx);
        pattern.Parameters.AddWithValue("@company", CompanyId);
        string? type;
        string patternCode;
        string order;
        int levelsUp;
        await using (var r = await pattern.ExecuteReaderAsync(token))
        {
            if (!await r.ReadAsync(token)) return Conflict(new { message = "ยังไม่ได้กำหนดรูปแบบการอนุมัติของเอกสาร" });
            patternCode = r.GetString(0);
            type = r.IsDBNull(1) ? null : r.GetString(1);
            levelsUp = r.IsDBNull(2) ? 0 : r.GetInt32(2);
            order = r.GetString(3);
        }
        int? resumeStep=null;
        await using(var resume=new SqlCommand("SELECT TOP(1) H.StepNo FROM dbo.TDSTTravelClaim C JOIN dbo.TDSTTravelApprovalHistory H ON H.CompanyID=C.CompanyID AND H.ClaimID=C.Id WHERE C.CompanyID=@company AND C.Id=@id AND C.ApprovalStatus='RETURNED' AND H.EventCode='RETURN' AND H.ReturnRestartMode='CONTINUE' AND H.HistoryID=(SELECT MAX(X.HistoryID) FROM dbo.TDSTTravelApprovalHistory X WHERE X.CompanyID=C.CompanyID AND X.ClaimID=C.Id AND X.EventCode='RETURN')",db,tx)) {
            resume.Parameters.AddWithValue("@company",CompanyId);resume.Parameters.AddWithValue("@id",id);
            var value=await resume.ExecuteScalarAsync(token);if(value is not null and not DBNull)resumeStep=Convert.ToInt32(value);
        }
        IReadOnlyList<long>? ids=null;
        IReadOnlyList<ApprovalPositionResolver.Stage>? positionStages=null;
        IReadOnlyList<SpecialApprovalPlan.Segment>? specialSegments=null;
        if (resumeStep is > 1)
        {
            try { positionStages = await TravelApprovalStageStore.ReadRemainingAsync(db, tx, CompanyId, id, resumeStep.Value, token); }
            catch (InvalidOperationException ex) { return Conflict(new { message = ex.Message }); }
            if (positionStages.Count > 0)
                ids = positionStages.SelectMany(s => s.Positions).SelectMany(p => p.Employees).ToArray();
            else positionStages = null;
        }
        if(resumeStep is > 1 && positionStages is null) {
            var retained=new List<long>();
            await using var stepsQuery=new SqlCommand("""
SELECT S.StepNo,S.ApproverEmployeeID,S.Decision,
 CASE WHEN E.IsActive=1 AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1 WHERE UE.CompanyID=S.CompanyID AND UE.EmployeeID=S.ApproverEmployeeID AND UE.IsActive=1) THEN 1 ELSE 0 END
FROM dbo.TDSTTravelApprovalStep S LEFT JOIN dbo.TDADEmployee E ON E.CompanyID=S.CompanyID AND E.EmployeeID=S.ApproverEmployeeID
WHERE S.CompanyID=@company AND S.ClaimID=@id ORDER BY S.StepNo
""",db,tx);
            stepsQuery.Parameters.AddWithValue("@company",CompanyId);stepsQuery.Parameters.AddWithValue("@id",id);
            await using var sr=await stepsQuery.ExecuteReaderAsync(token);var found=false;var expectedStep=1;
            while(await sr.ReadAsync(token)) {
                var n=sr.GetInt32(0);
                if(n!=expectedStep++)return Conflict(new {message="ลำดับอนุมัติเดิมไม่ครบ กรุณาติดต่อผู้ดูแลระบบ"});
                if(n<resumeStep && (sr.IsDBNull(2) || sr.GetString(2)!="APPROVED"))return Conflict(new {message="ลำดับอนุมัติเดิมไม่ครบ กรุณาตรวจสอบการตั้งค่า"});
                if(n>=resumeStep) { if(sr.GetInt32(3)!=1)return Conflict(new {message="ผู้อนุมัติเดิมไม่พร้อมใช้งาน กรุณาติดต่อผู้ดูแลระบบ"});if(n==resumeStep)found=true;retained.Add(sr.GetInt64(1)); }
            }
            if(!found)return Conflict(new {message="ไม่พบลำดับที่ตีกลับ กรุณาติดต่อผู้ดูแลระบบ"});
            ids=retained;
        } else if (positionStages is null) {
        try { ids = await PersonalApprovalResolver.ReadAsync(db, tx, CompanyId, owner.Value, "66001", token); }
        catch (InvalidOperationException) { return Conflict(new { message = "กรุณาตรวจลำดับผู้อนุมัติเฉพาะบุคคล" }); }
        if (ids is null && type == "LEVEL")
        {
            try { ids = await ResolveLevelApprovers(db, tx, owner.Value, levelsUp, order, token); }
            catch (InvalidOperationException ex) { return Conflict(new { message = ex.Message }); }
        }
        if (ids is null && type is ("POSITION" or "SPECIFIC"))
        {
            try
            {
                var resolved = await ApprovalPositionResolver.ResolveAsync(db, tx, CompanyId, owner.Value, patternCode, token);
                ids = resolved.SelectMany(stage => stage.Positions).SelectMany(p => p.Employees).ToArray();
                positionStages = resolved;
            }
            catch (InvalidOperationException ex) { return Conflict(new { message = ex.Message }); }
        }
        if (ids is null && type == "SPECIAL")
        {
            try
            {
                specialSegments = await SpecialApprovalConfigurationStore.ReadAsync(db, tx, CompanyId, patternCode, token);
                var preview = new SpecialApprovalInstanceStore.Instance(0, 0, 0, null,
                    new SpecialApprovalSnapshot.Snapshot(1, specialSegments, order));
                positionStages = await ResolveSpecialSegmentAsync(db, tx, id, owner.Value, preview, 1, token);
                ids = positionStages.SelectMany(s => s.Positions).SelectMany(p => p.Employees).ToArray();
            }
            catch (InvalidOperationException ex) { return Conflict(new { message = ex.Message }); }
        }
        }
        if (ids is null && type == "MANUAL" && resumeStep is not > 1)
        {
            if (confirmation is null)
            {
                var options = await ManualApprovalOptions(db, tx, owner.Value, token);
                await tx.CommitAsync(token);
                return Ok(options);
            }
            if (!await ValidateManualApprovers(db, tx, owner.Value, confirmation.EmployeeIds, token))
                return Conflict(new { message = "กรุณาเลือกผู้อนุมัติที่ยังใช้งานได้ โดยไม่ซ้ำกัน" });
            ids = confirmation.EmployeeIds;
        }
        if (ids is null) return Conflict(new { message = "ไม่พบลำดับผู้อนุมัติสำหรับรูปแบบนี้ กรุณาตรวจสอบการตั้งค่า" });
        var slots = positionStages?.SelectMany(s => s.Positions.SelectMany(p =>
            p.Employees.Select(employee => (Step:s.Number, Position:p.Code, Condition:s.Condition, Employee:employee)))).ToArray();
        var routeKey = positionStages is null ? null : Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(
            System.Text.Json.JsonSerializer.SerializeToUtf8Bytes(new { positionStages, specialSegments, order })));
        if (confirmation is null)
        {
            var recipients = new List<Recipient>();
            await using var names = new SqlCommand("""
SELECT E.FullName,COALESCE(M.Name,N'')
FROM dbo.TDADEmployee E
LEFT JOIN dbo.TDSTMaster M ON M.OwnerType=N'C' AND ISNULL(M.OwnerPartnerID,0)=0
 AND M.OwnerCompanyID=E.CompanyID AND M.MasterGroupCode=N'008' AND M.MasterCode=E.PositionCode
WHERE E.CompanyID=@company AND E.EmployeeID=@employee
""", db, tx);
            names.Parameters.AddWithValue("@company", CompanyId);
            var employee = names.Parameters.Add("@employee", SqlDbType.BigInt);
            for(var index=0;index<ids.Count;index++)
            {
                var employeeId=ids[index];
                employee.Value = employeeId;
                await using var reader = await names.ExecuteReaderAsync(token);
                if (!await reader.ReadAsync(token)) return Conflict(new { message = "ไม่พบข้อมูลผู้อนุมัติ กรุณาตรวจสอบอีกครั้ง" });
                recipients.Add(new(employeeId, reader.GetString(0), slots?[index].Step ?? (resumeStep ?? 1)+index, slots?[index].Position, slots?[index].Condition, reader.GetString(1)));
            }
            var futureSegments = new List<object>();
            if (specialSegments is not null)
            {
                for (var segmentIndex = 1; segmentIndex < specialSegments.Count; segmentIndex++)
                {
                    var segment = specialSegments[segmentIndex];
                    var labels = new List<string>();
                    if (segment.Type == SpecialApprovalPlan.Kind.Employee)
                    {
                        foreach (var employeeId in segment.Employees)
                        {
                            employee.Value = employeeId;
                            await using var reader = await names.ExecuteReaderAsync(token);
                            labels.Add(await reader.ReadAsync(token) ? reader.GetString(0) : "ไม่พบข้อมูลพนักงาน");
                        }
                    }
                    else if (segment.Type == SpecialApprovalPlan.Kind.Position)
                    {
                        await using var positionName = new SqlCommand("SELECT TOP(1) Name FROM dbo.TDSTMaster WHERE OwnerType=N'C' AND ISNULL(OwnerPartnerID,0)=0 AND OwnerCompanyID=@company AND MasterGroupCode=N'008' AND MasterCode=@code", db, tx);
                        positionName.Parameters.AddWithValue("@company", CompanyId);
                        var code = positionName.Parameters.Add("@code", SqlDbType.NVarChar, 20);
                        foreach (var position in segment.Positions)
                        {
                            code.Value = position;
                            labels.Add(Convert.ToString(await positionName.ExecuteScalarAsync(token)) ?? position);
                        }
                    }
                    else labels.Add($"ตามผู้บังคับบัญชาขึ้นไป {segment.LevelsUp} ระดับ จากผู้อนุมัติคนสุดท้ายของขั้นก่อนหน้า");
                    futureSegments.Add(new { segment = segmentIndex + 1, type = segment.Type.ToString(), condition = segment.Condition, labels });
                }
            }
            await tx.CommitAsync(token);
            return Ok(new { recipients, routeKey, futureSegments });
        }
        if (confirmation.EmployeeIds is null || !ids.SequenceEqual(confirmation.EmployeeIds) || routeKey != confirmation.RouteKey)
            return Conflict(new { message = "ลำดับผู้อนุมัติมีการเปลี่ยนแปลง กรุณาตรวจสอบอีกครั้ง" });
        if(resumeStep is not > 1) {
        await using(var clear=new SqlCommand("DELETE dbo.TDSTTravelApprovalStageCandidate WHERE CompanyID=@company AND ClaimID=@id; DELETE dbo.TDSTTravelApprovalStagePosition WHERE CompanyID=@company AND ClaimID=@id; DELETE dbo.TDSTTravelApprovalStage WHERE CompanyID=@company AND ClaimID=@id; DELETE dbo.TDSTTravelApprovalStep WHERE CompanyID=@company AND ClaimID=@id",db,tx)) {
            clear.Parameters.AddWithValue("@company",CompanyId);clear.Parameters.AddWithValue("@id",id);await clear.ExecuteNonQueryAsync(token);
        }
        if (positionStages is not null)
        {
            await TravelApprovalStageStore.ReplaceAsync(db, tx, CompanyId, id, positionStages, token);
            if (specialSegments is not null)
            {
                await SpecialApprovalInstanceStore.CreateAsync(db, tx, CompanyId, "66001", id, UserId, specialSegments, order, token);
                var specialInstance = await SpecialApprovalInstanceStore.LockActiveAsync(db, tx, CompanyId, "66001", id, token)
                    ?? throw new InvalidOperationException("ไม่พบสายอนุมัติที่สร้างไว้");
                await SpecialApprovalInstanceStore.SetSegmentEndAsync(db, tx, CompanyId, "66001", id, specialInstance, positionStages[^1].Number, token);
            }
        }
        else {
        await using var insert = new SqlCommand("INSERT dbo.TDSTTravelApprovalStep(CompanyID,ClaimID,StepNo,ApproverEmployeeID) VALUES(@company,@id,@step,@employee)", db, tx);
        insert.Parameters.AddWithValue("@company", CompanyId);
        insert.Parameters.AddWithValue("@id", id);
        var step = insert.Parameters.Add("@step", SqlDbType.Int);
        var approver = insert.Parameters.Add("@employee", SqlDbType.BigInt);
        for (var i = 0; i < ids.Count; i++)
        {
            step.Value = i + 1;
            approver.Value = ids[i];
            await insert.ExecuteNonQueryAsync(token);
        }
        }
        } else if (positionStages is null) {
            await using var reset=new SqlCommand("UPDATE dbo.TDSTTravelApprovalStep SET Decision=NULL,DecidedAt=NULL,Reason=NULL WHERE CompanyID=@company AND ClaimID=@id AND StepNo>=@step",db,tx);
            reset.Parameters.AddWithValue("@company",CompanyId);reset.Parameters.AddWithValue("@id",id);reset.Parameters.AddWithValue("@step",resumeStep.Value);await reset.ExecuteNonQueryAsync(token);
        }
        await using var update = new SqlCommand("UPDATE dbo.TDSTTravelClaim SET ApprovalStatus='PENDING',SubmittedBy=@user,UpdatedAt=SYSUTCDATETIME(),UpdatedBy=@user WHERE CompanyID=@company AND Id=@id; INSERT dbo.TDSTTravelApprovalHistory(CompanyID,ClaimID,EventCode,ActorUserID) VALUES(@company,@id,N'SUBMITTED',@user);", db, tx);
        update.Parameters.AddWithValue("@company", CompanyId);
        update.Parameters.AddWithValue("@id", id);
        update.Parameters.AddWithValue("@user", UserId);
        await update.ExecuteNonQueryAsync(token);
        var submissionId = await SaveApprovalSnapshot(db, tx, id, owner.Value, token);
        if (positionStages is not null)
            await TravelApprovalStageStore.ArchiveAsync(db, tx, CompanyId, id, submissionId, token);
        await TravelApprovalNotification.EnqueueAsync(db, tx, CompanyId, id, UserId, token);
        await tx.CommitAsync(token);
        return Ok(new { status = "PENDING" });
    }

    private Task<IReadOnlyList<long>> ResolveLevelApprovers(SqlConnection db, SqlTransaction tx, long requesterUserId, int count, string order, CancellationToken token) =>
        ApprovalLevelResolver.ResolveAsync(db, tx, CompanyId, requesterUserId, count, order, token);

    private async Task<bool> CanSubmitForOwner(SqlConnection db, SqlTransaction? tx, long owner, CancellationToken token)
    {
        if (!await RowAllowed(db, tx, owner, "VIEW", token)) return false;
        if (owner == UserId) return await RowAllowed(db, tx, owner, "EDIT", token);
        await using var q = new SqlCommand("SELECT DelegateScope FROM dbo.TDSTMenuApprovalSwitch WHERE CompanyID=@company AND MenuCode='66001'", db, tx);
        q.Parameters.AddWithValue("@company", CompanyId);
        var scope = Convert.ToString(await q.ExecuteScalarAsync(token));
        if (scope is not ("DEPARTMENT" or "DIVISION")) return false;
        var context = await MenuDataAccessResolver.ReadContextAsync(db, tx, CompanyId, UserId, owner, token);
        return scope == "DEPARTMENT"
            ? context.ActorDepartmentId is > 0 && context.ActorDepartmentId == context.OwnerDepartmentId
            : context.ActorDivisionId is > 0 && context.ActorDivisionId == context.OwnerDivisionId;
    }

    private async Task<bool> IsDraft(SqlConnection db, SqlTransaction tx, long id, CancellationToken token)
    {
        await using var q = new SqlCommand("SELECT CASE WHEN COALESCE(ApprovalStatus,'DRAFT')='DRAFT' OR (ApprovalStatus='RETURNED' AND UserID=@user) THEN 1 ELSE 0 END FROM dbo.TDSTTravelClaim WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND Id=@id", db, tx);
        q.Parameters.AddWithValue("@company", CompanyId);
        q.Parameters.AddWithValue("@id", id);
        q.Parameters.AddWithValue("@user", UserId);
        return Convert.ToInt32(await q.ExecuteScalarAsync(token)) == 1;
    }
}
