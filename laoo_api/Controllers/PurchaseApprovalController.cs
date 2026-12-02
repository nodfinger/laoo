using System.Data;
using Laoo.Shared.Contracts;
using LaooApi.Security;
using LaooApi.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/purchase-approval")]
public sealed class PurchaseApprovalController(IConfiguration configuration, IWebHostEnvironment environment) : ControllerBase
{
    private long CompanyId => RegistryControllerSupport.ClaimLong(User, "company_id");
    private long UserId => RegistryControllerSupport.ClaimLong(User, "user_id");
    public sealed record DecisionInput(int Step, bool Approve, string? Reason, string? PositionCode);
    public sealed record DocumentActionInput(string? Action, string? Reason, string? ReturnRestartMode);
    public sealed record SubmitInput(List<long>? EmployeeIds, string? RouteKey);

    [HttpGet("{id:long}/manual-options")]
    public async Task<IActionResult> ManualOptions(long id, CancellationToken ct)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, "69002", "EDIT", ct)) return Forbid();
        await using var q = new SqlCommand("""
SELECT E.EmployeeID,COALESCE(E.FullName,N''),COALESCE(E.NickName,N''),COALESCE(D.NameTH,N'')
FROM dbo.TDADEmployee E LEFT JOIN dbo.TDADOrganizationUnit D ON D.CompanyID=E.CompanyID AND D.OrgUnitID=E.DepartmentOrgUnitID
WHERE E.CompanyID=@company AND E.IsActive=1
AND EXISTS(SELECT 1 FROM dbo.TDAPPurchaseRequest R WHERE R.CompanyID=@company AND R.RequestID=@id AND R.RequesterUserID=@user AND R.StatusCode='DRAFT' AND dbo.LaooMenuDataAccessAllowed(@company,@user,R.RequesterUserID,N'69002',N'EDIT')=1)
AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1 WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1 AND UE.UserID<>@user)
AND NOT EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.UserID=@user AND UE.IsActive=1)
ORDER BY E.FullName,E.EmployeeID;
""",db);
        q.Parameters.AddWithValue("@company",CompanyId); q.Parameters.AddWithValue("@id",id); q.Parameters.AddWithValue("@user",UserId);
        var employees = new List<object>(); await using var r=await q.ExecuteReaderAsync(ct);
        while(await r.ReadAsync(ct)) employees.Add(new { employeeId=r.GetInt64(0),name=r.GetString(1),nickname=r.GetString(2),department=r.GetString(3) });
        return Ok(new { employees });
    }

    [HttpPost("{id:long}/submit")]
    public async Task<IActionResult> Submit(long id, [FromBody] SubmitInput? input, CancellationToken ct)
        => await ResolveAndSubmit(id, input, false, ct);

    [HttpPost("{id:long}/withdraw")]
    public async Task<IActionResult> Withdraw(long id, CancellationToken ct)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, "69002", "EDIT", ct)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        await using var check = new SqlCommand("""
SELECT COUNT(*) FROM dbo.TDAPPurchaseRequest R WITH(UPDLOCK,HOLDLOCK)
WHERE R.CompanyID=@company AND R.RequestID=@id AND R.RequesterUserID=@user AND R.StatusCode='SUBMITTED'
AND dbo.LaooMenuDataAccessAllowed(@company,@user,R.RequesterUserID,N'69002',N'EDIT')=1
AND EXISTS (SELECT 1 FROM dbo.TDSTPurchaseApprovalCandidate C WHERE C.CompanyID=R.CompanyID AND C.RequestID=R.RequestID AND C.StepNo=1 AND C.Decision IS NULL)
AND NOT EXISTS (SELECT 1 FROM dbo.TDSTPurchaseApprovalCandidate C WHERE C.CompanyID=R.CompanyID AND C.RequestID=R.RequestID AND C.Decision IS NOT NULL)
""", db, tx);
        check.Parameters.AddWithValue("@company", CompanyId); check.Parameters.AddWithValue("@id", id); check.Parameters.AddWithValue("@user", UserId);
        if (Convert.ToInt32(await check.ExecuteScalarAsync(ct)) != 1) return Conflict(new { message = "ย้อนกลับไม่ได้ เอกสารต้องรออนุมัติขั้นแรกและยังไม่มีผู้อนุมัติ" });
        var instance = await SpecialApprovalInstanceStore.LockActiveAsync(db, tx, CompanyId, "69002", id, ct);
        if (instance is not null) await SpecialApprovalInstanceStore.CloseAsync(db, tx, CompanyId, "69002", id, instance, "CANCELLED", ct);
        await using var update = new SqlCommand("DELETE dbo.TDSTPurchaseApprovalCandidate WHERE CompanyID=@company AND RequestID=@id; UPDATE dbo.TDAPPurchaseRequest SET StatusCode='DRAFT',UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND RequestID=@id; INSERT dbo.TDSTPurchaseApprovalHistory(CompanyID,RequestID,EventCode,ActorUserID) VALUES(@company,@id,'WITHDRAW',@user)", db, tx);
        update.Parameters.AddWithValue("@company", CompanyId); update.Parameters.AddWithValue("@id", id); update.Parameters.AddWithValue("@user", UserId);
        await update.ExecuteNonQueryAsync(ct); await tx.CommitAsync(ct);
        return Ok(new { statusCode = "DRAFT" });
    }

    [HttpPost("{id:long}/preview")]
    public async Task<IActionResult> Preview(long id, [FromBody] SubmitInput? input, CancellationToken ct)
        => await ResolveAndSubmit(id, input, true, ct);

    private async Task<IActionResult> ResolveAndSubmit(long id, SubmitInput? input, bool previewOnly, CancellationToken ct)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, "69002", "EDIT", ct)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        if (!await CompanyApprovalAvailability.IsEnabledAsync(db, tx, CompanyId, "69002", ct)) return Conflict(new { message = "ไม่ได้เปิดใช้งานการอนุมัติ" });
        await using (var scope = new SqlCommand("SELECT dbo.LaooMenuDataAccessAllowed(@company,@user,@user,N'69002',N'EDIT')", db, tx))
        {
            scope.Parameters.AddWithValue("@company", CompanyId); scope.Parameters.AddWithValue("@user", UserId);
            if (!Convert.ToBoolean(await scope.ExecuteScalarAsync(ct))) return Forbid();
        }
        await using var header = new SqlCommand("SELECT RequesterUserID,StatusCode FROM dbo.TDAPPurchaseRequest WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND RequestID=@id", db, tx);
        header.Parameters.AddWithValue("@company", CompanyId); header.Parameters.AddWithValue("@id", id);
        await using (var reader = await header.ExecuteReaderAsync(ct))
        {
            if (!await reader.ReadAsync(ct)) return NotFound();
            if (reader.GetInt64(0) != UserId) return Forbid();
            if (reader.GetString(1) != "DRAFT") return Conflict(new { message = "เอกสารต้องเป็นแบบร่างก่อนส่งอนุมัติ" });
        }
        bool retaining;
        await using(var retainedQuery=new SqlCommand("SELECT RestartMode FROM dbo.TDSTPurchaseApprovalReturn WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND RequestID=@id AND IsEditing=1",db,tx))
        { retainedQuery.Parameters.AddWithValue("@company",CompanyId);retainedQuery.Parameters.AddWithValue("@id",id);retaining=Convert.ToString(await retainedQuery.ExecuteScalarAsync(ct))=="CONTINUE"; }
        await using var cfg = new SqlCommand("""
SELECT C.PatternCode,C.PatternType,C.LevelsUp,COALESCE(C.LevelOrderMethod,O.OrderMethod,'SEQUENCE')
FROM dbo.TDSTMenuApprovalAssignment A JOIN dbo.TDSTApprovalPatternCatalog C ON C.CompanyID=A.CompanyID AND C.PatternCode=A.PatternCode
LEFT JOIN dbo.TDSTCompanyApprovalLevelOrder O ON O.CompanyID=A.CompanyID WHERE A.CompanyID=@company AND A.MenuCode='69002'
""", db, tx);
        cfg.Parameters.AddWithValue("@company", CompanyId);
        string pattern, type, order; int levels;
        await using (var r = await cfg.ExecuteReaderAsync(ct))
        {
            if (!await r.ReadAsync(ct))
            {
                if (!retaining) return Conflict(new { message = "ยังไม่ได้กำหนดรูปแบบอนุมัติ" });
                pattern="RETAINED"; type="RETAINED"; levels=0; order="SEQUENCE";
            }
            else { pattern = retaining ? "RETAINED" : r.GetString(0); type = retaining ? "RETAINED" : r.GetString(1); levels = r.IsDBNull(2) ? 0 : r.GetInt32(2); order = retaining ? "SEQUENCE" : r.GetString(3); }
        }
        IReadOnlyList<ApprovalPositionResolver.Stage> stages;
        IReadOnlyList<SpecialApprovalPlan.Segment>? specialSegments = null;
        bool hasPersonal = false;
        var specialSegmentIndex = 0;
        try
        {
            var personal = retaining ? null : await PersonalApprovalResolver.ReadAsync(db, tx, CompanyId, UserId, "69002", ct);
            hasPersonal = personal is not null;
            if (retaining)
            {
                var active=await SpecialApprovalInstanceStore.LockActiveAsync(db,tx,CompanyId,"69002",id,ct);
                if(active is not null) { specialSegments=active.Definition.Segments; order=active.Definition.LevelOrderMethod; specialSegmentIndex=active.SegmentIndex; }
                var rows=new List<(int Step,string Condition,string Position,long Employee)>();
                await using var retained=new SqlCommand("""
SELECT C.StepNo,C.ConditionCode,C.PositionCode,C.EmployeeID,
CASE WHEN E.IsActive=1 AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1 WHERE UE.CompanyID=C.CompanyID AND UE.EmployeeID=C.EmployeeID AND UE.IsActive=1) THEN 1 ELSE 0 END
FROM dbo.TDSTPurchaseApprovalCandidate C LEFT JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID
WHERE C.CompanyID=@company AND C.RequestID=@id AND C.Decision IS NULL ORDER BY C.StepNo,C.PositionCode,C.EmployeeID
""",db,tx);
                retained.Parameters.AddWithValue("@company",CompanyId);retained.Parameters.AddWithValue("@id",id);
                await using var reader=await retained.ExecuteReaderAsync(ct);
                while(await reader.ReadAsync(ct)) { if(reader.GetInt32(4)!=1) throw new InvalidOperationException("ผู้อนุมัติเดิมไม่พร้อมใช้งาน กรุณาติดต่อผู้ดูแลระบบ"); rows.Add((reader.GetInt32(0),reader.GetString(1),reader.GetString(2),reader.GetInt64(3))); }
                stages=rows.GroupBy(x=>(x.Step,x.Condition)).Select(g=>new ApprovalPositionResolver.Stage(g.Key.Step,g.Key.Condition,g.GroupBy(x=>x.Position).Select(p=>new ApprovalPositionResolver.Position(p.Key,"",p.Select(x=>x.Employee).ToArray())).ToArray())).ToArray();
            }
            else if (personal is not null)
                stages = personal.Select((e, i) => new ApprovalPositionResolver.Stage(i + 1, "ANY", [new("employee:" + e, "", [e])])).ToArray();
            else if (type == "LEVEL")
            {
                var ids = await ApprovalLevelResolver.ResolveAsync(db, tx, CompanyId, UserId, levels, order, ct);
                stages = ids.Select((e, i) => new ApprovalPositionResolver.Stage(i + 1, "ANY", [new("employee:" + e, "", [e])])).ToArray();
            }
            else if (type is "POSITION" or "SPECIFIC") stages = await ApprovalPositionResolver.ResolveAsync(db, tx, CompanyId, UserId, pattern, ct);
            else if (type == "MANUAL")
            {
                var ids = input?.EmployeeIds;
                if (previewOnly && (ids is null || ids.Count == 0)) return Ok(new { manualRequired = true, hasPersonal = false });
                if (ids is null || ids.Count == 0 || ids.Count > 100 || ids.Any(x => x <= 0) || ids.Distinct().Count() != ids.Count)
                    return BadRequest(new { message="กรุณาเลือกผู้อนุมัติที่ไม่ซ้ำกัน" });
                foreach (var employee in ids)
                {
                    await using var valid = new SqlCommand("""
SELECT COUNT_BIG(*) FROM dbo.TDADEmployee E WHERE E.CompanyID=@company AND E.EmployeeID=@employee AND E.IsActive=1
AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1 WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1 AND UE.UserID<>@owner)
AND NOT EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1 AND UE.UserID=@owner)
""",db,tx);
                    valid.Parameters.AddWithValue("@company",CompanyId); valid.Parameters.AddWithValue("@employee",employee); valid.Parameters.AddWithValue("@owner",UserId);
                    if (Convert.ToInt64(await valid.ExecuteScalarAsync(ct)) != 1) return Conflict(new { message="ผู้อนุมัติบางคนไม่สามารถใช้งานได้ กรุณาเลือกใหม่" });
                }
                stages = ids.Select((e, i) => new ApprovalPositionResolver.Stage(i + 1, "ANY", [new("employee:" + e, "", [e])])).ToArray();
            }
            else if (type == "SPECIAL")
            {
                specialSegments = await SpecialApprovalConfigurationStore.ReadAsync(db, tx, CompanyId, pattern, ct);
                var preview = new SpecialApprovalInstanceStore.Instance(0, 0, 0, null,
                    new SpecialApprovalSnapshot.Snapshot(1, specialSegments, order));
                stages = await PurchaseSpecialApprovalResolver.ResolveAsync(db, tx, CompanyId, id, UserId, preview, 1, ct);
            }
            else return Conflict(new { message = "รูปแบบอนุมัตินี้ยังไม่รองรับสำหรับใบแจ้งความต้องการสินค้า" });
            if (stages.Count == 0 || stages.Any(s => s.Positions.Count == 0 || s.Positions.Any(p => p.Employees.Count == 0)))
                return Conflict(new { message = "ไม่พบผู้อนุมัติครบทุกลำดับ กรุณาตรวจสอบการตั้งค่า" });
        }
        catch (InvalidOperationException ex) { return Conflict(new { message = ex.Message }); }
        var routeKey = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(
            System.Text.Json.JsonSerializer.SerializeToUtf8Bytes(new { stages, specialSegments, order, pattern, type })));
        if (previewOnly)
        {
            var recipients = new List<object>();
            foreach (var stage in stages) foreach (var position in stage.Positions) foreach (var employee in position.Employees)
            {
                await using var name = new SqlCommand("SELECT FullName FROM dbo.TDADEmployee WHERE CompanyID=@company AND EmployeeID=@employee AND IsActive=1",db,tx);
                name.Parameters.AddWithValue("@company",CompanyId); name.Parameters.AddWithValue("@employee",employee);
                var label=Convert.ToString(await name.ExecuteScalarAsync(ct));
                if (label is null) return Conflict(new { message="ไม่พบผู้อนุมัติ กรุณาตรวจสอบการตั้งค่า" });
                recipients.Add(new { step=stage.Number, positionCode=position.Code, employeeId=employee, name=label, condition=stage.Condition });
            }
            var futureSegments = new List<object>();
            if (specialSegments is not null)
                for (var i=specialSegmentIndex+1;i<specialSegments.Count;i++)
                {
                    var segment=specialSegments[i]; var labels=new List<string>();
                    if(segment.Type==SpecialApprovalPlan.Kind.Employee)
                        foreach(var person in segment.Employees)
                        {
                            await using var name=new SqlCommand("SELECT FullName FROM dbo.TDADEmployee WHERE CompanyID=@company AND EmployeeID=@employee",db,tx);
                            name.Parameters.AddWithValue("@company",CompanyId); name.Parameters.AddWithValue("@employee",person);
                            labels.Add(Convert.ToString(await name.ExecuteScalarAsync(ct)) ?? "ไม่พบข้อมูลพนักงาน");
                        }
                    else if(segment.Type==SpecialApprovalPlan.Kind.Position)
                        foreach(var code in segment.Positions)
                        {
                            await using var position=new SqlCommand("SELECT TOP(1) Name FROM dbo.TDSTMaster WHERE OwnerType=N'C' AND ISNULL(OwnerPartnerID,0)=0 AND OwnerCompanyID=@company AND MasterGroupCode=N'008' AND MasterCode=@code",db,tx);
                            position.Parameters.AddWithValue("@company",CompanyId); position.Parameters.AddWithValue("@code",code);
                            labels.Add(Convert.ToString(await position.ExecuteScalarAsync(ct)) ?? code);
                        }
                    else labels.Add($"ตามผู้บังคับบัญชาขึ้นไป {segment.LevelsUp} ระดับ จากผู้อนุมัติคนสุดท้ายของขั้นก่อนหน้า");
                    futureSegments.Add(new { segment=i+1, labels, condition=segment.Condition });
                }
            return Ok(new { manualRequired=false, hasPersonal, routeKey, recipients, futureSegments });
        }
        if (string.IsNullOrEmpty(input?.RouteKey) || input.RouteKey != routeKey)
            return Conflict(new { message="สายอนุมัติเปลี่ยนแปลง กรุณาตรวจสอบและยืนยันใหม่" });
        if (specialSegments is not null && !retaining)
        {
            await SpecialApprovalInstanceStore.CreateAsync(db,tx,CompanyId,"69002",id,UserId,specialSegments,order,ct);
            var instance = await SpecialApprovalInstanceStore.LockActiveAsync(db,tx,CompanyId,"69002",id,ct)
                ?? throw new InvalidOperationException("ไม่พบสายอนุมัติที่สร้างไว้");
            await SpecialApprovalInstanceStore.SetSegmentEndAsync(db,tx,CompanyId,"69002",id,instance,stages[^1].Number,ct);
        }
        if (!retaining)
        foreach (var stage in stages)
        foreach (var position in stage.Positions)
        foreach (var employee in position.Employees)
        {
            await using var insert = new SqlCommand("INSERT dbo.TDSTPurchaseApprovalCandidate(CompanyID,RequestID,StepNo,PositionCode,EmployeeID,ConditionCode) VALUES(@company,@id,@step,@position,@employee,@condition)", db, tx);
            insert.Parameters.AddWithValue("@company", CompanyId); insert.Parameters.AddWithValue("@id", id); insert.Parameters.AddWithValue("@step", stage.Number);
            insert.Parameters.AddWithValue("@position", position.Code); insert.Parameters.AddWithValue("@employee", employee); insert.Parameters.AddWithValue("@condition", stage.Condition);
            await insert.ExecuteNonQueryAsync(ct);
        }
        await using var update = new SqlCommand("UPDATE dbo.TDAPPurchaseRequest SET StatusCode='SUBMITTED',UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND RequestID=@id AND RequesterUserID=@user AND StatusCode='DRAFT'; INSERT dbo.TDSTPurchaseApprovalHistory(CompanyID,RequestID,EventCode,ActorUserID) VALUES(@company,@id,'SUBMITTED',@user)", db, tx);
        update.Parameters.AddWithValue("@company", CompanyId); update.Parameters.AddWithValue("@id", id); update.Parameters.AddWithValue("@user", UserId);
        await update.ExecuteNonQueryAsync(ct);
        await using(var clearReturn=new SqlCommand("DELETE dbo.TDSTPurchaseApprovalReturn WHERE CompanyID=@company AND RequestID=@id",db,tx)) {clearReturn.Parameters.AddWithValue("@company",CompanyId);clearReturn.Parameters.AddWithValue("@id",id);await clearReturn.ExecuteNonQueryAsync(ct);}
        await PurchaseApprovalNotification.EnqueueAsync(db,tx,CompanyId,id,UserId,ct);
        await tx.CommitAsync(ct);
        return Ok(new { requestId = id, statusCode = "SUBMITTED" });
    }

    [HttpGet("inbox")]
    public async Task<IActionResult> Inbox(CancellationToken ct)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, "69002", "VIEW", ct)) return Forbid();
        await using var q = new SqlCommand("""
SELECT DISTINCT R.RequestID,R.RequestNo,COALESCE(U.DisplayName,U.Username,N''),C.StepNo,C.PositionCode,H.CreatedAt,
 R.CreateDate,COALESCE(Dep.NameTH,N''),COALESCE(Owner.FullName,Creator.DisplayName,Creator.Username,N''),COALESCE(Owner.NickName,N'')
FROM dbo.TDAPPurchaseRequest R JOIN dbo.TDSTPurchaseApprovalCandidate C ON C.CompanyID=R.CompanyID AND C.RequestID=R.RequestID
JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=C.CompanyID AND UE.EmployeeID=C.EmployeeID AND UE.IsActive=1 AND UE.UserID=@user
JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID AND E.IsActive=1
JOIN dbo.TDADUser U ON U.CompanyID=R.CompanyID AND U.UserID=R.RequesterUserID
LEFT JOIN dbo.TDADUser Creator ON Creator.CompanyID=R.CompanyID AND Creator.UserID=R.CreateBy
OUTER APPLY (SELECT TOP(1) Emp.FullName,Emp.NickName,Emp.DepartmentOrgUnitID FROM dbo.TDADUserEmployee Link
 JOIN dbo.TDADEmployee Emp ON Emp.CompanyID=Link.CompanyID AND Emp.EmployeeID=Link.EmployeeID
 WHERE Link.CompanyID=R.CompanyID AND Link.UserID=R.CreateBy AND Link.IsActive=1
 ORDER BY Emp.IsActive DESC,Emp.EmployeeID) Owner
LEFT JOIN dbo.TDADOrganizationUnit Dep ON Dep.CompanyID=R.CompanyID AND Dep.OrgUnitID=COALESCE(R.DepartmentID,Owner.DepartmentOrgUnitID)
OUTER APPLY (SELECT TOP(1) X.CreatedAt FROM dbo.TDSTPurchaseApprovalHistory X
 WHERE X.CompanyID=R.CompanyID AND X.RequestID=R.RequestID AND X.EventCode='SUBMITTED'
 ORDER BY X.HistoryID DESC) H
WHERE R.CompanyID=@company AND R.StatusCode='SUBMITTED' AND R.RequesterUserID<>@user AND C.Decision IS NULL
AND C.StepNo=(SELECT MIN(X.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate X WHERE X.CompanyID=C.CompanyID AND X.RequestID=C.RequestID AND X.Decision IS NULL)
ORDER BY R.RequestID,C.StepNo,C.PositionCode
""",db);
        q.Parameters.AddWithValue("@company", CompanyId); q.Parameters.AddWithValue("@user", UserId);
        var items = new List<object>(); await using var r=await q.ExecuteReaderAsync(ct);
        while(await r.ReadAsync(ct)) items.Add(new { id=r.GetInt64(0), number=r.GetString(1), requesterName=r.GetString(2), step=r.GetInt32(3), positionCode=r.GetString(4), submittedAt=r.IsDBNull(5)?(DateTime?)null:DateTime.SpecifyKind(r.GetDateTime(5),DateTimeKind.Utc), createdAt=r.IsDBNull(6)?(DateTime?)null:DateTime.SpecifyKind(r.GetDateTime(6),DateTimeKind.Utc), department=r.GetString(7), ownerName=r.GetString(8), ownerNickname=r.GetString(9) });
        return Ok(new { items });
    }

    [HttpGet("my-pending")]
    public async Task<IActionResult> MyPending(CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(CompanyId<=0 || UserId<=0 || !await CompanyProjectPermission.IsAllowedAsync(db,User,"69002","VIEW",ct)) return Forbid();
        var canEdit=await CompanyProjectPermission.IsAllowedAsync(db,User,"69002","EDIT",ct);
        await using var q=new SqlCommand("""
SELECT R.RequestID,R.RequestNo,R.StatusCode,H.Reason,H.CreatedAt,COALESCE(U.DisplayName,U.Username,N''),
COALESCE(S.AllowCancel,CONVERT(bit,0)),dbo.LaooMenuDataAccessAllowed(@company,@user,R.RequesterUserID,N'69002',N'EDIT'),
R.CreateDate,Submitted.CreatedAt,Approvers.Names
FROM dbo.TDAPPurchaseRequest R
OUTER APPLY(SELECT TOP(1) X.Reason,X.CreatedAt,X.ActorUserID FROM dbo.TDSTPurchaseApprovalHistory X
 WHERE X.CompanyID=R.CompanyID AND X.RequestID=R.RequestID AND X.EventCode IN ('RETURN','HOLD','CANCEL') ORDER BY X.HistoryID DESC) H
LEFT JOIN dbo.TDADUser U ON U.CompanyID=R.CompanyID AND U.UserID=H.ActorUserID
LEFT JOIN dbo.TDSTMenuApprovalSwitch S ON S.CompanyID=R.CompanyID AND S.MenuCode='69002'
OUTER APPLY (SELECT TOP(1) X.CreatedAt FROM dbo.TDSTPurchaseApprovalHistory X WHERE X.CompanyID=R.CompanyID AND X.RequestID=R.RequestID AND X.EventCode='SUBMITTED' ORDER BY X.HistoryID DESC) Submitted
OUTER APPLY (SELECT STRING_AGG(CONVERT(nvarchar(max),E.FullName),N', ') Names FROM dbo.TDSTPurchaseApprovalCandidate C JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID WHERE C.CompanyID=R.CompanyID AND C.RequestID=R.RequestID AND C.Decision IS NULL AND C.StepNo=(SELECT MIN(C2.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate C2 WHERE C2.CompanyID=C.CompanyID AND C2.RequestID=C.RequestID AND C2.Decision IS NULL)) Approvers
WHERE R.CompanyID=@company AND R.RequesterUserID=@user AND R.StatusCode IN ('SUBMITTED','RETURNED','HOLD','CANCELLED')
AND dbo.LaooMenuDataAccessAllowed(@company,@user,R.RequesterUserID,N'69002',N'VIEW')=1 ORDER BY H.CreatedAt DESC,R.RequestID DESC
""",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@user",UserId);
        var items=new List<object>(); await using var r=await q.ExecuteReaderAsync(ct);
        while(await r.ReadAsync(ct)) { var status=r.GetString(2);var editable=canEdit && Convert.ToBoolean(r.GetValue(7));
            items.Add(new { id=r.GetInt64(0),number=r.GetString(1),status=status=="SUBMITTED"?"PENDING":status,reason=r.IsDBNull(3)?null:r.GetString(3),actionAt=r.IsDBNull(4)?(DateTime?)null:DateTime.SpecifyKind(r.GetDateTime(4),DateTimeKind.Utc),actionBy=r.GetString(5),createdAt=DateTime.SpecifyKind(r.GetDateTime(8),DateTimeKind.Utc),submittedAt=r.IsDBNull(9)?(DateTime?)null:DateTime.SpecifyKind(r.GetDateTime(9),DateTimeKind.Utc),approverName=r.IsDBNull(10)?null:r.GetString(10),canResume=editable && status=="HOLD",canReopen=editable && status=="RETURNED",canCancel=editable && r.GetBoolean(6) && status=="HOLD" }); }
        await r.CloseAsync();
        await using var waiting = new SqlCommand("""
SELECT R.RequestID,R.RequestNo,R.CreateDate,D.DetailID,D.ItemText
FROM dbo.TDAPPurchaseRequest R
JOIN dbo.TDAPPurchaseRequestDetail D ON D.RequestID=R.RequestID
JOIN dbo.TDSTDocumentWork W ON W.CompanyID=R.CompanyID AND W.MenuCode='69002' AND W.DocumentID=R.RequestID
OUTER APPLY (SELECT J.value FROM OPENJSON(W.StateJson,'$.Tasks') J WHERE TRY_CONVERT(bigint,J.[key])=D.DetailID) T
CROSS APPLY (SELECT COALESCE(T.value,W.StateJson) StateJson) S
WHERE R.CompanyID=@company AND R.RequesterUserID=@user AND R.StatusCode='APPROVED'
AND dbo.LaooMenuDataAccessAllowed(@company,@user,R.RequesterUserID,N'69002',N'VIEW')=1
AND EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationPostApprovalEvent E WHERE E.CompanyID=R.CompanyID AND E.MenuCode='69002' AND E.EventCode='ACKNOWLEDGED')
AND NOT EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationPostApprovalEvent E WHERE E.CompanyID=R.CompanyID AND E.MenuCode='69002' AND E.EventCode='REQUESTER_CLOSE')
AND JSON_VALUE(S.StateJson,'$.Status')='COMPLETED'
AND NOT EXISTS(SELECT 1 FROM OPENJSON(S.StateJson,'$.Done') J WHERE J.value='ACKNOWLEDGED')
ORDER BY R.RequestID DESC,D.DetailID
""",db);
        waiting.Parameters.AddWithValue("@company",CompanyId);waiting.Parameters.AddWithValue("@user",UserId);
        await using var pending=await waiting.ExecuteReaderAsync(ct);
        while(await pending.ReadAsync(ct)) items.Add(new { id=pending.GetInt64(0), number=pending.GetString(1), status="WAITING_ACKNOWLEDGEMENT", createdAt=DateTime.SpecifyKind(pending.GetDateTime(2),DateTimeKind.Utc), taskId=pending.GetInt64(3), taskName=pending.GetString(4) });
        return Ok(new {items});
    }

    [HttpGet("my-returned-work")]
    public async Task<IActionResult> MyReturnedWork(CancellationToken ct)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, "69003", "VIEW", ct)) return Forbid();
        await using var q = new SqlCommand("""
SELECT R.RequestID,R.RequestNo,R.CreateDate,D.DetailID,D.ItemText,H.Remark,H.CreatedAt
FROM dbo.TDAPPurchaseRequest R
JOIN dbo.TDAPPurchaseRequestDetail D ON D.RequestID=R.RequestID
JOIN dbo.TDSTDocumentWork W ON W.CompanyID=R.CompanyID AND W.MenuCode='69002' AND W.DocumentID=R.RequestID
CROSS APPLY dbo.PurchasingQueueItems(@company,@user,R.RequestID) Q
OUTER APPLY (SELECT J.value FROM OPENJSON(W.StateJson,'$.Tasks') J WHERE TRY_CONVERT(bigint,J.[key])=D.DetailID) T
CROSS APPLY (SELECT COALESCE(T.value,W.StateJson) StateJson) S
OUTER APPLY (SELECT TOP(1) X.Remark,X.CreatedAt FROM dbo.TDSTDocumentWorkHistory X WHERE X.CompanyID=R.CompanyID AND X.MenuCode='69002' AND X.DocumentID=R.RequestID AND X.EventCode IN ('RETURNED','REQUESTER_RETURN') AND TRY_CONVERT(bigint,JSON_VALUE(X.StateJson,'$.TaskId'))=D.DetailID ORDER BY X.Revision DESC) H
WHERE R.CompanyID=@company AND R.StatusCode='APPROVED' AND Q.DetailID=D.DetailID AND Q.OwnerID=@user
AND JSON_VALUE(S.StateJson,'$.Status')='RETURNED'
ORDER BY R.RequestID DESC,D.DetailID
""", db);
        q.Parameters.AddWithValue("@company", CompanyId); q.Parameters.AddWithValue("@user", UserId);
        var items = new List<object>(); await using var r = await q.ExecuteReaderAsync(ct);
        while (await r.ReadAsync(ct)) items.Add(new { id=r.GetInt64(0),number=r.GetString(1),createdAt=DateTime.SpecifyKind(r.GetDateTime(2),DateTimeKind.Utc),taskId=r.GetInt64(3),taskName=r.GetString(4),status="WORK_RETURNED",reason=r.IsDBNull(5)?null:r.GetString(5),actionAt=r.IsDBNull(6)?(DateTime?)null:DateTime.SpecifyKind(r.GetDateTime(6),DateTimeKind.Utc) });
        return Ok(new { items });
    }

    [HttpGet("{id:long}/detail")]
    public async Task<IActionResult> Detail(long id, CancellationToken ct)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, "69002", "VIEW", ct)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        await using var q = new SqlCommand("""
SELECT R.RequestNo,R.RequestDate,R.Remark,COALESCE((SELECT S.AllowHold FROM dbo.TDSTMenuApprovalSwitch S WHERE S.CompanyID=R.CompanyID AND S.MenuCode='69002'),CONVERT(bit,0)),
COALESCE((SELECT S.AllowReturn FROM dbo.TDSTMenuApprovalSwitch S WHERE S.CompanyID=R.CompanyID AND S.MenuCode='69002'),CONVERT(bit,0)),
COALESCE((SELECT S.ReturnRestartMode FROM dbo.TDSTMenuApprovalSwitch S WHERE S.CompanyID=R.CompanyID AND S.MenuCode='69002'),'RESTART'),
(SELECT MIN(X.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate X WHERE X.CompanyID=R.CompanyID AND X.RequestID=R.RequestID AND X.Decision IS NULL),R.PreviousPONo,R.PreviousPRNo,Eligible.PositionCode,Div.NameTH,Dep.NameTH,
COALESCE((SELECT S.AllowCancel FROM dbo.TDSTMenuApprovalSwitch S WHERE S.CompanyID=R.CompanyID AND S.MenuCode='69002'),CONVERT(bit,0))
FROM dbo.TDAPPurchaseRequest R WITH(UPDLOCK,HOLDLOCK)
OUTER APPLY (SELECT TOP(1) E.DivisionOrgUnitID,E.DepartmentOrgUnitID
 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID
 WHERE UE.CompanyID=R.CompanyID AND UE.UserID=R.RequesterUserID
 ORDER BY UE.IsActive DESC,E.IsActive DESC,E.EmployeeID) Requester
LEFT JOIN dbo.TDADOrganizationUnit Div ON Div.CompanyID=R.CompanyID AND Div.OrgUnitID=COALESCE(R.DivisionID,Requester.DivisionOrgUnitID)
LEFT JOIN dbo.TDADOrganizationUnit Dep ON Dep.CompanyID=R.CompanyID AND Dep.OrgUnitID=COALESCE(R.DepartmentID,Requester.DepartmentOrgUnitID)
CROSS APPLY (SELECT TOP (1) C.PositionCode FROM dbo.TDSTPurchaseApprovalCandidate C
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=C.CompanyID AND UE.EmployeeID=C.EmployeeID AND UE.UserID=@user AND UE.IsActive=1
 JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID AND E.IsActive=1
 WHERE C.CompanyID=R.CompanyID AND C.RequestID=R.RequestID AND C.Decision IS NULL
 AND C.StepNo=(SELECT MIN(X.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate X WHERE X.CompanyID=C.CompanyID AND X.RequestID=C.RequestID AND X.Decision IS NULL) ORDER BY C.PositionCode) Eligible
WHERE R.CompanyID=@company AND R.RequestID=@id AND R.StatusCode='SUBMITTED' AND R.RequesterUserID<>@user;
SELECT D.DetailID,D.ItemText,D.Quantity,D.EstimatedMin,D.EstimatedMax,D.Remark,D.NeededDate,D.UrgencyLevel,
D.ReferenceUrl1,D.ReferenceUrl2,D.ReferenceUrl3,D.PreviousPONo,D.PreviousPRNo,D.Vendor1Name,D.Vendor1CreditDays,D.Vendor1Remark,D.Vendor2Name,D.Vendor2CreditDays,D.Vendor2Remark,D.Vendor1Phone,D.Vendor2Phone
FROM dbo.TDAPPurchaseRequestDetail D WHERE D.RequestID=@id ORDER BY D.SortOrder,D.DetailID;
SELECT A.DetailID,A.AttachmentID,A.FileName FROM dbo.TDAPPurchaseRequestAttachment A WHERE A.RequestID=@id ORDER BY A.AttachmentID;
""", db,tx);
        q.Parameters.AddWithValue("@company", CompanyId); q.Parameters.AddWithValue("@id", id); q.Parameters.AddWithValue("@user", UserId);
        await using var r = await q.ExecuteReaderAsync(ct);
        if (!await r.ReadAsync(ct)) return NotFound();
        var number = r.GetString(0); var date = r.GetDateTime(1).ToString("yyyy-MM-dd"); var remark = r.IsDBNull(2) ? null : r.GetString(2); var canHold=r.GetBoolean(3); var canReturn=r.GetBoolean(4); var returnRestartMode=r.GetString(5); var step=r.GetInt32(6);var previousPoNo=r.IsDBNull(7)?null:r.GetString(7);var previousPrNo=r.IsDBNull(8)?null:r.GetString(8);
        var positionCode = r.GetString(9);
        var divisionName = r.IsDBNull(10) ? null : r.GetString(10);
        var departmentName = r.IsDBNull(11) ? null : r.GetString(11);
        var canCancel = r.GetBoolean(12);
        var details = new List<object>();
        await r.NextResultAsync(ct);
        while (await r.ReadAsync(ct)) details.Add(new { detailId=r.GetInt64(0), itemText=r.GetString(1), quantity=r.IsDBNull(2)?(decimal?)null:r.GetDecimal(2),
            estimatedMin=r.IsDBNull(3)?(decimal?)null:r.GetDecimal(3), estimatedMax=r.IsDBNull(4)?(decimal?)null:r.GetDecimal(4),
            remark=r.IsDBNull(5)?null:r.GetString(5), neededDate=r.IsDBNull(6)?null:r.GetDateTime(6).ToString("yyyy-MM-dd"), urgencyLevel=r.GetByte(7),
            referenceUrl1=r.IsDBNull(8)?null:r.GetString(8),referenceUrl2=r.IsDBNull(9)?null:r.GetString(9),referenceUrl3=r.IsDBNull(10)?null:r.GetString(10),previousPoNo=r.IsDBNull(11)?null:r.GetString(11),previousPrNo=r.IsDBNull(12)?null:r.GetString(12),
            vendor1Name=r.IsDBNull(13)?null:r.GetString(13),vendor1CreditDays=r.IsDBNull(14)?(int?)null:r.GetInt32(14),vendor1Remark=r.IsDBNull(15)?null:r.GetString(15),vendor2Name=r.IsDBNull(16)?null:r.GetString(16),vendor2CreditDays=r.IsDBNull(17)?(int?)null:r.GetInt32(17),vendor2Remark=r.IsDBNull(18)?null:r.GetString(18),vendor1Phone=r.IsDBNull(19)?null:r.GetString(19),vendor2Phone=r.IsDBNull(20)?null:r.GetString(20) });
        var attachments = new List<object>(); await r.NextResultAsync(ct);
        while (await r.ReadAsync(ct)) attachments.Add(new { detailId=r.GetInt64(0), attachmentId=r.GetInt64(1), name=r.GetString(2) });
        await r.CloseAsync(); await tx.CommitAsync(ct);
        return Ok(new { requestId=id, positionCode, divisionName, departmentName, statusCode="SUBMITTED", requestNo=number, requestDate=date, remark, previousPoNo, previousPrNo, details, attachments, canHold, canCancel, canReturn, returnRestartMode, step });
    }

    [HttpGet("{id:long}/attachments/{attachmentId:long}")]
    public async Task<IActionResult> Attachment(long id, long attachmentId, CancellationToken ct)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, "69002", "VIEW", ct)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        await using var q = new SqlCommand("""
SELECT A.StoredPath,A.FileName,A.ContentType FROM dbo.TDAPPurchaseRequest R WITH(UPDLOCK,HOLDLOCK)
JOIN dbo.TDAPPurchaseRequestAttachment A ON A.RequestID=R.RequestID AND A.AttachmentID=@attachment
WHERE R.CompanyID=@company AND R.RequestID=@id AND R.StatusCode='SUBMITTED' AND R.RequesterUserID<>@user
AND EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalCandidate C
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=C.CompanyID AND UE.EmployeeID=C.EmployeeID AND UE.UserID=@user AND UE.IsActive=1
 JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID AND E.IsActive=1
 WHERE C.CompanyID=R.CompanyID AND C.RequestID=R.RequestID AND C.Decision IS NULL
 AND C.StepNo=(SELECT MIN(X.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate X WHERE X.CompanyID=C.CompanyID AND X.RequestID=C.RequestID AND X.Decision IS NULL))
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId); q.Parameters.AddWithValue("@id",id); q.Parameters.AddWithValue("@user",UserId); q.Parameters.AddWithValue("@attachment",attachmentId);
        string stored,name,type;
        await using(var reader=await q.ExecuteReaderAsync(ct)) { if(!await reader.ReadAsync(ct)) return NotFound(); stored=reader.GetString(0); name=reader.GetString(1); type=reader.GetString(2); }
        var webRoot=environment.WebRootPath ?? Path.Combine(environment.ContentRootPath,"wwwroot");
        var root=Path.GetFullPath(Path.Combine(webRoot,"uploads","purchasing",CompanyId.ToString(),id.ToString()))+Path.DirectorySeparatorChar;
        var full=Path.GetFullPath(Path.Combine(webRoot,stored.Replace('/',Path.DirectorySeparatorChar)));
        if(!full.StartsWith(root,OperatingSystem.IsWindows()?StringComparison.OrdinalIgnoreCase:StringComparison.Ordinal) || !System.IO.File.Exists(full)) return NotFound();
        var bytes=await System.IO.File.ReadAllBytesAsync(full,ct); await tx.CommitAsync(ct);
        return Ok(new { name,contentType=type,base64=Convert.ToBase64String(bytes) });
    }

    [HttpGet("{id:long}/action-info")]
    public async Task<IActionResult> ActionInfo(long id,CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(CompanyId<=0 || UserId<=0 || !await CompanyProjectPermission.IsAllowedAsync(db,User,"69002","VIEW",ct)) return Forbid();
        var canEdit=await CompanyProjectPermission.IsAllowedAsync(db,User,"69002","EDIT",ct);
        await using var q=new SqlCommand("""
SELECT R.StatusCode,COALESCE(S.AllowCancel,CONVERT(bit,0)),COALESCE(S.AllowHold,CONVERT(bit,0)),dbo.LaooMenuDataAccessAllowed(@company,@user,R.RequesterUserID,N'69002',N'EDIT'),COALESCE(S.AllowReturn,CONVERT(bit,0)),R.RequesterUserID,COALESCE(S.ReturnRestartMode,'RESTART')
FROM dbo.TDAPPurchaseRequest R LEFT JOIN dbo.TDSTMenuApprovalSwitch S ON S.CompanyID=R.CompanyID AND S.MenuCode='69002'
WHERE R.CompanyID=@company AND R.RequestID=@id AND dbo.LaooMenuDataAccessAllowed(@company,@user,R.RequesterUserID,N'69002',N'VIEW')=1
""",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@id",id);q.Parameters.AddWithValue("@user",UserId);
        await using var r=await q.ExecuteReaderAsync(ct);if(!await r.ReadAsync(ct))return NotFound();
        var status=r.GetString(0);var cancel=r.GetBoolean(1);var hold=r.GetBoolean(2);canEdit=canEdit && Convert.ToBoolean(r.GetValue(3));
        return Ok(new {canReturn=canEdit && r.GetBoolean(4) && r.GetInt64(5)!=UserId && status=="SUBMITTED",returnRestartMode=r.GetString(6),canResume=canEdit && status=="HOLD",canReopen=canEdit && status=="RETURNED",canCancel=canEdit && cancel && (status is "DRAFT" or "RETURNED" or "SUBMITTED" or "HOLD"),canHold=canEdit && hold && (status is "DRAFT" or "RETURNED" or "SUBMITTED")});
    }

    [HttpGet("{id:long}/timeline")]
    public async Task<IActionResult> Timeline(long id,CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(CompanyId<=0 || UserId<=0) return Forbid();
        var sourceView = await CompanyProjectPermission.IsAllowedAsync(db,User,"69002","VIEW",ct);
        var queueView = await CompanyProjectPermission.IsAllowedAsync(db,User,"69003","VIEW",ct);
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using var auth=new SqlCommand("""
SELECT R.StatusCode FROM dbo.TDAPPurchaseRequest R WITH(UPDLOCK,HOLDLOCK)
WHERE R.CompanyID=@company AND R.RequestID=@id AND
 ((@queue=1 AND EXISTS (SELECT 1 FROM dbo.PurchasingQueueItems(@company,@user,R.RequestID))) OR (@source=1 AND ((dbo.LaooMenuDataAccessAllowed(@company,@user,R.RequesterUserID,N'69002',N'VIEW')=1)
 OR (R.StatusCode='SUBMITTED' AND EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalCandidate C
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=C.CompanyID AND UE.EmployeeID=C.EmployeeID AND UE.UserID=@user AND UE.IsActive=1
 JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID AND E.IsActive=1
 WHERE C.CompanyID=R.CompanyID AND C.RequestID=R.RequestID AND C.Decision IS NULL
 AND C.StepNo=(SELECT MIN(X.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate X WHERE X.CompanyID=C.CompanyID AND X.RequestID=C.RequestID AND X.Decision IS NULL))))))
""",db,tx);
        auth.Parameters.AddWithValue("@queue",queueView); auth.Parameters.AddWithValue("@source",sourceView); auth.Parameters.AddWithValue("@company",CompanyId);auth.Parameters.AddWithValue("@id",id);auth.Parameters.AddWithValue("@user",UserId);
        var status=await auth.ExecuteScalarAsync(ct) as string;if(status is null)return NotFound();
        DateTime? createdAt = null;
        string? ownerName = null;
        await using (var creator = new SqlCommand("""
SELECT R.CreateDate,COALESCE(NULLIF(E.FullName,N''),NULLIF(U.DisplayName,N''),U.Username)
FROM dbo.TDAPPurchaseRequest R LEFT JOIN dbo.TDADUser U ON U.CompanyID=R.CompanyID AND U.UserID=R.CreateBy
OUTER APPLY (SELECT TOP(1) P.FullName FROM dbo.TDADUserEmployee UE
 JOIN dbo.TDADEmployee P ON P.CompanyID=UE.CompanyID AND P.EmployeeID=UE.EmployeeID
 WHERE UE.CompanyID=R.CompanyID AND UE.UserID=R.CreateBy
 ORDER BY UE.IsActive DESC,P.IsActive DESC,P.EmployeeID) E
WHERE R.CompanyID=@company AND R.RequestID=@id
""",db,tx))
        {
            creator.Parameters.AddWithValue("@company",CompanyId);
            creator.Parameters.AddWithValue("@id",id);
            await using var r=await creator.ExecuteReaderAsync(ct);
            if(await r.ReadAsync(ct)) {
                createdAt=r.IsDBNull(0)?null:DateTime.SpecifyKind(r.GetDateTime(0),DateTimeKind.Utc);
                ownerName=r.IsDBNull(1)?null:r.GetString(1);
            }
        }
        string? patternName;
        await using (var pattern = new SqlCommand("""
SELECT C.PatternName FROM dbo.TDSTMenuApprovalAssignment A
JOIN dbo.TDSTApprovalPatternCatalog C ON C.CompanyID=A.CompanyID AND C.PatternCode=A.PatternCode
WHERE A.CompanyID=@company AND A.MenuCode=N'69002'
""", db, tx))
        {
            pattern.Parameters.AddWithValue("@company", CompanyId);
            patternName = await pattern.ExecuteScalarAsync(ct) as string;
        }
        var steps=new List<object>();
        await using(var q=new SqlCommand("""
SELECT C.StepNo,C.PositionCode,C.EmployeeID,COALESCE(E.FullName,N''),C.ConditionCode,C.Decision,C.DecidedAt,C.Reason
FROM dbo.TDSTPurchaseApprovalCandidate C LEFT JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID
WHERE C.CompanyID=@company AND C.RequestID=@id ORDER BY C.StepNo,C.PositionCode,C.EmployeeID
""",db,tx)) {
            q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@id",id);
            await using var r=await q.ExecuteReaderAsync(ct);while(await r.ReadAsync(ct))steps.Add(new {step=r.GetInt32(0),positionCode=r.GetString(1),employeeId=r.GetInt64(2),name=r.GetString(3),condition=r.GetString(4),decision=r.IsDBNull(5)?null:r.GetString(5),at=r.IsDBNull(6)?(DateTime?)null:DateTime.SpecifyKind(r.GetDateTime(6),DateTimeKind.Utc),reason=r.IsDBNull(7)?null:r.GetString(7)});
        }
        var history=new List<object>();
        await using(var q=new SqlCommand("""
SELECT H.EventCode,H.StepNo,H.ActorUserID,H.Reason,H.CreatedAt,
       COALESCE(NULLIF(CASE WHEN S.EmployeeNameDisplay='NICK' THEN E.NickName
           WHEN S.EmployeeNameDisplay='BOTH' AND NULLIF(E.NickName,N'') IS NOT NULL AND NULLIF(E.FullName,N'') IS NOT NULL THEN E.FullName + N' (' + E.NickName + N')'
           ELSE E.FullName END,N''),NULLIF(E.NickName,N''),NULLIF(U.DisplayName,N''),U.Username,N'-'),
       CASE WHEN H.EventCode NOT IN ('APPROVED','REJECTED','SKIPPED') AND H.ActorUserID<>R.RequesterUserID AND EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalHistory X WHERE X.CompanyID=H.CompanyID AND X.RequestID=H.RequestID AND X.EventCode='SUBMITTED' AND X.HistoryID<=H.HistoryID) THEN R.RequesterUserID END,
       COALESCE(NULLIF(O.DisplayName,N''),O.Username)
FROM dbo.TDSTPurchaseApprovalHistory H
JOIN dbo.TDAPPurchaseRequest R ON R.CompanyID=H.CompanyID AND R.RequestID=H.RequestID
LEFT JOIN dbo.TDADUser O ON O.CompanyID=R.CompanyID AND O.UserID=R.RequesterUserID
LEFT JOIN dbo.TDADUser U ON U.CompanyID=H.CompanyID AND U.UserID=H.ActorUserID
OUTER APPLY (SELECT TOP(1) P.FullName,P.NickName FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee P ON P.CompanyID=UE.CompanyID AND P.EmployeeID=UE.EmployeeID WHERE UE.CompanyID=H.CompanyID AND UE.UserID=H.ActorUserID ORDER BY UE.IsActive DESC,P.IsActive DESC,P.EmployeeID) E
OUTER APPLY (SELECT TOP(1) EmployeeNameDisplay FROM dbo.TDSTCompanySetUp WHERE CompanyID=H.CompanyID AND OwnerType='C' AND IsActive=1) S
WHERE H.CompanyID=@company AND H.RequestID=@id ORDER BY H.HistoryID
""",db,tx)) {
            q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@id",id);
            await using var r=await q.ExecuteReaderAsync(ct);while(await r.ReadAsync(ct)) history.Add(new {eventCode=r.GetString(0),step=r.IsDBNull(1)?(int?)null:r.GetInt32(1),actorUserId=r.GetInt64(2),reason=r.IsDBNull(3)?null:r.GetString(3),at=DateTime.SpecifyKind(r.GetDateTime(4),DateTimeKind.Utc),actorName=r.GetString(5),onBehalfOf=r.IsDBNull(6)?null:(r.IsDBNull(7)?r.GetInt64(6).ToString():r.GetString(7))});
        }
        var futureSegments=new List<object>();
        var special=await SpecialApprovalInstanceStore.LockActiveAsync(db,tx,CompanyId,"69002",id,ct);
        if(special is not null) for(var i=special.SegmentIndex+1;i<special.Definition.Segments.Count;i++) {
            var segment=special.Definition.Segments[i];var labels=new List<string>();
            if(segment.Type==SpecialApprovalPlan.Kind.Level) labels.Add($"ตามผู้บังคับบัญชาขึ้นไป {segment.LevelsUp} ระดับ จากผู้อนุมัติคนสุดท้ายของขั้นก่อนหน้า");
            else if(segment.Type==SpecialApprovalPlan.Kind.Position) foreach(var code in segment.Positions) {
                await using var q=new SqlCommand("SELECT TOP(1) Name FROM dbo.TDSTMaster WHERE OwnerType=N'C' AND ISNULL(OwnerPartnerID,0)=0 AND OwnerCompanyID=@company AND MasterGroupCode=N'008' AND MasterCode=@code",db,tx);
                q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@code",code);labels.Add(Convert.ToString(await q.ExecuteScalarAsync(ct)) ?? code);
            } else foreach(var employee in segment.Employees) {
                await using var q=new SqlCommand("SELECT FullName FROM dbo.TDADEmployee WHERE CompanyID=@company AND EmployeeID=@employee",db,tx);
                q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@employee",employee);labels.Add(Convert.ToString(await q.ExecuteScalarAsync(ct)) ?? "ไม่พบข้อมูลพนักงาน");
            }
            futureSegments.Add(new {segment=i+1,condition=segment.Condition,labels});
        }
        var archived=new List<(long Id,string Steps,DateTime At,string? Special,int? Index)>();
        await using(var q=new SqlCommand("SELECT ArchiveID,StepsJson,ArchivedAt,SpecialDefinitionJson,SegmentIndex FROM dbo.TDSTPurchaseApprovalRouteArchive WHERE CompanyID=@company AND RequestID=@id ORDER BY ArchiveID",db,tx)) {
            q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@id",id);
            await using var r=await q.ExecuteReaderAsync(ct);while(await r.ReadAsync(ct)) archived.Add((r.GetInt64(0),r.GetString(1),r.GetDateTime(2),r.IsDBNull(3)?null:r.GetString(3),r.IsDBNull(4)?null:r.GetInt32(4)));
        }
        var previousRoutes=new List<object>();
        foreach(var route in archived) {
            var oldFuture=new List<object>();
            if(route.Special is not null) {
                var snapshot=SpecialApprovalSnapshot.Read(route.Special);
                for(var i=(route.Index ?? 0)+1;i<snapshot.Segments.Count;i++) {
                    var segment=snapshot.Segments[i];var labels=new List<string>();
                    if(segment.Type==SpecialApprovalPlan.Kind.Level) labels.Add($"ตามผู้บังคับบัญชาขึ้นไป {segment.LevelsUp} ระดับ จากผู้อนุมัติคนสุดท้ายของขั้นก่อนหน้า");
                    else if(segment.Type==SpecialApprovalPlan.Kind.Position) foreach(var code in segment.Positions) {
                        await using var q=new SqlCommand("SELECT TOP(1) Name FROM dbo.TDSTMaster WHERE OwnerType=N'C' AND ISNULL(OwnerPartnerID,0)=0 AND OwnerCompanyID=@company AND MasterGroupCode=N'008' AND MasterCode=@code",db,tx);
                        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@code",code);labels.Add(Convert.ToString(await q.ExecuteScalarAsync(ct)) ?? code);
                    } else foreach(var employee in segment.Employees) {
                        await using var q=new SqlCommand("SELECT FullName FROM dbo.TDADEmployee WHERE CompanyID=@company AND EmployeeID=@employee",db,tx);
                        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@employee",employee);labels.Add(Convert.ToString(await q.ExecuteScalarAsync(ct)) ?? "ไม่พบข้อมูลพนักงาน");
                    }
                    oldFuture.Add(new {segment=i+1,condition=segment.Condition,labels});
                }
            }
            previousRoutes.Add(new {archiveId=route.Id,steps=System.Text.Json.JsonSerializer.Deserialize<System.Text.Json.JsonElement>(route.Steps),archivedAt=route.At,futureSegments=oldFuture});
        }
        await tx.CommitAsync(ct);
        string? previewNotice = null;
        var isPreview = false;
        if (status == "DRAFT" && steps.Count == 0)
        {
            // A draft has no submitted snapshot yet. Resolve the current policy
            // using the same validation and permissions as the submission preview.
            var preview = await ResolveAndSubmit(id, null, true, ct);
            if (preview is OkObjectResult { Value: not null } ok)
            {
                var data = System.Text.Json.JsonSerializer.SerializeToElement(ok.Value);
                if (data.TryGetProperty("manualRequired", out var manual) && manual.ValueKind == System.Text.Json.JsonValueKind.True)
                    previewNotice = "เลือกรายชื่อผู้อนุมัติเมื่อส่งเอกสาร";
                else
                {
                    if (data.TryGetProperty("recipients", out var recipients))
                        foreach (var item in recipients.EnumerateArray()) steps.Add(item.Clone());
                    if (data.TryGetProperty("futureSegments", out var future))
                        foreach (var item in future.EnumerateArray()) futureSegments.Add(item.Clone());
                    isPreview = true;
                    previewNotice = "สายตัวอย่างตามการตั้งค่าปัจจุบัน อาจเปลี่ยนก่อนส่งอนุมัติ";
                }
            }
            else if (preview is ObjectResult { Value: not null } error)
            {
                var data = System.Text.Json.JsonSerializer.SerializeToElement(error.Value);
                previewNotice = data.TryGetProperty("message", out var message) ? message.GetString() : "ไม่สามารถแสดงสายตัวอย่างได้";
            }
            else previewNotice = "ไม่สามารถแสดงสายตัวอย่างได้ โปรดตรวจสอบสิทธิ์และการตั้งค่า";
        }
        return Ok(new {statusCode=status,createdAt,ownerName,patternName=string.IsNullOrWhiteSpace(patternName) ? "ยังไม่กำหนด" : status == "DRAFT" ? patternName : patternName + " (การตั้งค่าปัจจุบัน)",steps,history,futureSegments,previousRoutes,isPreview,previewNotice});
    }

    [HttpPost("{id:long}/action")]
    public async Task<IActionResult> DocumentAction(long id, DocumentActionInput input, CancellationToken ct)
    {
        var action=input?.Action?.Trim().ToUpperInvariant(); var reason=input?.Reason?.Trim();
        if (action is not ("HOLD" or "RESUME" or "CANCEL" or "RETURN" or "REOPEN")) return BadRequest(new { message="การดำเนินการไม่ถูกต้อง" });
        if (action is "HOLD" or "CANCEL" or "RETURN" && (string.IsNullOrWhiteSpace(reason) || reason.Length>500)) return BadRequest(new { message="กรุณาระบุเหตุผลไม่เกิน 500 ตัวอักษร" });
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(CompanyId<=0 || UserId<=0 || !await CompanyProjectPermission.IsAllowedAsync(db,User,"69002","VIEW",ct)) return Forbid();
        var canEdit = await CompanyProjectPermission.IsAllowedAsync(db,User,"69002","EDIT",ct);
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        if (action is not ("RESUME" or "REOPEN") && !await CompanyApprovalAvailability.IsEnabledAsync(db,tx,CompanyId,"69002",ct))
            return Conflict(new { message="ระบบอนุมัติของเอกสารนี้ปิดใช้งาน" });
        await using var read=new SqlCommand("""
SELECT R.RequesterUserID,R.StatusCode,COALESCE(S.AllowHold,CONVERT(bit,0)),COALESCE(S.AllowCancel,CONVERT(bit,0)),
CASE WHEN EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalCandidate C
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=C.CompanyID AND UE.EmployeeID=C.EmployeeID AND UE.UserID=@user AND UE.IsActive=1
 JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID AND E.IsActive=1
 WHERE C.CompanyID=R.CompanyID AND C.RequestID=R.RequestID AND C.Decision IS NULL
 AND C.StepNo=(SELECT MIN(X.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate X WHERE X.CompanyID=C.CompanyID AND X.RequestID=C.RequestID AND X.Decision IS NULL)) THEN 1 ELSE 0 END,
 COALESCE(S.AllowReturn,CONVERT(bit,0)),COALESCE(S.ReturnRestartMode,'RESTART'),
 (SELECT MIN(X.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate X WHERE X.CompanyID=R.CompanyID AND X.RequestID=R.RequestID AND X.Decision IS NULL)
FROM dbo.TDAPPurchaseRequest R WITH(UPDLOCK,HOLDLOCK) LEFT JOIN dbo.TDSTMenuApprovalSwitch S ON S.CompanyID=R.CompanyID AND S.MenuCode='69002'
WHERE R.CompanyID=@company AND R.RequestID=@id
""",db,tx);
        read.Parameters.AddWithValue("@company",CompanyId);read.Parameters.AddWithValue("@id",id);read.Parameters.AddWithValue("@user",UserId);
        long owner;string status,returnPolicy;bool allowHold,allowCancel,isApprover,allowReturn;int? step;
        await using(var r=await read.ExecuteReaderAsync(ct)) { if(!await r.ReadAsync(ct))return NotFound();owner=r.GetInt64(0);status=r.GetString(1);allowHold=r.GetBoolean(2);allowCancel=r.GetBoolean(3);isApprover=Convert.ToInt32(r.GetValue(4))==1;allowReturn=r.GetBoolean(5);returnPolicy=r.GetString(6);step=r.IsDBNull(7)?null:r.GetInt32(7); }
        bool scopedEditor = false;
        if (canEdit)
        {
            await using var scope = new SqlCommand("SELECT CASE WHEN dbo.LaooMenuDataAccessAllowed(@company,@user,@owner,N'69002',N'VIEW')=1 AND dbo.LaooMenuDataAccessAllowed(@company,@user,@owner,N'69002',N'EDIT')=1 THEN 1 ELSE 0 END",db,tx);
            scope.Parameters.AddWithValue("@company",CompanyId); scope.Parameters.AddWithValue("@user",UserId); scope.Parameters.AddWithValue("@owner",owner);
            scopedEditor = Convert.ToBoolean(await scope.ExecuteScalarAsync(ct));
        }
        if (action=="HOLD" && (!allowHold || !((scopedEditor && status is ("DRAFT" or "RETURNED" or "SUBMITTED")) || (status=="SUBMITTED" && isApprover)))) return Conflict(new { message="ไม่สามารถพักเอกสารนี้ได้" });
        if (action=="RESUME" && (status!="HOLD" || !scopedEditor)) return Conflict(new { message="เฉพาะผู้จัดทำปลดพักเอกสารได้" });
        if (action=="CANCEL" && (!allowCancel || !((scopedEditor && status is ("DRAFT" or "RETURNED" or "SUBMITTED" or "HOLD")) || (owner!=UserId && status=="SUBMITTED" && isApprover)))) return Conflict(new { message="ไม่สามารถยกเลิกเอกสารนี้ได้" });
        if (action=="RETURN" && (!allowReturn || status!="SUBMITTED" || !(isApprover || (owner!=UserId && scopedEditor)) || step is null)) return Conflict(new { message="ไม่สามารถตีกลับเอกสารนี้ได้" });
        if (action=="REOPEN" && (status!="RETURNED" || !scopedEditor)) return Conflict(new { message="เฉพาะผู้จัดทำดำเนินการเอกสารตีกลับได้" });
        if (owner==UserId && !scopedEditor) return Forbid();
        if (action=="RETURN")
        {
            var mode=step==1?"RESTART":returnPolicy=="CHOOSE"?input?.ReturnRestartMode?.Trim().ToUpperInvariant():returnPolicy;
            if(mode is not ("RESTART" or "CONTINUE")) return BadRequest(new { message="กรุณาเลือกวิธีส่งอนุมัติใหม่" });
            await using var saveReturn=new SqlCommand("DELETE dbo.TDSTPurchaseApprovalReturn WHERE CompanyID=@company AND RequestID=@id; INSERT dbo.TDSTPurchaseApprovalReturn(CompanyID,RequestID,StepNo,RestartMode) VALUES(@company,@id,@step,@mode)",db,tx);
            saveReturn.Parameters.AddWithValue("@company",CompanyId);saveReturn.Parameters.AddWithValue("@id",id);saveReturn.Parameters.AddWithValue("@step",step!.Value);saveReturn.Parameters.AddWithValue("@mode",mode);await saveReturn.ExecuteNonQueryAsync(ct);
        }
        if (action=="REOPEN")
        {
            await using var ret=new SqlCommand("SELECT RestartMode FROM dbo.TDSTPurchaseApprovalReturn WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND RequestID=@id",db,tx);
            ret.Parameters.AddWithValue("@company",CompanyId);ret.Parameters.AddWithValue("@id",id);var mode=Convert.ToString(await ret.ExecuteScalarAsync(ct));
            if (mode is not ("RESTART" or "CONTINUE")) return Conflict(new { message="ไม่พบข้อมูลการตีกลับ กรุณาติดต่อผู้ดูแลระบบ" });
            if(mode=="RESTART") {
                var instance=await SpecialApprovalInstanceStore.LockActiveAsync(db,tx,CompanyId,"69002",id,ct);
                if(instance is not null) await SpecialApprovalInstanceStore.CloseAsync(db,tx,CompanyId,"69002",id,instance,"RETURNED",ct);
                await using(var archive=new SqlCommand("""
INSERT dbo.TDSTPurchaseApprovalRouteArchive(CompanyID,RequestID,StepsJson,SpecialDefinitionJson,SegmentIndex,ArchivedBy)
SELECT @company,@id,(SELECT C.StepNo AS step,C.PositionCode AS positionCode,C.EmployeeID AS employeeId,
 COALESCE(E.FullName,N'') AS name,C.ConditionCode AS condition,C.Decision AS decision,C.DecidedAt AS at,C.Reason AS reason
 FROM dbo.TDSTPurchaseApprovalCandidate C LEFT JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID
 WHERE C.CompanyID=@company AND C.RequestID=@id ORDER BY C.StepNo,C.PositionCode,C.EmployeeID FOR JSON PATH,INCLUDE_NULL_VALUES),@definition,@segment,@user
WHERE EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalCandidate WHERE CompanyID=@company AND RequestID=@id)
""",db,tx)) {archive.Parameters.AddWithValue("@company",CompanyId);archive.Parameters.AddWithValue("@id",id);archive.Parameters.AddWithValue("@user",UserId);archive.Parameters.AddWithValue("@definition",instance is null?DBNull.Value:SpecialApprovalSnapshot.Create(instance.Definition.Segments,instance.Definition.LevelOrderMethod));archive.Parameters.AddWithValue("@segment",(object?)instance?.SegmentIndex ?? DBNull.Value);await archive.ExecuteNonQueryAsync(ct);}
                await using var clear=new SqlCommand("DELETE dbo.TDSTPurchaseApprovalCandidate WHERE CompanyID=@company AND RequestID=@id",db,tx);
                clear.Parameters.AddWithValue("@company",CompanyId);clear.Parameters.AddWithValue("@id",id);await clear.ExecuteNonQueryAsync(ct);
            }
            await using var mark=new SqlCommand("UPDATE dbo.TDSTPurchaseApprovalReturn SET IsEditing=1 WHERE CompanyID=@company AND RequestID=@id",db,tx);
            mark.Parameters.AddWithValue("@company",CompanyId);mark.Parameters.AddWithValue("@id",id);await mark.ExecuteNonQueryAsync(ct);
        }
        string? prior=null;
        if(action=="HOLD") {
            await using var saveHold=new SqlCommand("DELETE dbo.TDSTPurchaseApprovalHold WHERE CompanyID=@company AND RequestID=@id; INSERT dbo.TDSTPurchaseApprovalHold(CompanyID,RequestID,PreviousStatus) VALUES(@company,@id,@status)",db,tx);
            saveHold.Parameters.AddWithValue("@company",CompanyId);saveHold.Parameters.AddWithValue("@id",id);saveHold.Parameters.AddWithValue("@status",status);await saveHold.ExecuteNonQueryAsync(ct);
        }
        if(action=="RESUME") {
            await using var readHold=new SqlCommand("SELECT PreviousStatus FROM dbo.TDSTPurchaseApprovalHold WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND RequestID=@id",db,tx);
            readHold.Parameters.AddWithValue("@company",CompanyId);readHold.Parameters.AddWithValue("@id",id);prior=Convert.ToString(await readHold.ExecuteScalarAsync(ct));
            if(prior is not ("DRAFT" or "RETURNED" or "SUBMITTED"))return Conflict(new {message="ไม่พบสถานะก่อนพักเอกสาร กรุณาติดต่อผู้ดูแลระบบ"});
        }
        var next=action=="HOLD"?"HOLD":action=="RESUME"?prior!:action=="RETURN"?"RETURNED":action=="REOPEN"?"DRAFT":"CANCELLED";
        await using var update=new SqlCommand("UPDATE dbo.TDAPPurchaseRequest SET StatusCode=@status,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND RequestID=@id; INSERT dbo.TDSTPurchaseApprovalHistory(CompanyID,RequestID,EventCode,ActorUserID,Reason,StepNo) VALUES(@company,@id,@action,@user,@reason,@step)",db,tx);
        update.Parameters.AddWithValue("@company",CompanyId);update.Parameters.AddWithValue("@id",id);update.Parameters.AddWithValue("@user",UserId);update.Parameters.AddWithValue("@status",next);update.Parameters.AddWithValue("@action",action);update.Parameters.AddWithValue("@reason",(object?)reason ?? DBNull.Value);update.Parameters.AddWithValue("@step",(object?)step ?? DBNull.Value);
        await update.ExecuteNonQueryAsync(ct);
        if(action is "RESUME" or "CANCEL") {await using var clearHold=new SqlCommand("DELETE dbo.TDSTPurchaseApprovalHold WHERE CompanyID=@company AND RequestID=@id",db,tx);clearHold.Parameters.AddWithValue("@company",CompanyId);clearHold.Parameters.AddWithValue("@id",id);await clearHold.ExecuteNonQueryAsync(ct);}
        if(action=="CANCEL") {var special=await SpecialApprovalInstanceStore.LockActiveAsync(db,tx,CompanyId,"69002",id,ct);if(special is not null)await SpecialApprovalInstanceStore.CloseAsync(db,tx,CompanyId,"69002",id,special,"CANCELLED",ct);}
        if(action is "RETURN" or "HOLD" or "CANCEL") await PurchaseApprovalNotification.EnqueueActionAsync(db,tx,CompanyId,id,UserId,action,ct);
        if(action=="RESUME" && next=="SUBMITTED") await PurchaseApprovalNotification.EnqueueAsync(db,tx,CompanyId,id,UserId,ct);
        await tx.CommitAsync(ct);return Ok(new {statusCode=next});
    }

    [HttpPost("{id:long}/decision")]
    public async Task<IActionResult> Decide(long id, DecisionInput input, CancellationToken ct)
    {
        if (input.Step <= 0 || string.IsNullOrWhiteSpace(input.PositionCode) || (!input.Approve && (string.IsNullOrWhiteSpace(input.Reason) || input.Reason.Length > 500)))
            return BadRequest(new { message = "กรุณาระบุลำดับและเหตุผลให้ถูกต้อง" });
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, "69002", "VIEW", ct)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        if (!await CompanyApprovalAvailability.IsEnabledAsync(db,tx,CompanyId,"69002",ct,includeDisabledMenu:true)) return Forbid();
        await using var q = new SqlCommand("""
SELECT TOP(1) C.EmployeeID,C.ConditionCode
FROM dbo.TDAPPurchaseRequest R WITH(UPDLOCK,HOLDLOCK)
JOIN dbo.TDSTPurchaseApprovalCandidate C WITH(UPDLOCK,HOLDLOCK) ON C.CompanyID=R.CompanyID AND C.RequestID=R.RequestID
JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=C.CompanyID AND UE.EmployeeID=C.EmployeeID AND UE.UserID=@user AND UE.IsActive=1
JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID AND E.IsActive=1
WHERE R.CompanyID=@company AND R.RequestID=@id AND R.StatusCode='SUBMITTED' AND R.RequesterUserID<>@user
AND C.StepNo=@step AND C.PositionCode=@position AND C.Decision IS NULL
AND C.StepNo=(SELECT MIN(X.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate X WHERE X.CompanyID=C.CompanyID AND X.RequestID=C.RequestID AND X.Decision IS NULL)
ORDER BY C.EmployeeID
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId); q.Parameters.AddWithValue("@id",id); q.Parameters.AddWithValue("@user",UserId);
        q.Parameters.AddWithValue("@step",input.Step); q.Parameters.AddWithValue("@position",input.PositionCode);
        long employee; string condition;
        await using(var reader=await q.ExecuteReaderAsync(ct))
        {
            if (!await reader.ReadAsync(ct)) return Conflict(new { message="รายการนี้ไม่อยู่ในลำดับอนุมัติของคุณแล้ว" });
            employee=reader.GetInt64(0); condition=reader.GetString(1);
        }
        await using var update = new SqlCommand("""
UPDATE dbo.TDSTPurchaseApprovalCandidate SET Decision=CASE WHEN EmployeeID=@employee THEN @decision ELSE 'SKIPPED' END,
 DecisionBy=@user,DecidedAt=SYSUTCDATETIME(),Reason=@reason
WHERE CompanyID=@company AND RequestID=@id AND StepNo=@step AND PositionCode=@position AND Decision IS NULL;
IF @decision='APPROVED' AND @condition='ANY'
 UPDATE dbo.TDSTPurchaseApprovalCandidate SET Decision='SKIPPED',DecisionBy=@user,DecidedAt=SYSUTCDATETIME()
 WHERE CompanyID=@company AND RequestID=@id AND StepNo=@step AND Decision IS NULL;
INSERT dbo.TDSTPurchaseApprovalHistory(CompanyID,RequestID,EventCode,StepNo,ActorUserID,EmployeeID,PositionCode,Reason)
 VALUES(@company,@id,@decision,@step,@user,@employee,@position,@reason);
UPDATE dbo.TDAPPurchaseRequest SET StatusCode=CASE WHEN @decision='REJECTED' THEN 'REJECTED'
 WHEN EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalCandidate WHERE CompanyID=@company AND RequestID=@id AND Decision IS NULL) THEN 'SUBMITTED'
 ELSE 'APPROVED' END, UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND RequestID=@id;
SELECT StatusCode FROM dbo.TDAPPurchaseRequest WHERE CompanyID=@company AND RequestID=@id;
""",db,tx);
        foreach (SqlParameter p in q.Parameters) update.Parameters.AddWithValue(p.ParameterName,p.Value);
        update.Parameters.AddWithValue("@employee",employee); update.Parameters.AddWithValue("@condition",condition);
        update.Parameters.AddWithValue("@decision",input.Approve ? "APPROVED" : "REJECTED"); update.Parameters.AddWithValue("@reason",(object?)input.Reason?.Trim() ?? DBNull.Value);
        var status=Convert.ToString(await update.ExecuteScalarAsync(ct));
        var special = await SpecialApprovalInstanceStore.LockActiveAsync(db,tx,CompanyId,"69002",id,ct);
        if (special is not null)
        {
            if (!input.Approve)
                await SpecialApprovalInstanceStore.CloseAsync(db,tx,CompanyId,"69002",id,special,"REJECTED",ct);
            else if (input.Step == special.SegmentEndStep)
            {
                await using var pending = new SqlCommand("SELECT COUNT(*) FROM dbo.TDSTPurchaseApprovalCandidate WHERE CompanyID=@company AND RequestID=@id AND StepNo=@step AND Decision IS NULL",db,tx);
                pending.Parameters.AddWithValue("@company",CompanyId); pending.Parameters.AddWithValue("@id",id); pending.Parameters.AddWithValue("@step",input.Step);
                if (Convert.ToInt32(await pending.ExecuteScalarAsync(ct)) == 0)
                {
                    await SpecialApprovalInstanceStore.AdvanceAsync(db,tx,CompanyId,"69002",id,special,input.Step,employee,ct);
                    if (special.SegmentIndex + 1 < special.Definition.Segments.Count)
                    {
                        var next = special with { SegmentIndex=special.SegmentIndex+1, SegmentEndStep=0, FinalApproverEmployeeId=employee };
                        await using var owner = new SqlCommand("SELECT RequesterUserID FROM dbo.TDAPPurchaseRequest WHERE CompanyID=@company AND RequestID=@id",db,tx);
                        owner.Parameters.AddWithValue("@company",CompanyId); owner.Parameters.AddWithValue("@id",id);
                        var ownerId = Convert.ToInt64(await owner.ExecuteScalarAsync(ct));
                        IReadOnlyList<ApprovalPositionResolver.Stage> stages;
                        try { stages = await PurchaseSpecialApprovalResolver.ResolveAsync(db,tx,CompanyId,id,ownerId,next,input.Step+1,ct); }
                        catch (InvalidOperationException ex) { return Conflict(new {message=ex.Message}); }
                        foreach(var stage in stages) foreach(var position in stage.Positions) foreach(var candidate in position.Employees)
                        {
                            await using var insert = new SqlCommand("INSERT dbo.TDSTPurchaseApprovalCandidate(CompanyID,RequestID,StepNo,PositionCode,EmployeeID,ConditionCode) VALUES(@company,@id,@step,@position,@employee,@condition)",db,tx);
                            insert.Parameters.AddWithValue("@company",CompanyId); insert.Parameters.AddWithValue("@id",id); insert.Parameters.AddWithValue("@step",stage.Number);
                            insert.Parameters.AddWithValue("@position",position.Code); insert.Parameters.AddWithValue("@employee",candidate); insert.Parameters.AddWithValue("@condition",stage.Condition);
                            await insert.ExecuteNonQueryAsync(ct);
                        }
                        await SpecialApprovalInstanceStore.SetSegmentEndAsync(db,tx,CompanyId,"69002",id,next,stages[^1].Number,ct);
                        await using var reset = new SqlCommand("UPDATE dbo.TDAPPurchaseRequest SET StatusCode='SUBMITTED' WHERE CompanyID=@company AND RequestID=@id",db,tx);
                        reset.Parameters.AddWithValue("@company",CompanyId); reset.Parameters.AddWithValue("@id",id); await reset.ExecuteNonQueryAsync(ct);
                        status="SUBMITTED";
                    }
                }
            }
        }
        if (input.Approve && status == "SUBMITTED")
            await PurchaseApprovalNotification.EnqueueAsync(db,tx,CompanyId,id,UserId,ct);
        if (status is "APPROVED" or "REJECTED")
            await PurchaseApprovalNotification.EnqueueActionAsync(db,tx,CompanyId,id,UserId,status,ct);
        if(status=="APPROVED") await PostApprovalWorkflow.BeginAsync(db,tx,CompanyId,"69002",id,UserId,null,ct);
        await tx.CommitAsync(ct);
        return Ok(new { statusCode=status });
    }
}
