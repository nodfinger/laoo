using System.Data;
using System.Text.Json;
using Laoo.Shared.Contracts;
using LaooApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

/// <summary>Common work actions; document adapters resolve approval and ownership on the server.</summary>
[ApiController, Authorize, Route("api/document-workflow/{menuCode}/{documentId:long}")]
public sealed class DocumentWorkflowController(IConfiguration configuration) : ControllerBase
{
    private long CompanyId => RegistryControllerSupport.ClaimLong(User, "company_id");
    private long UserId => RegistryControllerSupport.ClaimLong(User, "user_id");
    public sealed record WorkFile(string Name, byte[] Content);
    public sealed record ActionInput(string Action, long Revision, long? AssigneeUserId, int? Score, string? Remark, long? TaskId = null, WorkFile[]? Files = null, long? FileRevision = null, int? FileIndex = null);
    private sealed record Document(long Requester, string Approval, long? Responsible);

    // SQL identifiers are server-owned and never interpolated from client input.
    private static string? SourceQuery(string menu) => menu switch {
        "66001" => "SELECT UserID,COALESCE(ApprovalStatus,'DRAFT'),CAST(NULL AS bigint) FROM dbo.TDSTTravelClaim WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND Id=@id",
        "69002" => "SELECT RequesterUserID,StatusCode,ResponsibleUserID FROM dbo.TDAPPurchaseRequest WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND RequestID=@id",
        _ => null
    };

    private async Task<Document?> ReadDocument(SqlConnection db, SqlTransaction tx, string menu, long id, CancellationToken ct)
    {
        await using var q = new SqlCommand(SourceQuery(menu), db, tx);
        q.Parameters.AddWithValue("@company", CompanyId); q.Parameters.AddWithValue("@id", id);
        await using var r = await q.ExecuteReaderAsync(ct);
        return await r.ReadAsync(ct) ? new(r.GetInt64(0), r.GetString(1), r.IsDBNull(2) ? null : r.GetInt64(2)) : null;
    }

    private async Task<bool> Can(SqlConnection db, SqlTransaction tx, string menu, Document doc, string action, CancellationToken ct)
    {
        // Menu/package authorization is checked before starting the transaction.
        await using var q = new SqlCommand("SELECT dbo.LaooMenuDataAccessAllowed(@company,@user,@owner,@menu,@action)", db, tx);
        q.Parameters.AddWithValue("@company", CompanyId); q.Parameters.AddWithValue("@user", UserId);
        q.Parameters.AddWithValue("@owner", doc.Requester); q.Parameters.AddWithValue("@menu", menu); q.Parameters.AddWithValue("@action", action);
        return Convert.ToBoolean(await q.ExecuteScalarAsync(ct));
    }

    private static async Task<(PostApprovalWorkflow.State State, long Revision)> ReadState(SqlConnection db, SqlTransaction tx,
        long company, string menu, long id, string[] policy, long? responsible, CancellationToken ct)
    {
        await using var q = new SqlCommand("SELECT StateJson,Revision FROM dbo.TDSTDocumentWork WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=@id", db, tx);
        Scope(q, company, menu, id);
        await using var r = await q.ExecuteReaderAsync(ct);
        var initialResponsible = policy.Contains("ASSIGN_RESPONSIBILITY") ? null : responsible;
        if (!await r.ReadAsync(ct)) return (PostApprovalWorkflow.Initial(policy, initialResponsible), 0);
        var state = JsonSerializer.Deserialize<PostApprovalWorkflow.State>(r.GetString(0))
            ?? throw new InvalidOperationException("เธเนเธญเธกเธนเธฅเธชเธ–เธฒเธเธฐเธเธฒเธเนเธกเนเธชเธกเธเธนเธฃเธ“เน");
        // Older versions assigned the receiver during RECEIVE_WORK. The assignment
        // is effective only after ASSIGN_RESPONSIBILITY has been recorded.
        PostApprovalWorkflow.State Normalize(PostApprovalWorkflow.State value)
        {
            var normalized = policy.Contains("ASSIGN_RESPONSIBILITY") && !value.Done.Contains("ASSIGN_RESPONSIBILITY")
                ? value with { ResponsibleUserId = null }
                : value with { ResponsibleUserId = value.ResponsibleUserId ?? initialResponsible };
            if (menu == "69002" && policy.Contains("FINISH_WORK") &&
                !normalized.Done.Contains("FINISH_WORK") &&
                (normalized.Done.Contains("SEND_EVALUATION") ||
                 normalized.Status is "WAITING_EVALUATION" or "EVALUATED" or "COMPLETED"))
                normalized = normalized with { Done = [..normalized.Done, "FINISH_WORK"] };
            return normalized;
        }
        var tasks = state.Tasks?.ToDictionary(item => item.Key, item => Normalize(item.Value));
        return (Normalize(state) with { Tasks = tasks }, r.GetInt64(1));
    }

    private static async Task<Dictionary<long,string>> TaskNames(SqlConnection db, SqlTransaction tx, string menu, long id, CancellationToken ct)
    {
        var names = new Dictionary<long,string>();
        if (menu == "69002")
        {
            await using var query = new SqlCommand("SELECT DetailID,ItemText FROM dbo.TDAPPurchaseRequestDetail WHERE RequestID=@id ORDER BY SortOrder,DetailID",db,tx);
            query.Parameters.AddWithValue("@id",id);
            await using var rows = await query.ExecuteReaderAsync(ct);
            while (await rows.ReadAsync(ct)) names[rows.GetInt64(0)] = rows.GetString(1);
        }
        if(names.Count == 0) names[0]="เธเธฒเธเธซเธฅเธฑเธเธญเธเธธเธกเธฑเธ•เธด";
        return names;
    }

    private static bool CanNote(PostApprovalWorkflow.State state,long user) =>
        state.Status != "COMPLETED" && (state.ResponsibleUserId == null || state.ResponsibleUserId == user);

    private static async Task<bool> IsQueueScreenTypeThree(SqlConnection db, CancellationToken ct)
    {
        await using var query = new SqlCommand("SELECT COUNT(*) FROM dbo.TDADMainMenu WHERE MenuCode=N'69003' AND IsActive=1 AND ScreenType=3", db);
        return Convert.ToInt32(await query.ExecuteScalarAsync(ct)) == 1;
    }

    private async Task<Dictionary<long,bool>> QueueItems(SqlConnection db, SqlTransaction tx,long id,CancellationToken ct)
    {
        await using var q=new SqlCommand("SELECT DetailID,CanEdit FROM dbo.PurchasingQueueItems(@company,@user,@id)",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);
        q.Parameters.AddWithValue("@user",UserId);
        q.Parameters.AddWithValue("@id",id);
        var items=new Dictionary<long,bool>();
        await using var r=await q.ExecuteReaderAsync(ct);
        while(await r.ReadAsync(ct)) items[r.GetInt64(0)]=r.GetBoolean(1);
        return items;
    }

    [HttpGet]
    public async Task<IActionResult> Get(string menuCode, long documentId, CancellationToken ct, long? taskId=null, long? fileRevision=null, int fileIndex=0, bool responsibleQueue=false)
    {
        if (SourceQuery(menuCode) is null) return BadRequest(new { message = "เธเธฃเธฐเน€เธ เธ—เน€เธญเธเธชเธฒเธฃเธขเธฑเธเนเธกเนเนเธ”เนเน€เธเธทเนเธญเธกเธเธฑเธเธฃเธฐเธเธเธ”เธณเน€เธเธดเธเธเธฒเธเธชเนเธงเธเธเธฅเธฒเธ" });
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (CompanyId <= 0 || UserId <= 0) return Forbid();
        var sourceView = await CompanyProjectPermission.IsAllowedAsync(db, User, menuCode, "VIEW", ct);
        var sourceEdit = menuCode=="69002" && await CompanyProjectPermission.IsAllowedAsync(db, User, menuCode, "EDIT", ct);
        var queueView = menuCode == "69002" && await CompanyProjectPermission.IsAllowedAsync(db, User, "69003", "VIEW", ct);
        var canEdit = menuCode == "69002" && queueView && await IsQueueScreenTypeThree(db, ct)
            || await CompanyProjectPermission.IsAllowedAsync(db, User, menuCode == "69002" ? "69003" : menuCode, "EDIT", ct);
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        var doc = await ReadDocument(db, tx, menuCode, documentId, ct);
        if (doc is null) return NotFound();
        var queueAccess = queueView && doc.Approval == "APPROVED";
        var sourceAccess = !responsibleQueue && sourceView && await Can(db,tx,menuCode,doc,"VIEW",ct);
        var allowed = queueAccess ? await QueueItems(db,tx,documentId,ct) : new Dictionary<long,bool>();
        if (!sourceAccess && allowed.Count==0) return NotFound();
        var policy = await ReadDocumentPolicy(db,tx,menuCode,documentId,ct);
        var (state, revision) = await ReadState(db, tx, CompanyId, menuCode, documentId, policy, doc.Responsible, ct);
        var names = await TaskNames(db,tx,menuCode,documentId,ct);
        var allowLegacyHistory = sourceAccess || names.Keys.All(allowed.ContainsKey);
        if (!sourceAccess) names=names.Where(x=>allowed.ContainsKey(x.Key)).ToDictionary(x=>x.Key,x=>x.Value);
        var selected = taskId ?? names.Keys.First();
        if (!names.ContainsKey(selected)) return NotFound();
        state=(state.Tasks?.GetValueOrDefault(selected) ?? state) with { Tasks=null };
        if(fileRevision.HasValue)
        {
            await using var f=new SqlCommand("SELECT StateJson FROM dbo.TDSTDocumentWorkHistory WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=@id AND Revision=@revision AND ((@legacy=1 AND JSON_VALUE(StateJson,'$.TaskId') IS NULL) OR TRY_CONVERT(bigint,JSON_VALUE(StateJson,'$.TaskId'))=@task)",db,tx);
            f.Parameters.AddWithValue("@legacy",allowLegacyHistory);
            f.Parameters.AddWithValue("@task",selected);
            Scope(f,CompanyId,menuCode,documentId);
            f.Parameters.AddWithValue("@revision",fileRevision.Value);
            if(await f.ExecuteScalarAsync(ct) is not string raw) return NotFound();
            using var snapshot=JsonDocument.Parse(raw);
            if(!snapshot.RootElement.TryGetProperty("Files",out var files) || fileIndex<0 || fileIndex>=files.GetArrayLength()) return NotFound();
            if(files[fileIndex].ValueKind != JsonValueKind.Object || !files[fileIndex].TryGetProperty("Content", out _)) return NotFound();
            return Ok(files[fileIndex].Deserialize<WorkFile>());
        }
        canEdit = canEdit && (menuCode=="69002" ? allowed.GetValueOrDefault(selected) : await Can(db,tx,menuCode,doc,"EDIT",ct));
        var requesterProxy = menuCode=="69002" && sourceView && doc.Requester!=UserId && await Can(db,tx,menuCode,doc,"EDIT",ct) && sourceEdit;
        var actions = new List<string>();
        if (doc.Approval == "APPROVED")
            foreach (var action in policy.Concat(new[] { "SAVE_WORK", "EVALUATE", "RESUME", "REQUESTER_RETURN" }).Distinct())
            {
                if (!canEdit && action is not ("REQUESTER_CLOSE" or "REQUESTER_RETURN" or "EVALUATE" or "ACKNOWLEDGED")) continue;
                try { PostApprovalWorkflow.Apply(state, policy, action, doc.Requester, UserId, UserId, 5, teamAssignment: queueAccess, requesterProxy: requesterProxy, workerProxy: menuCode=="69002" && canEdit, evaluationAfterClose: menuCode=="69002"); actions.Add(action); }
                catch (InvalidOperationException) { }
            }
        if (doc.Approval == "APPROVED" && (doc.Requester == UserId || requesterProxy) && policy.Contains("REQUESTER_CLOSE") &&
            policy.Contains("SEND_EVALUATION") && state.Done.Contains("FINISH_WORK") &&
            !state.EvaluationCompleted && state.Status != "COMPLETED" && !actions.Contains("REQUESTER_CLOSE"))
            actions.Add("REQUESTER_CLOSE");
        if(doc.Approval=="APPROVED" && canEdit && (menuCode=="69002" ? state.Status!="COMPLETED" : CanNote(state,UserId))) actions.Add("PROGRESS");
        if(doc.Approval=="APPROVED" && (doc.Requester==UserId || requesterProxy)) actions.Add("REQUESTER_NOTE");
        var history=new List<object>();
        await using(var h=new SqlCommand("""
SELECT H.Revision,H.EventCode,COALESCE(NULLIF(E.FullName,N''),NULLIF(U.DisplayName,N''),U.Username),H.CreatedAt,H.Remark,H.Score,F.[key],JSON_VALUE(F.value,'$.Name'),Assignee.Name,
 COALESCE(TRY_CONVERT(bigint,JSON_VALUE(F.value,'$.UploadedByUserId')),H.ActorUserID),
 JSON_VALUE(H.StateJson,'$.TaskId'),H.ActorUserID,COALESCE(NULLIF(O.DisplayName,N''),O.Username),
 TRY_CONVERT(bigint,JSON_VALUE(H.StateJson,'$.StageElapsedMs')),JSON_VALUE(H.StateJson,'$.StageOverdue')
FROM dbo.TDSTDocumentWorkHistory H LEFT JOIN dbo.TDADUser U ON U.CompanyID=H.CompanyID AND U.UserID=H.ActorUserID
LEFT JOIN dbo.TDADUser O ON O.CompanyID=H.CompanyID AND O.UserID=@owner
OUTER APPLY (SELECT TOP(1) P.FullName FROM dbo.TDADUserEmployee UE
 JOIN dbo.TDADEmployee P ON P.CompanyID=UE.CompanyID AND P.EmployeeID=UE.EmployeeID
 WHERE UE.CompanyID=H.CompanyID AND UE.UserID=H.ActorUserID
 ORDER BY UE.IsActive DESC,P.IsActive DESC,P.EmployeeID) E
OUTER APPLY (SELECT TOP(1) COALESCE(NULLIF(P.FullName,N''),NULLIF(A.DisplayName,N''),A.Username) Name
 FROM dbo.TDADUser A
 OUTER APPLY (SELECT TOP(1) Emp.FullName FROM dbo.TDADUserEmployee Link
  JOIN dbo.TDADEmployee Emp ON Emp.CompanyID=Link.CompanyID AND Emp.EmployeeID=Link.EmployeeID
  WHERE Link.CompanyID=A.CompanyID AND Link.UserID=A.UserID ORDER BY Link.IsActive DESC,Emp.IsActive DESC,Emp.EmployeeID) P
 WHERE A.CompanyID=H.CompanyID AND A.UserID=TRY_CONVERT(bigint,JSON_VALUE(H.StateJson,'$.ResponsibleUserId'))) Assignee
OUTER APPLY (SELECT J.[key],J.value FROM OPENJSON(H.StateJson,'$.Files') J WHERE J.type=5 AND JSON_VALUE(J.value,'$.Name') IS NOT NULL) F
WHERE H.CompanyID=@company AND H.MenuCode=@menu AND H.DocumentID=@id AND ((@legacy=1 AND JSON_VALUE(H.StateJson,'$.TaskId') IS NULL) OR TRY_CONVERT(bigint,JSON_VALUE(H.StateJson,'$.TaskId'))=@task)
ORDER BY H.Revision DESC,TRY_CONVERT(int,F.[key])
""",db,tx)){
            h.Parameters.AddWithValue("@legacy",allowLegacyHistory);
            h.Parameters.AddWithValue("@owner",doc.Requester); Scope(h,CompanyId,menuCode,documentId); h.Parameters.AddWithValue("@task",selected);
            await using var r=await h.ExecuteReaderAsync(ct);
            long last=-1; List<object> attachments=[];
            while(await r.ReadAsync(ct)){
                var rev=r.GetInt64(0);
                if(last!=rev){last=rev; attachments=[]; history.Add(new {elapsedMs=r.IsDBNull(13)?(long?)null:r.GetInt64(13),overdue=!r.IsDBNull(14) && r.GetString(14)=="1",onBehalfOf=menuCode=="69002" && r.GetString(1) is not ("APPROVED" or "REJECTED" or "SKIPPED") && !r.IsDBNull(11) && r.GetInt64(11)!=doc.Requester ? (r.IsDBNull(12)?doc.Requester.ToString():r.GetString(12)):null,revision=rev,action=r.GetString(1),actor=r.IsDBNull(2)?"โ€”":r.GetString(2),time=DateTime.SpecifyKind(r.GetDateTime(3),DateTimeKind.Utc),remark=r.IsDBNull(4)?null:r.GetString(4),score=r.IsDBNull(5)?(int?)null:r.GetInt32(5),assigneeName=r.IsDBNull(8)?null:r.GetString(8),files=attachments});}
                if(!r.IsDBNull(6)){
                    var uploader = r.IsDBNull(9) ? (long?)null : r.GetInt64(9);
                    attachments.Add(new {index=int.Parse(r.GetString(6)),name=r.GetString(7),uploadedByUserId=uploader,
                        canDelete=uploader==UserId && doc.Approval=="APPROVED" && state.Status!="COMPLETED" && (!r.IsDBNull(10) || names.Count==1)});
                }
            }
        }
        var employees = new List<object>();
        if (actions.Contains("ASSIGN_RESPONSIBILITY") || (menuCode == "69002" && actions.Contains("RECEIVE_WORK") && !policy.Contains("ASSIGN_RESPONSIBILITY")))
        {
            await using var people = new SqlCommand("SELECT DISTINCT U.UserID,CASE WHEN S.EmployeeNameDisplay='NICK' THEN COALESCE(NULLIF(E.NickName,N''),NULLIF(E.FullName,N''),N'-') WHEN S.EmployeeNameDisplay='BOTH' AND NULLIF(E.FullName,N'') IS NOT NULL AND NULLIF(E.NickName,N'') IS NOT NULL THEN CONCAT(E.FullName,N' (',E.NickName,N')') ELSE COALESCE(NULLIF(E.FullName,N''),NULLIF(E.NickName,N''),N'-') END,COALESCE(E.NickName,N'') FROM dbo.TDADUser U JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=U.CompanyID AND UE.UserID=U.UserID AND UE.IsActive=1 JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1 OUTER APPLY (SELECT TOP(1) EmployeeNameDisplay FROM dbo.TDSTCompanySetUp WHERE CompanyID=E.CompanyID AND IsActive=1 AND OwnerType='C') S WHERE U.CompanyID=@company AND U.IsActive=1 ORDER BY 2", db, tx);
            people.Parameters.AddWithValue("@company", CompanyId);
            await using var reader = await people.ExecuteReaderAsync(ct);
            var candidates = new List<(long id, string name, string nickname)>();
            while (await reader.ReadAsync(ct)) candidates.Add((reader.GetInt64(0), reader.GetString(1), reader.GetString(2)));
            await reader.CloseAsync();
            foreach (var candidate in candidates)
                if (menuCode != "69002" || await PurchasingOrganizationScope.IsMemberAsync(db, tx, CompanyId, candidate.id, ct))
                    employees.Add(new { candidate.id, candidate.name, candidate.nickname });
        }
        long? defaultReceiveAssignee = null;
        if (menuCode == "69002" && actions.Contains("RECEIVE_WORK") && !policy.Contains("ASSIGN_RESPONSIBILITY"))
        {
            await using var configured = new SqlCommand(LaooPurchasingModule.Controllers.PurchasingRequestController.ReadRequestOrganization + LaooPurchasingModule.Controllers.PurchasingRequestController.FirstConfiguredResponsibleUser, db, tx);
            configured.Parameters.AddWithValue("@company", CompanyId);
            configured.Parameters.AddWithValue("@id", documentId);
            var value = await configured.ExecuteScalarAsync(ct);
            if (value != null && value != DBNull.Value) defaultReceiveAssignee = Convert.ToInt64(value);
        }
        string? responsibleName = null;
        if (state.ResponsibleUserId is long responsibleId)
        {
            await using var responsible = new SqlCommand("""
SELECT COALESCE(NULLIF(E.FullName,N''),NULLIF(U.DisplayName,N''),U.Username)
FROM dbo.TDADUser U
OUTER APPLY (SELECT TOP(1) Emp.FullName FROM dbo.TDADUserEmployee UE
 JOIN dbo.TDADEmployee Emp ON Emp.CompanyID=UE.CompanyID AND Emp.EmployeeID=UE.EmployeeID
 WHERE UE.CompanyID=U.CompanyID AND UE.UserID=U.UserID
 ORDER BY UE.IsActive DESC,Emp.IsActive DESC,Emp.EmployeeID) E
WHERE U.CompanyID=@company AND U.UserID=@responsible
""", db, tx);
            responsible.Parameters.AddWithValue("@company", CompanyId);
            responsible.Parameters.AddWithValue("@responsible", responsibleId);
            responsibleName = await responsible.ExecuteScalarAsync(ct) as string;
        }
        await tx.CommitAsync(ct);
        return Ok(new { approvalStatus = doc.Approval, phase = doc.Approval == "APPROVED" ? "AFTER_APPROVAL" : "BEFORE_APPROVAL",
            evaluationAfterClose = menuCode == "69002", workStatus = doc.Approval == "APPROVED" ? state.Status : null, responsibleName, state, revision, events = policy, actions, employees, history, defaultReceiveAssignee, optionalReceiveAssignee = menuCode == "69002" && actions.Contains("RECEIVE_WORK") && !policy.Contains("ASSIGN_RESPONSIBILITY"), taskId=selected,tasks=names.Select(n=>new {id=n.Key,name=n.Value}) });
    }

    [HttpPost("actions")]
    public async Task<IActionResult> Act(string menuCode, long documentId, ActionInput input, CancellationToken ct)
    {
        if (SourceQuery(menuCode) is null || string.IsNullOrWhiteSpace(input.Action) || input.Revision < 0 || input.Remark?.Length > 2000)
            return BadRequest(new { message = "เธเนเธญเธกเธนเธฅเธเธฒเธฃเธ”เธณเน€เธเธดเธเธเธฒเธเนเธกเนเธ–เธนเธเธ•เนเธญเธ" });
        var action = input.Action.Trim().ToUpperInvariant();
        var uploads=input.Files ?? [];
        if(uploads.Length>8 || uploads.Any(f=>f is null || f.Content is not {Length:>0} || string.IsNullOrWhiteSpace(f.Name) || f.Name.Length>240 || Path.GetFileName(f.Name)!=f.Name ||
            !new[]{".png",".jpg",".jpeg",".webp",".pdf",".docx",".xlsx"}.Contains(Path.GetExtension(f.Name).ToLowerInvariant())) || uploads.Sum(f=>(long)f.Content.Length)>6*1024*1024)
            return BadRequest(new {message="เนเธเธฅเนเนเธเธเนเธกเนเธ–เธนเธเธ•เนเธญเธเธซเธฃเธทเธญเน€เธเธดเธ 6 MB"});
        if (action is "RETURNED" or "REQUESTER_RETURN" or "PAUSED" && string.IsNullOrWhiteSpace(input.Remark))
            return BadRequest(new { message = "เธเธฃเธธเธ“เธฒเธฃเธฐเธเธธเน€เธซเธ•เธธเธเธฅ" });
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        var deletingFile = action == "DELETE_ATTACHMENT";
        var permission = action is "DELETE_ATTACHMENT" or "REQUESTER_CLOSE" or "REQUESTER_RETURN" or "EVALUATE" or "ACKNOWLEDGED" or "REQUESTER_NOTE" ? "VIEW" : "EDIT";
        var workerAction = menuCode == "69002" && permission == "EDIT";
        var permissionMenu = workerAction ? "69003" : menuCode;
        var sourceEdit = menuCode=="69002" && await CompanyProjectPermission.IsAllowedAsync(db, User, menuCode, "EDIT", ct);
        var queueFileAccess = deletingFile && menuCode=="69002" && await CompanyProjectPermission.IsAllowedAsync(db, User, "69003", "VIEW", ct);
        var sourceAllowed = await CompanyProjectPermission.IsAllowedAsync(db, User, permissionMenu, "VIEW", ct);
        if (CompanyId <= 0 || UserId <= 0 || (!sourceAllowed && !queueFileAccess)) return Forbid();
        var screenTypeThreeWorker = workerAction && await IsQueueScreenTypeThree(db, ct);
        if (!deletingFile && !screenTypeThreeWorker && !await CompanyProjectPermission.IsAllowedAsync(db, User, permissionMenu, permission, ct)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        var doc = await ReadDocument(db, tx, menuCode, documentId, ct);
        if (doc is null) return NotFound();
        var queueFileMember = queueFileAccess && await PurchasingOrganizationScope.IsMemberAsync(db, tx, CompanyId, UserId, ct);
        if (!sourceAllowed && !queueFileMember) return Forbid();
        if (workerAction && !await PurchasingOrganizationScope.IsMemberAsync(db, tx, CompanyId, UserId, ct)) return Forbid();
        if (!workerAction && !queueFileMember && (menuCode == "69002" || permission == "VIEW") && !await Can(db, tx, menuCode, doc, "VIEW", ct)) return Forbid();
        if (!workerAction && permission == "EDIT" && !await Can(db, tx, menuCode, doc, "EDIT", ct)) return Forbid();
        var requesterProxy = menuCode=="69002" && permission=="VIEW" && !deletingFile && doc.Requester!=UserId && sourceEdit && await Can(db,tx,menuCode,doc,"EDIT",ct);
        if(action=="REQUESTER_NOTE" && doc.Requester!=UserId && !requesterProxy) return Forbid();
        if (doc.Approval != "APPROVED") return Conflict(new { message = "เน€เธญเธเธชเธฒเธฃเธ•เนเธญเธเธเนเธฒเธเธญเธเธธเธกเธฑเธ•เธดเธเนเธญเธเธ”เธณเน€เธเธดเธเธเธฒเธ" });
        var policy = await ReadDocumentPolicy(db,tx,menuCode,documentId,ct);
        if (action == "ASSIGN_RESPONSIBILITY" || (menuCode == "69002" && action == "RECEIVE_WORK" && !policy.Contains("ASSIGN_RESPONSIBILITY") && input.AssigneeUserId != null))
        {
            if (workerAction && !await PurchasingOrganizationScope.IsMemberAsync(db, tx, CompanyId, input.AssigneeUserId ?? 0, ct))
                return BadRequest(new { message = "เธเธฃเธธเธ“เธฒเน€เธฅเธทเธญเธเธเธเธฑเธเธเธฒเธเนเธเธซเธเนเธงเธขเธเธฒเธเธเธฑเธ”เธเธทเนเธญเธ—เธตเนเธเธณเธซเธเธ”" });
            await using var target = new SqlCommand("SELECT COUNT(*) FROM dbo.TDADUser U WHERE U.CompanyID=@company AND U.UserID=@target AND U.IsActive=1 AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1 WHERE UE.CompanyID=U.CompanyID AND UE.UserID=U.UserID AND UE.IsActive=1)", db, tx);
            target.Parameters.AddWithValue("@company", CompanyId); target.Parameters.AddWithValue("@target", input.AssigneeUserId ?? 0);
            if (Convert.ToInt32(await target.ExecuteScalarAsync(ct)) != 1) return BadRequest(new { message = "เธเธนเนเธฃเธฑเธเธเธดเธ”เธเธญเธเธ•เนเธญเธเน€เธเนเธเธเธเธฑเธเธเธฒเธเธ—เธตเนเนเธเนเธเธฒเธเนเธเธเธฃเธดเธฉเธฑเธ—เธเธตเน" });
        }
        var (state, revision) = await ReadState(db, tx, CompanyId, menuCode, documentId, policy, doc.Responsible, ct);
        if (revision != input.Revision) return Conflict(new { message = "เธเธฒเธเธ–เธนเธเน€เธเธฅเธตเนเธขเธเนเธฅเนเธง เธเธฃเธธเธ“เธฒเนเธซเธฅเธ”เธเนเธญเธกเธนเธฅเนเธซเธกเน" });
        PostApprovalWorkflow.State next;
        var names=await TaskNames(db,tx,menuCode,documentId,ct);
        var selected=input.TaskId ?? (names.Count==1 ? names.Keys.First() : -1);
        if(!names.ContainsKey(selected)) return Conflict(new {message="เธเธฃเธธเธ“เธฒเน€เธฅเธทเธญเธเธฃเธฒเธขเธเธฒเธฃเธเธฒเธ"});
        var tasks=state.Tasks ?? names.Keys.ToDictionary(k=>k,k=>state with { Tasks=null });
        var current=tasks[selected];
        if(workerAction || queueFileMember){
            var allowed=await QueueItems(db,tx,documentId,ct);
            if(!allowed.GetValueOrDefault(selected) && !(deletingFile && sourceAllowed && await Can(db,tx,menuCode,doc,"VIEW",ct))) return Forbid();
        }
        if(deletingFile)
        {
            if(current.Status=="COMPLETED") return Conflict(new {message="เธเธฒเธเธเธดเธ”เนเธฅเนเธง"});
            if(input.FileRevision is not long fileRevision || input.FileIndex is not int index || index<0 || index>=8 || uploads.Length!=0)
                return BadRequest(new {message="เธเนเธญเธกเธนเธฅเนเธเธฅเนเนเธเธเนเธกเนเธ–เธนเธเธ•เนเธญเธ"});
            // Replace only this slot so references to sibling attachments remain stable.
            await using var remove=new SqlCommand("""
UPDATE dbo.TDSTDocumentWorkHistory
SET StateJson=JSON_MODIFY(StateJson,@slot,JSON_QUERY(N'{"Deleted":true}'))
WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=@id AND Revision=@fileRevision
AND (TRY_CONVERT(bigint,JSON_VALUE(StateJson,'$.TaskId'))=@task OR (@single=1 AND JSON_VALUE(StateJson,'$.TaskId') IS NULL))
AND JSON_VALUE(StateJson,@namePath) IS NOT NULL
AND COALESCE(TRY_CONVERT(bigint,JSON_VALUE(StateJson,@ownerPath)),ActorUserID)=@user
""",db,tx);
            Scope(remove,CompanyId,menuCode,documentId);
            var slot=$"$.Files[{index}]";
            remove.Parameters.AddWithValue("@slot",slot);
            remove.Parameters.AddWithValue("@namePath",slot+".Name");
            remove.Parameters.AddWithValue("@ownerPath",slot+".UploadedByUserId");
            remove.Parameters.AddWithValue("@user",UserId);
            remove.Parameters.AddWithValue("@fileRevision",fileRevision);
            remove.Parameters.AddWithValue("@task",selected);
            remove.Parameters.AddWithValue("@single",names.Count==1);
            if(await remove.ExecuteNonQueryAsync(ct)!=1) return NotFound();
        }
        if(action=="PROGRESS" && ((workerAction ? current.Status=="COMPLETED" : !CanNote(current,UserId)) || (string.IsNullOrWhiteSpace(input.Remark) && uploads.Length==0))) return BadRequest(new {message="เธ•เธฃเธงเธเธชเธญเธเธเธนเนเธฃเธฑเธเธเธดเธ”เธเธญเธเนเธฅเธฐเธฃเธฐเธเธธเธเธงเธฒเธกเธเธทเธเธซเธเนเธฒเธซเธฃเธทเธญเนเธเธเนเธเธฅเน"});
        if(action=="REQUESTER_NOTE" && string.IsNullOrWhiteSpace(input.Remark) && uploads.Length==0) return BadRequest(new {message="เธเธฃเธธเธ“เธฒเธฃเธฐเธเธธเธเธฃเธฐเธงเธฑเธ•เธดเธซเธฃเธทเธญเนเธเธเนเธเธฅเน"});
        try { next = deletingFile || action is "PROGRESS" or "REQUESTER_NOTE" ? current : PostApprovalWorkflow.Apply(current, policy, action, doc.Requester, UserId, action == "ASSIGN_RESPONSIBILITY" || (menuCode == "69002" && action == "RECEIVE_WORK" && !policy.Contains("ASSIGN_RESPONSIBILITY")) ? input.AssigneeUserId : null, input.Score, teamAssignment: workerAction, requesterProxy: requesterProxy, workerProxy: workerAction, evaluationAfterClose: menuCode=="69002"); }
        catch (InvalidOperationException ex) { return Conflict(new { message = ex.Message }); }
        async Task SaveStep()
        {
            await using var save = new SqlCommand("""
UPDATE dbo.TDSTDocumentWork SET StateJson=@state,Revision=@revision,UpdatedBy=@user,UpdatedAt=SYSUTCDATETIME()
WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=@id;
IF @@ROWCOUNT=0 INSERT dbo.TDSTDocumentWork(CompanyID,MenuCode,DocumentID,StateJson,Revision,UpdatedBy)
VALUES(@company,@menu,@id,@state,@revision,@user);
DECLARE @now datetime2=SYSUTCDATETIME();
IF @menu='69002' AND EXISTS(SELECT 1 FROM dbo.TDSTDocumentWorkHistory WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=@id AND Revision=0 AND JSON_VALUE(StateJson,'$.TimingVersion')='1')
BEGIN
 DECLARE @previous datetime2,@carry bigint,@stopped int,@elapsed bigint,@standards nvarchar(max);
 SELECT TOP(1) @previous=CreatedAt,@carry=COALESCE(TRY_CONVERT(bigint,JSON_VALUE(StateJson,'$.CarryMs')),0),
   @stopped=COALESCE(TRY_CONVERT(int,JSON_VALUE(StateJson,'$.ClockStopped')),0)
 FROM dbo.TDSTDocumentWorkHistory WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=@id
 AND (Revision=0 OR JSON_VALUE(StateJson,'$.TaskId')=JSON_VALUE(@snapshot,'$.TaskId')) ORDER BY Revision DESC;
 SET @elapsed=@carry+CASE WHEN @stopped=1 OR @previous>@now THEN 0 ELSE DATEDIFF_BIG(millisecond,@previous,@now) END;
 DECLARE @stage varchar(16)=CASE @action WHEN 'RECEIVE_WORK' THEN 'receive' WHEN 'ASSIGN_RESPONSIBILITY' THEN 'assign' WHEN 'START_WORK' THEN 'start' WHEN 'FINISH_WORK' THEN 'close' WHEN 'SAVE_WORK' THEN 'close' WHEN 'COMPLETED' THEN 'close' END;
 IF @stage IS NOT NULL
 BEGIN
   SELECT @standards=JSON_QUERY(StateJson,'$.StageStandards') FROM dbo.TDSTDocumentWorkHistory WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=@id AND Revision=0;
   DECLARE @path nvarchar(40)=CONCAT('$.',@stage,'.value'),@unitPath nvarchar(40)=CONCAT('$.',@stage,'.unit');
   DECLARE @limit decimal(28,6)=TRY_CONVERT(decimal(18,6),JSON_VALUE(@standards,@path)) *
     CASE JSON_VALUE(@standards,@unitPath) WHEN 'minute' THEN 60000 WHEN 'hour' THEN 3600000 WHEN 'day' THEN 86400000 END;
   SET @snapshot=JSON_MODIFY(@snapshot,'$.StageOverdue',CASE WHEN @elapsed>@limit THEN 1 ELSE 0 END);
 END;
 IF @stage IS NOT NULL OR @action IN ('PAUSED','RESUME','RETURNED','REQUESTER_RETURN')
   SET @snapshot=JSON_MODIFY(@snapshot,'$.StageElapsedMs',@elapsed);
 SET @snapshot=JSON_MODIFY(@snapshot,'$.CarryMs',CASE WHEN @stage IS NULL THEN @elapsed ELSE 0 END);
 SET @snapshot=JSON_MODIFY(@snapshot,'$.ClockStopped',CASE WHEN @action IN ('PAUSED','RETURNED','REQUESTER_RETURN','FINISH_WORK','SAVE_WORK','COMPLETED') THEN 1 WHEN @action='RESUME' THEN 0 ELSE @stopped END);
END;
INSERT dbo.TDSTDocumentWorkHistory(CompanyID,MenuCode,DocumentID,Revision,EventCode,ActorUserID,StateJson,PolicyJson,Score,Remark,CreatedAt)
VALUES(@company,@menu,@id,@revision,@action,@user,@snapshot,@policy,@score,@remark,@now);
""", db, tx);
            Scope(save, CompanyId, menuCode, documentId);
            tasks[selected]=next;
            var statuses=tasks.Values.Select(t=>t.Status).Distinct().ToArray();
            var aggregate=statuses.Length==1 ? statuses[0] : "IN_PROGRESS";
            save.Parameters.AddWithValue("@state", JsonSerializer.Serialize(next with {Status=aggregate, Tasks=tasks})); save.Parameters.AddWithValue("@revision", ++revision);
            save.Parameters.Add("@snapshot", SqlDbType.NVarChar, -1).Value=JsonSerializer.Serialize(new {next.Status,next.Done,next.ResponsibleUserId,next.ResumeStatus,next.EvaluationCompleted,TaskId=selected,Files=uploads.Select(f=>new {f.Name,f.Content,UploadedByUserId=UserId}),DeletedFile=deletingFile ? new {input.FileRevision,input.FileIndex} : null});
            save.Parameters.AddWithValue("@user", UserId); save.Parameters.AddWithValue("@action", action);
            save.Parameters.AddWithValue("@policy", JsonSerializer.Serialize(policy)); save.Parameters.AddWithValue("@score", action == "EVALUATE" ? (object?)input.Score ?? DBNull.Value : DBNull.Value);
            save.Parameters.AddWithValue("@remark", (object?)input.Remark?.Trim() ?? DBNull.Value);
            await save.ExecuteNonQueryAsync(ct);
        }
        await SaveStep();
        if (menuCode == "69002" && action == "REQUESTER_RETURN" && current.Status == "COMPLETED" && current.ResponsibleUserId is long recipient)
        {
            await using var notice = new SqlCommand("""
INSERT dbo.TDSTNotificationOutbox(CompanyID,RecipientUserID,SourceProject,SourceType,SourceID,Title,Message,IdempotencyKey,CreatedBy)
VALUES(@company,@recipient,'LAOO_PURCHASING','PURCHASE_WORK_RETURNED',@id,N'งานจัดซื้อถูกตีกลับ',@message,@key,@user)
""", db, tx);
            Scope(notice, CompanyId, menuCode, documentId);
            notice.Parameters.AddWithValue("@recipient", recipient);
            notice.Parameters.AddWithValue("@user", UserId);
            notice.Parameters.AddWithValue("@message", "ผู้ขอตีกลับรายการ " + names[selected] + " กรุณาตรวจสอบในหน้างานจัดซื้อ");
            notice.Parameters.AddWithValue("@key", $"purchase-work-return:{CompanyId}:{documentId}:{selected}:{revision}");
            await notice.ExecuteNonQueryAsync(ct);
        }
        if(action=="FINISH_WORK")
        {
            if(menuCode!="69002" && (policy.Contains("SEND_EVALUATION") || policy.Contains("EVALUATE_LATER"))){
                await using var notice = new SqlCommand("""
INSERT dbo.TDSTNotificationOutbox(CompanyID,RecipientUserID,SourceProject,SourceType,SourceID,Title,Message,IdempotencyKey,CreatedBy)
VALUES(@company,@recipient,'LAOO_PURCHASING','PURCHASE_WORK_EVALUATION',@id,N'เธฃเธญเธเธฃเธฐเน€เธกเธดเธเธเธฒเธเธเธฑเธ”เธเธทเนเธญ',@message,@key,@user)
""",db,tx);
                Scope(notice,CompanyId,menuCode,documentId);
                notice.Parameters.AddWithValue("@recipient",doc.Requester);
                notice.Parameters.AddWithValue("@user",UserId);
                notice.Parameters.AddWithValue("@message","เธเธฃเธธเธ“เธฒเธเธฃเธฐเน€เธกเธดเธเธเธฒเธ "+names[selected]+" เนเธเธซเธเนเธฒเธ•เธดเธ”เธ•เธฒเธกเธเธฒเธเธเธญเธเธเธฑเธ");
                notice.Parameters.AddWithValue("@key",$"purchase-evaluation:{CompanyId}:{documentId}:{selected}:{revision}");
                await notice.ExecuteNonQueryAsync(ct);
            }
            if(!policy.Contains("REQUESTER_CLOSE") && (menuCode=="69002" || !policy.Contains("SEND_EVALUATION"))){
                next=PostApprovalWorkflow.Apply(next,policy,"COMPLETED",doc.Requester,UserId,workerProxy: workerAction, evaluationAfterClose: menuCode=="69002");
                action="COMPLETED"; uploads=[]; input=input with {Remark=null};
                await SaveStep();
            }
        }
        if (menuCode == "69002" && (policy.Contains("SEND_EVALUATION") || policy.Contains("EVALUATE_LATER")) &&
            (action == "ACKNOWLEDGED" || (!policy.Contains("ACKNOWLEDGED") && action is ("COMPLETED" or "REQUESTER_CLOSE" or "SAVE_WORK"))))
        {
            await using var notice = new SqlCommand("""
INSERT dbo.TDSTNotificationOutbox(CompanyID,RecipientUserID,SourceProject,SourceType,SourceID,Title,Message,IdempotencyKey,CreatedBy)
VALUES(@company,@recipient,'LAOO_PURCHASING','PURCHASE_WORK_EVALUATION',@id,N'รอประเมินงานจัดซื้อ',@message,@key,@user)
""", db, tx);
            Scope(notice, CompanyId, menuCode, documentId);
            notice.Parameters.AddWithValue("@recipient", doc.Requester);
            notice.Parameters.AddWithValue("@user", UserId);
            notice.Parameters.AddWithValue("@message", "กรุณาประเมินงาน " + names[selected] + " ในหน้าติดตามงานของฉัน");
            notice.Parameters.AddWithValue("@key", $"purchase-evaluation:{CompanyId}:{documentId}:{selected}:{revision}");
            await notice.ExecuteNonQueryAsync(ct);
        }
        await tx.CommitAsync(ct);
        return Ok(new { workStatus = next.Status, revision, message = "เธ—เธณเธฃเธฒเธขเธเธฒเธฃเธชเธณเน€เธฃเนเธ" });
    }

    private async Task<string[]> ReadDocumentPolicy(SqlConnection db, SqlTransaction tx, string menu, long id, CancellationToken ct)
    {
        if(menu=="69002"){
            await using var q=new SqlCommand("SELECT PolicyJson FROM dbo.TDSTDocumentWorkHistory WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=@id AND Revision=0",db,tx);
            Scope(q,CompanyId,menu,id);
            if (await q.ExecuteScalarAsync(ct) is string json && JsonSerializer.Deserialize<string[]>(json) is string[] saved)
            {
                var configured = await PostApprovalWorkflow.ReadPolicyAsync(db, tx, CompanyId, menu, ct);
                var acknowledgementEnabled = configured.Contains("ACKNOWLEDGED") && !configured.Contains("REQUESTER_CLOSE");
                saved = saved.Where(step => step != "ACKNOWLEDGED").ToArray();
                if (acknowledgementEnabled) saved = [..saved, "ACKNOWLEDGED"];
                if (!configured.Contains("FINISH_WORK"))
                {
                    if (saved.Contains("FINISH_WORK") || saved.Contains("CLOSE_ON_ASSIGN_SAVE") ||
                        !saved.Contains("SEND_EVALUATION")) return saved;
                    return PostApprovalWorkflow.Normalize(saved.Append("FINISH_WORK"));
                }
                var closureSettings = new[] { "REQUESTER_CLOSE", "COMPLETED", "SEND_EVALUATION", "EVALUATE_LATER" };
                var steps = saved.Except(closureSettings);
                if (!saved.Contains("FINISH_WORK") && !saved.Contains("CLOSE_ON_ASSIGN_SAVE"))
                    steps = steps.Append("FINISH_WORK");
                return PostApprovalWorkflow.Normalize(steps.Concat(configured.Intersect(closureSettings)));
            }
        }
        return await PostApprovalWorkflow.ReadPolicyAsync(db,tx,CompanyId,menu,ct);
    }
    private static void Scope(SqlCommand q, long company, string menu, long id)
    { q.Parameters.AddWithValue("@company", company); q.Parameters.AddWithValue("@menu", menu); q.Parameters.AddWithValue("@id", id); }
}
