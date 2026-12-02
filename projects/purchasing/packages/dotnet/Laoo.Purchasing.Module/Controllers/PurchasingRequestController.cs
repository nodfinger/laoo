using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using System.Data;
using System.Globalization;
using System.Text.Json.Serialization;
using Microsoft.AspNetCore.Authorization;
using Laoo.Shared.Contracts;

namespace LaooPurchasingModule.Controllers;

[ApiController, Authorize]
[Route("api/purchasing/requests")]
public sealed class PurchasingRequestController(IConfiguration configuration, IWebHostEnvironment environment) : ControllerBase
{
    private string ConnectionString => configuration.GetConnectionString("LaooDatabase") ?? throw new InvalidOperationException("LaooDatabase is not configured.");

    [HttpGet("approval-configuration")]
    public async Task<IActionResult> ApprovalConfiguration(CancellationToken token = default)
    {
        if (!TryScope(out var company, out var user)) return Forbid();
        await using var db = new SqlConnection(ConnectionString); await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("""
SELECT COALESCE(S.IsEnabled,CONVERT(bit,1)),PC.PatternType
FROM (SELECT @company CompanyID) X
LEFT JOIN dbo.TDSTMenuApprovalSwitch S ON S.CompanyID=X.CompanyID AND S.MenuCode=N'69002'
LEFT JOIN dbo.TDSTMenuApprovalAssignment A ON A.CompanyID=X.CompanyID AND A.MenuCode=N'69002'
LEFT JOIN dbo.TDSTApprovalPatternCatalog PC ON PC.CompanyID=A.CompanyID AND PC.PatternCode=A.PatternCode;
""", db);
        Add(q, "@company", SqlDbType.BigInt, company);
        await using var r = await q.ExecuteReaderAsync(token);
        if (!await r.ReadAsync(token)) return Ok(new { configured = false, immediate = false });
        var enabled = r.GetBoolean(0);
        var configured = !r.IsDBNull(1);
        await r.CloseAsync();
        var immediate = await ImmediateApprovalPolicy.IsSelectedAsync(db,null,company,"69002",user,token);
        return Ok(new { configured = configured || immediate, enabled, immediate });
    }

    [HttpGet]
    public async Task<IActionResult> List([FromQuery] string? search, [FromQuery] long? divisionId, [FromQuery] long? departmentId, [FromQuery] long? requesterId, [FromQuery] int page = 1, [FromQuery] int pageSize = 20, [FromQuery] bool approvedOnly = false, [FromQuery] bool ownOnly = false, [FromQuery] bool responsibleQueue = false, CancellationToken token = default)
    {
        if (!TryScope(out var company, out var user)) return Forbid();
        page = Math.Max(1, page); pageSize = Math.Clamp(pageSize, 1, 100);
        await using var db = new SqlConnection(ConnectionString); await db.OpenAsync(token);
        if (responsibleQueue)
        {
            if (!await CompanyMenuAccess.IsAllowedAsync(db, User, "69003", "VIEW", token)) return Forbid();

        }
        if (responsibleQueue) approvedOnly = true;
        if (!responsibleQueue && !await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "VIEW", token)) return Forbid();
        await using var acknowledgementQuery = new SqlCommand("SELECT CASE WHEN EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationPostApprovalEvent WHERE CompanyID=@company AND MenuCode='69002' AND EventCode='ACKNOWLEDGED') AND NOT EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationPostApprovalEvent WHERE CompanyID=@company AND MenuCode='69002' AND EventCode='REQUESTER_CLOSE') THEN 1 ELSE 0 END", db);
        acknowledgementQuery.Parameters.AddWithValue("@company", company);
        var acknowledgementEnabled = Convert.ToInt32(await acknowledgementQuery.ExecuteScalarAsync(token)) == 1;
        var canDelete = await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "DELETE", token);
        var canEdit = await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "EDIT", token);
        const string sql = """
            SELECT h.RequestID, h.RequestNo, h.RequestDate, h.StatusCode, h.ResponsibleUserID, h.Remark,
                   div.NameTH, dep.NameTH, emp.FullName, emp.NickName, setup.EmployeeNameDisplay, usr.DisplayName, usr.Username,
                   dbo.LaooMenuDataAccessAllowed(@company,@user,h.RequesterUserID,N'69002',N'DELETE'),ru.DisplayName,ru.Username,
                   CASE WHEN h.StatusCode<>'APPROVED' THEN NULL ELSE COALESCE(
                       (SELECT JSON_VALUE(W.StateJson,'$.Status') FROM dbo.TDSTDocumentWork W WHERE W.CompanyID=h.CompanyID AND W.MenuCode=N'69002' AND W.DocumentID=h.RequestID),
                       CASE WHEN EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationPostApprovalEvent P WHERE P.CompanyID=h.CompanyID AND P.MenuCode=N'69002' AND P.EventCode<>'ACKNOWLEDGED') THEN N'NEW' ELSE N'COMPLETED' END) END WorkStatus,
                   CASE WHEN h.StatusCode='SUBMITTED' AND h.RequesterUserID=@user AND dbo.LaooMenuDataAccessAllowed(@company,@user,h.RequesterUserID,N'69002',N'EDIT')=1 AND EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalCandidate C WHERE C.CompanyID=h.CompanyID AND C.RequestID=h.RequestID AND C.StepNo=1 AND C.Decision IS NULL) AND NOT EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalCandidate C WHERE C.CompanyID=h.CompanyID AND C.RequestID=h.RequestID AND C.Decision IS NOT NULL) THEN 1 ELSE 0 END CanWithdraw,
                   h.RequesterUserID,
                   dbo.LaooMenuDataAccessAllowed(@company,@user,h.RequesterUserID,N'69002',N'EDIT'),
                   COALESCE(sw.IsEnabled,CONVERT(bit,1)), COALESCE(sw.AllowHold,CONVERT(bit,0)), COALESCE(sw.AllowCancel,CONVERT(bit,0)),
                   CASE WHEN EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalReturn pr WHERE pr.CompanyID=h.CompanyID AND pr.RequestID=h.RequestID AND pr.IsEditing=1) THEN 1 ELSE 0 END,
                   h.CreateDate,
                   (SELECT TOP(1) H.CreatedAt FROM dbo.TDSTPurchaseApprovalHistory H WHERE H.CompanyID=h.CompanyID AND H.RequestID=h.RequestID AND H.EventCode='SUBMITTED' ORDER BY H.HistoryID DESC),
                   (SELECT W.UpdatedAt FROM dbo.TDSTDocumentWork W WHERE W.CompanyID=h.CompanyID AND W.MenuCode=N'69002' AND W.DocumentID=h.RequestID AND JSON_VALUE(W.StateJson,'$.Status')=N'COMPLETED')
            ,(SELECT d.DetailID id, COALESCE(t.Status,JSON_VALUE(w.StateJson,'$.Status')) status, CAST(CASE WHEN EXISTS(SELECT 1 FROM OPENJSON(COALESCE(t.TaskJson,w.StateJson),'$.Done') done WHERE done.value='ACKNOWLEDGED') THEN 1 ELSE 0 END AS bit) acknowledged, CAST(CASE WHEN JSON_VALUE(COALESCE(t.TaskJson,w.StateJson),'$.EvaluationCompleted')='true' OR EXISTS(SELECT 1 FROM OPENJSON(COALESCE(t.TaskJson,w.StateJson),'$.Done') done WHERE done.value='EVALUATE') THEN 1 ELSE 0 END AS bit) evaluated FROM dbo.TDAPPurchaseRequestDetail d LEFT JOIN dbo.TDSTDocumentWork w ON w.CompanyID=h.CompanyID AND w.MenuCode=N'69002' AND w.DocumentID=h.RequestID OUTER APPLY (SELECT JSON_VALUE(j.value,'$.Status') Status,j.value TaskJson FROM OPENJSON(w.StateJson,'$.Tasks') j WHERE TRY_CONVERT(bigint,j.[key])=d.DetailID) t WHERE d.RequestID=h.RequestID AND (@queue=0 OR d.DetailID IN (SELECT DetailID FROM dbo.PurchasingQueueItems(@company,@user,h.RequestID))) FOR JSON PATH) TaskStates
            ,COALESCE(approval.CreatedAt, (SELECT TOP(1) WH.CreatedAt FROM dbo.TDSTDocumentWorkHistory WH WHERE WH.CompanyID=h.CompanyID AND WH.MenuCode=N'69002' AND WH.DocumentID=h.RequestID AND WH.EventCode=N'APPROVED' ORDER BY WH.Revision)) ApprovedAt, approval.ApproverName,COALESCE(sw.AllowReturn,CONVERT(bit,0))
            FROM dbo.TDAPPurchaseRequest h
            OUTER APPLY (SELECT TOP(1) H.CreatedAt, COALESCE(NULLIF(E.FullName,N''),NULLIF(U.DisplayName,N''),U.Username) ApproverName
              FROM dbo.TDSTPurchaseApprovalHistory H
              LEFT JOIN dbo.TDADEmployee E ON E.CompanyID=H.CompanyID AND E.EmployeeID=H.EmployeeID
              LEFT JOIN dbo.TDADUser U ON U.CompanyID=H.CompanyID AND U.UserID=H.ActorUserID
              WHERE H.CompanyID=h.CompanyID AND H.RequestID=h.RequestID AND H.EventCode='APPROVED'
              ORDER BY H.HistoryID DESC) approval
            LEFT JOIN dbo.TDSTMenuApprovalSwitch sw ON sw.CompanyID=h.CompanyID AND sw.MenuCode='69002'
            LEFT JOIN dbo.TDADUser usr ON usr.CompanyID=h.CompanyID AND usr.UserID=h.RequesterUserID
            LEFT JOIN dbo.TDADUser ru ON ru.CompanyID=h.CompanyID AND ru.UserID=h.ResponsibleUserID
            OUTER APPLY (SELECT TOP(1) e.FullName,e.NickName,e.DivisionOrgUnitID,e.DepartmentOrgUnitID FROM dbo.TDADUserEmployee ue JOIN dbo.TDADEmployee e ON e.CompanyID=ue.CompanyID AND e.EmployeeID=ue.EmployeeID WHERE ue.CompanyID=h.CompanyID AND ue.UserID=h.RequesterUserID ORDER BY ue.IsActive DESC,e.IsActive DESC,e.EmployeeID) emp
            LEFT JOIN dbo.TDADOrganizationUnit div ON div.CompanyID=h.CompanyID AND div.OrgUnitID=COALESCE(h.DivisionID,emp.DivisionOrgUnitID)
            LEFT JOIN dbo.TDADOrganizationUnit dep ON dep.CompanyID=h.CompanyID AND dep.OrgUnitID=COALESCE(h.DepartmentID,emp.DepartmentOrgUnitID)
            OUTER APPLY (SELECT TOP(1) EmployeeNameDisplay FROM dbo.TDSTCompanySetUp WHERE CompanyID=h.CompanyID AND OwnerType='C' AND IsActive=1) setup
            WHERE h.CompanyID=@company AND (@queue=0 OR h.StatusCode='APPROVED') AND ((@queue=0 AND dbo.LaooMenuDataAccessAllowed(@company,@user,h.RequesterUserID,N'69002',N'VIEW')=1) OR (@queue=1 AND EXISTS(SELECT 1 FROM dbo.PurchasingQueueItems(@company,@user,h.RequestID) visible))) AND (@search IS NULL OR h.RequestNo LIKE @likeSearch OR h.Remark LIKE @likeSearch)
              AND (@division IS NULL OR h.DivisionID=@division) AND (@department IS NULL OR h.DepartmentID=@department)
              AND (@requester IS NULL OR h.RequesterUserID=@requester) AND (@approvedOnly=0 OR h.StatusCode='APPROVED') AND (@ownOnly=0 OR h.RequesterUserID=@user)
            ORDER BY h.RequestDate DESC, h.RequestID DESC OFFSET @skip ROWS FETCH NEXT @take ROWS ONLY;
            SELECT COUNT_BIG(1) FROM dbo.TDAPPurchaseRequest h WHERE CompanyID=@company AND (@queue=0 OR StatusCode='APPROVED') AND ((@queue=0 AND dbo.LaooMenuDataAccessAllowed(@company,@user,RequesterUserID,N'69002',N'VIEW')=1) OR (@queue=1 AND EXISTS(SELECT 1 FROM dbo.PurchasingQueueItems(@company,@user,h.RequestID) visible)))
              AND (@search IS NULL OR RequestNo LIKE @likeSearch OR Remark LIKE @likeSearch)
              AND (@division IS NULL OR DivisionID=@division) AND (@department IS NULL OR DepartmentID=@department)
              AND (@requester IS NULL OR RequesterUserID=@requester) AND (@approvedOnly=0 OR StatusCode='APPROVED') AND (@ownOnly=0 OR RequesterUserID=@user);
            SELECT DISTINCT h.DivisionID, div.NameTH FROM dbo.TDAPPurchaseRequest h
            JOIN dbo.TDADOrganizationUnit div ON div.CompanyID=h.CompanyID AND div.OrgUnitID=h.DivisionID
            WHERE h.CompanyID=@company AND div.NameTH IS NOT NULL AND (@queue=0 OR h.StatusCode='APPROVED') AND ((@queue=0 AND dbo.LaooMenuDataAccessAllowed(@company,@user,h.RequesterUserID,N'69002',N'VIEW')=1) OR (@queue=1 AND EXISTS(SELECT 1 FROM dbo.PurchasingQueueItems(@company,@user,h.RequestID) visible))) ORDER BY div.NameTH;
            SELECT DISTINCT h.DepartmentID, dep.NameTH FROM dbo.TDAPPurchaseRequest h
            JOIN dbo.TDADOrganizationUnit dep ON dep.CompanyID=h.CompanyID AND dep.OrgUnitID=h.DepartmentID
            WHERE h.CompanyID=@company AND dep.NameTH IS NOT NULL AND (@division IS NULL OR h.DivisionID=@division) AND (@queue=0 OR h.StatusCode='APPROVED') AND ((@queue=0 AND dbo.LaooMenuDataAccessAllowed(@company,@user,h.RequesterUserID,N'69002',N'VIEW')=1) OR (@queue=1 AND EXISTS(SELECT 1 FROM dbo.PurchasingQueueItems(@company,@user,h.RequestID) visible))) ORDER BY dep.NameTH;
            SELECT DISTINCT h.RequesterUserID,COALESCE(NULLIF(usr.DisplayName,N''),usr.Username,N'-') FROM dbo.TDAPPurchaseRequest h
            JOIN dbo.TDADUser usr ON usr.CompanyID=h.CompanyID AND usr.UserID=h.RequesterUserID
            WHERE h.CompanyID=@company AND (@division IS NULL OR h.DivisionID=@division) AND (@department IS NULL OR h.DepartmentID=@department) AND (@queue=0 OR h.StatusCode='APPROVED') AND ((@queue=0 AND dbo.LaooMenuDataAccessAllowed(@company,@user,h.RequesterUserID,N'69002',N'VIEW')=1) OR (@queue=1 AND EXISTS(SELECT 1 FROM dbo.PurchasingQueueItems(@company,@user,h.RequestID) visible))) ORDER BY 2;
            """;
        await using var q = new SqlCommand(sql, db); q.Parameters.AddWithValue("@queue", responsibleQueue); Add(q, "@company", SqlDbType.BigInt, company); Add(q, "@user", SqlDbType.BigInt, user); Add(q, "@search", SqlDbType.NVarChar, string.IsNullOrWhiteSpace(search) ? DBNull.Value : search); Add(q, "@likeSearch", SqlDbType.NVarChar, $"%{search}%"); Add(q, "@division", SqlDbType.BigInt, divisionId is null ? DBNull.Value : divisionId); Add(q, "@department", SqlDbType.BigInt, departmentId is null ? DBNull.Value : departmentId); Add(q, "@requester", SqlDbType.BigInt, requesterId is null ? DBNull.Value : requesterId); Add(q, "@skip", SqlDbType.Int, (page - 1) * pageSize); Add(q, "@take", SqlDbType.Int, pageSize);
        Add(q, "@approvedOnly", SqlDbType.Bit, approvedOnly);
        Add(q, "@ownOnly", SqlDbType.Bit, ownOnly);
        var items = new List<object>(); long total = 0; await using var reader = await q.ExecuteReaderAsync(token); while (await reader.ReadAsync(token)) {
            var full = reader.IsDBNull(8) ? "" : reader.GetString(8).Trim(); var nick = reader.IsDBNull(9) ? "" : reader.GetString(9).Trim(); var mode = reader.IsDBNull(10) ? "FULL" : reader.GetString(10).Trim().ToUpperInvariant();
            var requester = mode == "NICK" && nick.Length > 0 ? nick : mode == "BOTH" && full.Length > 0 && nick.Length > 0 ? $"{full} ({nick})" : full.Length > 0 ? full : nick.Length > 0 ? nick : !reader.IsDBNull(11) && !string.IsNullOrWhiteSpace(reader.GetString(11)) ? reader.GetString(11) : !reader.IsDBNull(12) ? reader.GetString(12) : "-";
            var status = reader.GetString(3);
            var editable = canEdit && Convert.ToBoolean(reader.GetValue(19));
            var owner = editable && reader.GetInt64(18) == user;
            var enabled = reader.GetBoolean(20);
            items.Add(new {
                canEdit = editable && status == "DRAFT",
                canSubmit = owner && enabled && status == "DRAFT",
                isReturnedEditing = reader.GetInt32(23) == 1,
                canReturn = editable && enabled && !owner && status == "SUBMITTED" && reader.GetBoolean(30),
                canHold = editable && enabled && reader.GetBoolean(21) && status is ("DRAFT" or "RETURNED" or "SUBMITTED"),
                canCancel = editable && enabled && reader.GetBoolean(22) && status is ("DRAFT" or "RETURNED" or "SUBMITTED" or "HOLD"),
                canResume = editable && status == "HOLD",
                canReopen = editable && status == "RETURNED",
                createdAt=reader.IsDBNull(24)?(DateTime?)null:DateTime.SpecifyKind(reader.GetDateTime(24),DateTimeKind.Utc),
                submittedAt=reader.IsDBNull(25)?(DateTime?)null:DateTime.SpecifyKind(reader.GetDateTime(25),DateTimeKind.Utc),
                completedAt=reader.IsDBNull(26)?(DateTime?)null:DateTime.SpecifyKind(reader.GetDateTime(26),DateTimeKind.Utc),
                approvedAt=reader.IsDBNull(28)?(DateTime?)null:DateTime.SpecifyKind(reader.GetDateTime(28),DateTimeKind.Utc), approverName=reader.IsDBNull(29)?null:reader.GetString(29),
                taskStates = System.Text.Json.JsonSerializer.Deserialize<System.Text.Json.JsonElement>(reader.IsDBNull(27) ? "[]" : reader.GetString(27)), canWithdraw = canEdit && Convert.ToBoolean(reader.GetValue(17)), workStatus = reader.IsDBNull(16) ? null : reader.GetString(16), requestId = reader.GetInt64(0), requestNo = reader.GetString(1), requestDate = reader.GetDateTime(2).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture), statusCode = reader.GetString(3), responsibleUserId = reader.IsDBNull(4) ? (long?)null : reader.GetInt64(4), responsibleName = !reader.IsDBNull(14) && !string.IsNullOrWhiteSpace(reader.GetString(14)) ? reader.GetString(14) : !reader.IsDBNull(15) ? reader.GetString(15) : null, remark = reader.IsDBNull(5) ? null : reader.GetString(5), divisionName = reader.IsDBNull(6) ? null : reader.GetString(6), departmentName = reader.IsDBNull(7) ? null : reader.GetString(7), requesterName = requester, canDelete = canDelete && reader.GetString(3)=="DRAFT" && !reader.IsDBNull(13) && Convert.ToBoolean(reader.GetValue(13)) });
        } if (await reader.NextResultAsync(token) && await reader.ReadAsync(token)) total = reader.GetInt64(0);
        var divisions=new List<object>(); if(await reader.NextResultAsync(token)) while(await reader.ReadAsync(token)) divisions.Add(new {id=reader.GetInt64(0),name=reader.GetString(1)});
        var departments=new List<object>(); if(await reader.NextResultAsync(token)) while(await reader.ReadAsync(token)) departments.Add(new {id=reader.GetInt64(0),name=reader.GetString(1)});
        var requesters=new List<object>(); if(await reader.NextResultAsync(token)) while(await reader.ReadAsync(token)) requesters.Add(new {id=reader.GetInt64(0),name=reader.GetString(1)});
        return Ok(new { items, total, page, pageSize, divisions, departments, requesters, acknowledgementEnabled });
    }

    [HttpGet("{id:long}")]
    public async Task<IActionResult> Get(long id, CancellationToken token = default, bool responsibleQueue = false)
    {
        if (!TryScope(out var company, out var user)) return Forbid();
        await using var db = new SqlConnection(ConnectionString); await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, responsibleQueue ? "69003" : "69002", "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("SELECT RequestID,RequestNo,RequestDate,StatusCode,RequesterUserID,DivisionID,DepartmentID,ResponsibleUserID,Remark,PreviousPONo,PreviousPRNo,CAST(CASE WHEN EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalReturn A WHERE A.CompanyID=R.CompanyID AND A.RequestID=R.RequestID AND A.IsEditing=1) THEN 1 ELSE 0 END AS bit) FROM dbo.TDAPPurchaseRequest R WHERE CompanyID=@company AND RequestID=@id AND (@queue=0 OR StatusCode='APPROVED') AND ((@queue=0 AND dbo.LaooMenuDataAccessAllowed(@company,@user,RequesterUserID,N'69002',N'VIEW')=1) OR (@queue=1 AND EXISTS(SELECT 1 FROM dbo.PurchasingQueueItems(@company,@user,R.RequestID) visible)))", db);
        q.Parameters.AddWithValue("@queue", responsibleQueue); Add(q, "@company", SqlDbType.BigInt, company); Add(q, "@user", SqlDbType.BigInt, user); Add(q, "@id", SqlDbType.BigInt, id);
        var result = new Dictionary<string,object?>();
        await using (var r = await q.ExecuteReaderAsync(token)) {
            if (!await r.ReadAsync(token)) return NotFound();
            result["requestId"]=r.GetInt64(0);result["requestNo"]=r.GetString(1);result["requestDate"]=r.GetDateTime(2).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);result["statusCode"]=r.GetString(3);
            result["requesterUserId"]=r.IsDBNull(4)?null:r.GetInt64(4);result["divisionId"]=r.IsDBNull(5)?null:r.GetInt64(5);result["departmentId"]=r.IsDBNull(6)?null:r.GetInt64(6);result["responsibleUserId"]=r.IsDBNull(7)?null:r.GetInt64(7);result["remark"]=r.IsDBNull(8)?null:r.GetString(8);
            result["previousPoNo"]=r.IsDBNull(9)?null:r.GetString(9);result["previousPrNo"]=r.IsDBNull(10)?null:r.GetString(10);
            result["isReturnedEditing"]=r.GetBoolean(11);
        }
        await using (var org = new SqlCommand("""
SELECT Div.NameTH,Dep.NameTH
FROM dbo.TDAPPurchaseRequest R
OUTER APPLY (SELECT TOP(1) E.DivisionOrgUnitID,E.DepartmentOrgUnitID
 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID
 WHERE UE.CompanyID=R.CompanyID AND UE.UserID=R.RequesterUserID
 ORDER BY UE.IsActive DESC,E.IsActive DESC,E.EmployeeID) Requester
LEFT JOIN dbo.TDADOrganizationUnit Div ON Div.CompanyID=R.CompanyID AND Div.OrgUnitID=COALESCE(R.DivisionID,Requester.DivisionOrgUnitID)
LEFT JOIN dbo.TDADOrganizationUnit Dep ON Dep.CompanyID=R.CompanyID AND Dep.OrgUnitID=COALESCE(R.DepartmentID,Requester.DepartmentOrgUnitID)
WHERE R.CompanyID=@company AND R.RequestID=@id
""",db)) {
            Add(org,"@company",SqlDbType.BigInt,company); Add(org,"@id",SqlDbType.BigInt,id);
            await using var reader=await org.ExecuteReaderAsync(token);
            if(await reader.ReadAsync(token)) {
                result["divisionName"]=reader.IsDBNull(0)?null:reader.GetString(0);
                result["departmentName"]=reader.IsDBNull(1)?null:reader.GetString(1);
            }
        }
        await using var details = new SqlCommand("SELECT DetailID,ItemText,Quantity,EstimatedMin,EstimatedMax,Remark,NeededDate,UrgencyLevel,ReferenceUrl1,ReferenceUrl2,ReferenceUrl3,PreviousPONo,PreviousPRNo,Vendor1Name,Vendor1CreditDays,Vendor1Remark,Vendor2Name,Vendor2CreditDays,Vendor2Remark,Vendor1Phone,Vendor2Phone FROM dbo.TDAPPurchaseRequestDetail WHERE RequestID=@id AND (@queue=0 OR DetailID IN (SELECT DetailID FROM dbo.PurchasingQueueItems(@company,@user,@id))) ORDER BY SortOrder,DetailID", db);
        details.Parameters.AddWithValue("@queue",responsibleQueue); details.Parameters.AddWithValue("@company",company); details.Parameters.AddWithValue("@user",user); Add(details,"@id",SqlDbType.BigInt,id);
        var items = new List<Dictionary<string,object?>>();
        await using (var r = await details.ExecuteReaderAsync(token)) while(await r.ReadAsync(token)) items.Add(new() {
            ["detailId"]=r.GetInt64(0),["itemText"]=r.GetString(1),["quantity"]=r.IsDBNull(2)?null:r.GetDecimal(2),["estimatedMin"]=r.IsDBNull(3)?null:r.GetDecimal(3),["estimatedMax"]=r.IsDBNull(4)?null:r.GetDecimal(4),["remark"]=r.IsDBNull(5)?null:r.GetString(5),["neededDate"]=r.IsDBNull(6)?null:r.GetDateTime(6).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),["urgencyLevel"]=r.GetByte(7),["referenceUrl1"]=r.IsDBNull(8)?null:r.GetString(8),["referenceUrl2"]=r.IsDBNull(9)?null:r.GetString(9),["referenceUrl3"]=r.IsDBNull(10)?null:r.GetString(10),["previousPoNo"]=r.IsDBNull(11)?null:r.GetString(11),["previousPrNo"]=r.IsDBNull(12)?null:r.GetString(12),["vendor1Name"]=r.IsDBNull(13)?null:r.GetString(13),["vendor1CreditDays"]=r.IsDBNull(14)?null:r.GetInt32(14),["vendor1Remark"]=r.IsDBNull(15)?null:r.GetString(15),["vendor2Name"]=r.IsDBNull(16)?null:r.GetString(16),["vendor2CreditDays"]=r.IsDBNull(17)?null:r.GetInt32(17),["vendor2Remark"]=r.IsDBNull(18)?null:r.GetString(18),["vendor1Phone"]=r.IsDBNull(19)?null:r.GetString(19),["vendor2Phone"]=r.IsDBNull(20)?null:r.GetString(20),["attachments"]=new List<object>()
        });
        await using(var attachmentQuery=new SqlCommand("SELECT DetailID,AttachmentID,FileName FROM dbo.TDAPPurchaseRequestAttachment WHERE RequestID=@id ORDER BY AttachmentID",db)) {
            Add(attachmentQuery,"@id",SqlDbType.BigInt,id);await using var r=await attachmentQuery.ExecuteReaderAsync(token);
            while(await r.ReadAsync(token)){var item=items.FirstOrDefault(x=>Convert.ToInt64(x["detailId"])==r.GetInt64(0));if(item is not null)((List<object>)item["attachments"]!).Add(new {attachmentId=r.GetInt64(1),name=r.GetString(2)});}
        }
        result["details"]=items;return Ok(result);
    }

    public const string ReadRequestOrganization = "DECLARE @orgDivision bigint,@orgDepartment bigint,@orgRequester bigint; SELECT @orgDivision=DivisionID,@orgDepartment=DepartmentID,@orgRequester=RequesterUserID FROM dbo.TDAPPurchaseRequest WHERE CompanyID=@company AND RequestID=@id; ";
    public const string FirstConfiguredResponsibleUser = """
SELECT TOP (1) U.UserID
FROM dbo.TDAPPurchaseResponsibility R
JOIN dbo.TDADEmployee E ON E.CompanyID=R.CompanyID AND E.EmployeeID=R.EmployeeID AND E.IsActive=1
JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
OUTER APPLY (SELECT TOP (1) X.DivisionOrgUnitID,X.DepartmentOrgUnitID
    FROM dbo.TDADUserEmployee L JOIN dbo.TDADEmployee X ON X.CompanyID=L.CompanyID AND X.EmployeeID=L.EmployeeID
    WHERE L.CompanyID=@company AND L.UserID=@orgRequester AND L.IsActive=1 AND X.IsActive=1 ORDER BY X.EmployeeID) OwnerOrg
WHERE R.CompanyID=@company
  AND R.OrgUnitID IN (COALESCE(@orgDepartment,OwnerOrg.DepartmentOrgUnitID),COALESCE(@orgDivision,OwnerOrg.DivisionOrgUnitID))
  AND EXISTS (SELECT 1 FROM dbo.TDAPPurchasePrimaryOrganization D WHERE D.CompanyID=R.CompanyID AND D.UnitType='DIV' AND D.OrgUnitID=E.DivisionOrgUnitID)
  AND (NOT EXISTS (SELECT 1 FROM dbo.TDAPPurchasePrimaryOrganization D WHERE D.CompanyID=R.CompanyID AND D.UnitType='DEP')
       OR EXISTS (SELECT 1 FROM dbo.TDAPPurchasePrimaryOrganization D WHERE D.CompanyID=R.CompanyID AND D.UnitType='DEP' AND D.OrgUnitID=E.DepartmentOrgUnitID))
ORDER BY CASE WHEN R.OrgUnitID=COALESCE(@orgDepartment,OwnerOrg.DepartmentOrgUnitID) THEN 0 ELSE 1 END,E.FullName,E.EmployeeID,U.UserID
""";

    [HttpPost]
    public async Task<IActionResult> Create([FromBody] PurchaseRequestWriteRequest request, CancellationToken token = default)
    {
        if (!TryScope(out var company, out var user)) return Forbid();
        if ((request.PreviousPoNo?.Length ?? 0)>100 || (request.PreviousPrNo?.Length ?? 0)>100) return BadRequest(new {message="เลขที่อ้างอิงยาวเกิน 100 ตัวอักษร"});
        if (request.Details.Any(x => (x.PreviousPoNo?.Length ?? 0)>100 || (x.PreviousPrNo?.Length ?? 0)>100)) return BadRequest(new {message="เลขที่อ้างอิงของรายการยาวเกิน 100 ตัวอักษร"});
        if (!ValidDate(request.RequestDate, false) || request.Details.Any(x => !ValidDate(x.NeededDate, true))) return BadRequest(new {message="วันที่ไม่ถูกต้อง",description="กรุณาเลือกวันที่ใหม่"});
        if (request.Details.Any(x => !ValidVendor(x))) return BadRequest(new { message = "ข้อมูลผู้ขายไม่ถูกต้อง", description = "ตรวจสอบชื่อผู้ขาย หมายเหตุ และจำนวนวันเครดิต" });
        if (request.Details.Count == 0) return BadRequest(new { message = "บันทึกไม่ได้", description = "ต้องมีรายการจัดซื้ออย่างน้อย 1 รายการ" });
        if (request.Details.Any(x => string.IsNullOrWhiteSpace(x.ItemText) || x.ItemText.Length > 2000)) return BadRequest(new { message = "รายการไม่ถูกต้อง", description = "รายการต้องมีข้อความและยาวไม่เกิน 2,000 ตัวอักษร" });
        if (request.Details.Any(x => x.UrgencyLevel is < 0 or > 2 || (x.EstimatedMin.HasValue && x.EstimatedMax.HasValue && x.EstimatedMin > x.EstimatedMax))) return BadRequest(new { message = "ข้อมูลรายการไม่ถูกต้อง", description = "ตรวจสอบระดับความต้องการและช่วงราคาประมาณ" });
        if (request.Details.Any(x => !ValidReference(x.ReferenceUrl1) || !ValidReference(x.ReferenceUrl2) || !ValidReference(x.ReferenceUrl3))) return BadRequest(new { message = "ลิงก์อ้างอิงไม่ถูกต้อง", description = "กรุณาระบุลิงก์ http หรือ https ไม่เกิน 2,048 ตัวอักษร" });
        await using var db = new SqlConnection(ConnectionString); await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "CREATE", token)) return Forbid();
        await using var tx = await db.BeginTransactionAsync(token);
        try
        {
            var configuredNumber = string.IsNullOrWhiteSpace(request.RequestNo)
                ? await AllocateRequestNumber(db, (SqlTransaction)tx, company, token)
                : null;
            await using var insert = new SqlCommand("DECLARE @orgDivision bigint=@division,@orgDepartment bigint=@department,@orgRequester bigint=@user; INSERT dbo.TDAPPurchaseRequest(CompanyID,RequestNo,RequestDate,RequesterUserID,DivisionID,DepartmentID,StatusCode,Remark,CreateBy,PreviousPONo,PreviousPRNo,ResponsibleUserID) OUTPUT INSERTED.RequestID VALUES(@company,@no,@date,@user,@division,@department,N'DRAFT',@remark,@user,@previousPo,@previousPr,(" + FirstConfiguredResponsibleUser + "))", db, (SqlTransaction)tx);
            Add(insert, "@company", SqlDbType.BigInt, company); Add(insert, "@no", SqlDbType.NVarChar, configuredNumber ?? request.RequestNo); Add(insert, "@date", SqlDbType.Date, DateTime.TryParse(request.RequestDate, CultureInfo.InvariantCulture, DateTimeStyles.None, out var date) ? date.Date : DateTime.UtcNow.Date); Add(insert, "@user", SqlDbType.BigInt, user); Add(insert, "@division", SqlDbType.BigInt, request.DivisionId ?? (object)DBNull.Value); Add(insert, "@department", SqlDbType.BigInt, request.DepartmentId ?? (object)DBNull.Value); Add(insert, "@remark", SqlDbType.NVarChar, request.Remark ?? (object)DBNull.Value); Add(insert,"@previousPo",SqlDbType.NVarChar,ReferenceValue(request.PreviousPoNo));Add(insert,"@previousPr",SqlDbType.NVarChar,ReferenceValue(request.PreviousPrNo)); var requestId = Convert.ToInt64(await insert.ExecuteScalarAsync(token));
            var detailIds = new List<long>(); var sort = 1;
            foreach (var item in request.Details)
            {
                await using var detail = new SqlCommand("INSERT dbo.TDAPPurchaseRequestDetail(RequestID,ItemText,Quantity,EstimatedMin,EstimatedMax,Remark,NeededDate,UrgencyLevel,SortOrder,ReferenceUrl1,ReferenceUrl2,ReferenceUrl3,PreviousPONo,PreviousPRNo,Vendor1Name,Vendor1CreditDays,Vendor1Remark,Vendor2Name,Vendor2CreditDays,Vendor2Remark,Vendor1Phone,Vendor2Phone) OUTPUT INSERTED.DetailID VALUES(@request,@item,@quantity,@min,@max,@remark,@needed,@urgency,@sort,@url1,@url2,@url3,@detailPo,@detailPr,@vendor1Name,@vendor1Days,@vendor1Remark,@vendor2Name,@vendor2Days,@vendor2Remark,@vendor1Phone,@vendor2Phone)", db, (SqlTransaction)tx); AddDetailParameters(detail,requestId,item,sort++); detailIds.Add(Convert.ToInt64(await detail.ExecuteScalarAsync(token)));
            }
            await tx.CommitAsync(token); return Ok(new { requestId, detailIds, statusCode = "DRAFT" });
        }
        catch (SqlException ex) when (ex.Number is 2601 or 2627) { await tx.RollbackAsync(token); return Conflict(new { message = "เลขที่คำขอซ้ำ", description = "กรุณาบันทึกใหม่อีกครั้ง" }); }
        catch { await tx.RollbackAsync(token); throw; }
    }

    [HttpPut("{id:long}")]
    public async Task<IActionResult> Update(long id,[FromBody] PurchaseRequestWriteRequest request,CancellationToken token=default)
    {
        if (!TryScope(out var company,out var user)) return Forbid();
        if ((request.PreviousPoNo?.Length ?? 0)>100 || (request.PreviousPrNo?.Length ?? 0)>100) return BadRequest(new {message="เลขที่อ้างอิงยาวเกิน 100 ตัวอักษร"});
        if (request.Details.Any(x => (x.PreviousPoNo?.Length ?? 0)>100 || (x.PreviousPrNo?.Length ?? 0)>100)) return BadRequest(new {message="เลขที่อ้างอิงของรายการยาวเกิน 100 ตัวอักษร"});
        if (request.Details.Any(x => !ValidVendor(x))) return BadRequest(new { message = "ข้อมูลผู้ขายไม่ถูกต้อง", description = "ตรวจสอบชื่อผู้ขาย หมายเหตุ และจำนวนวันเครดิต" });
        if (request.Details.Count==0 || request.Details.Any(x=>string.IsNullOrWhiteSpace(x.ItemText)||x.ItemText.Length>2000||x.UrgencyLevel>2||(x.EstimatedMin.HasValue&&x.EstimatedMax.HasValue&&x.EstimatedMin>x.EstimatedMax)||!ValidReference(x.ReferenceUrl1)||!ValidReference(x.ReferenceUrl2)||!ValidReference(x.ReferenceUrl3))) return BadRequest(new {message="ข้อมูลรายการไม่ถูกต้อง",description="กรุณาตรวจสอบรายการ ช่วงราคา และลิงก์อ้างอิง"});
        if (!ValidDate(request.RequestDate, false) || request.Details.Any(x => !ValidDate(x.NeededDate, true)) || !DateTime.TryParseExact(request.RequestDate,"yyyy-MM-dd",CultureInfo.InvariantCulture,DateTimeStyles.None,out var date)) return BadRequest(new {message="วันที่ไม่ถูกต้อง"});
        var requestedIds=request.Details.Where(x=>x.DetailId.HasValue).Select(x=>x.DetailId!.Value).ToList();
        if(requestedIds.Any(x=>x<=0)||requestedIds.Distinct().Count()!=requestedIds.Count)return BadRequest(new {message="รายการซ้ำหรือไม่ถูกต้อง"});
        await using var db=new SqlConnection(ConnectionString);await db.OpenAsync(token);
        if(!await CompanyMenuAccess.IsAllowedAsync(db,User,"69002","EDIT",token))return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(token);
        try {
            await using var header=new SqlCommand(ReadRequestOrganization + "UPDATE dbo.TDAPPurchaseRequest SET ResponsibleUserID=(" + FirstConfiguredResponsibleUser + "),RequestDate=@date,Remark=@remark,PreviousPONo=CASE WHEN @hasPo=1 THEN @previousPo ELSE PreviousPONo END,PreviousPRNo=CASE WHEN @hasPr=1 THEN @previousPr ELSE PreviousPRNo END,UpdateDate=SYSUTCDATETIME(),UpdateBy=@user WHERE RequestID=@id AND CompanyID=@company AND StatusCode=N'DRAFT' AND dbo.LaooMenuDataAccessAllowed(@company,@user,RequesterUserID,N'69002',N'EDIT')=1",db,tx);
            Add(header,"@date",SqlDbType.Date,date.Date);Add(header,"@remark",SqlDbType.NVarChar,(object?)request.Remark??DBNull.Value);Add(header,"@user",SqlDbType.BigInt,user);Add(header,"@id",SqlDbType.BigInt,id);Add(header,"@company",SqlDbType.BigInt,company);
            Add(header,"@hasPo",SqlDbType.Bit,request.HasPreviousPoNo);Add(header,"@hasPr",SqlDbType.Bit,request.HasPreviousPrNo);Add(header,"@previousPo",SqlDbType.NVarChar,ReferenceValue(request.PreviousPoNo));Add(header,"@previousPr",SqlDbType.NVarChar,ReferenceValue(request.PreviousPrNo));
            if(await header.ExecuteNonQueryAsync(token)!=1){await tx.RollbackAsync(token);return Conflict(new {message="แก้ไขไม่ได้",description="ไม่พบแบบร่างในขอบเขตสิทธิ์ของคุณ"});}
            var existing=new Dictionary<long,bool>();
            await using(var read=new SqlCommand("SELECT d.DetailID,CONVERT(bit,CASE WHEN EXISTS(SELECT 1 FROM dbo.TDAPPurchaseRequestAttachment a WHERE a.RequestID=d.RequestID AND a.DetailID=d.DetailID) THEN 1 ELSE 0 END) FROM dbo.TDAPPurchaseRequestDetail d WHERE d.RequestID=@id",db,tx)){
                Add(read,"@id",SqlDbType.BigInt,id);await using var r=await read.ExecuteReaderAsync(token);while(await r.ReadAsync(token))existing.Add(r.GetInt64(0),r.GetBoolean(1));
            }
            if(requestedIds.Any(x=>!existing.ContainsKey(x))){await tx.RollbackAsync(token);return BadRequest(new {message="ไม่พบรายการในใบขอนี้"});}
            var removed=existing.Where(x=>!requestedIds.Contains(x.Key)).ToList();
            var deletedFiles = new List<string>();
            var uploadRoot = Path.GetFullPath(Path.Combine(environment.WebRootPath ?? Path.Combine(environment.ContentRootPath, "wwwroot"), "uploads", "purchasing", company.ToString(CultureInfo.InvariantCulture), id.ToString(CultureInfo.InvariantCulture))) + Path.DirectorySeparatorChar;
            foreach(var item in removed){
                await using(var paths=new SqlCommand("SELECT StoredPath FROM dbo.TDAPPurchaseRequestAttachment WHERE RequestID=@id AND DetailID=@detail",db,tx)) {
                    Add(paths,"@id",SqlDbType.BigInt,id);Add(paths,"@detail",SqlDbType.BigInt,item.Key);await using var reader=await paths.ExecuteReaderAsync(token);
                    while(await reader.ReadAsync(token)) {
                        var full=Path.GetFullPath(Path.Combine(environment.WebRootPath ?? Path.Combine(environment.ContentRootPath,"wwwroot"),reader.GetString(0).Replace('/',Path.DirectorySeparatorChar)));
                        if(!full.StartsWith(uploadRoot,OperatingSystem.IsWindows()?StringComparison.OrdinalIgnoreCase:StringComparison.Ordinal)) { await reader.CloseAsync(); await tx.RollbackAsync(token); return Conflict(new {message="ลบรายการไม่ได้",description="ตำแหน่งไฟล์แนบไม่ถูกต้อง"}); }
                        deletedFiles.Add(full);
                    }
                }
                await using var del=new SqlCommand("DELETE dbo.TDAPPurchaseRequestAttachment WHERE RequestID=@id AND DetailID=@detail; DELETE dbo.TDAPPurchaseRequestDetail WHERE RequestID=@id AND DetailID=@detail",db,tx);Add(del,"@id",SqlDbType.BigInt,id);Add(del,"@detail",SqlDbType.BigInt,item.Key);await del.ExecuteNonQueryAsync(token);
            }
            var ids=new List<long>();var sort=1;
            foreach(var item in request.Details){
                var sql=item.DetailId.HasValue
                    ? "UPDATE dbo.TDAPPurchaseRequestDetail SET ItemText=@item,Quantity=@quantity,EstimatedMin=@min,EstimatedMax=@max,Remark=@remark,NeededDate=@needed,UrgencyLevel=@urgency,SortOrder=@sort,ReferenceUrl1=@url1,ReferenceUrl2=@url2,ReferenceUrl3=@url3,PreviousPONo=CASE WHEN @hasDetailPo=1 THEN @detailPo ELSE PreviousPONo END,PreviousPRNo=CASE WHEN @hasDetailPr=1 THEN @detailPr ELSE PreviousPRNo END,Vendor1Name=@vendor1Name,Vendor1CreditDays=@vendor1Days,Vendor1Remark=@vendor1Remark,Vendor2Name=@vendor2Name,Vendor2CreditDays=@vendor2Days,Vendor2Remark=@vendor2Remark,Vendor1Phone=@vendor1Phone,Vendor2Phone=@vendor2Phone OUTPUT INSERTED.DetailID WHERE RequestID=@request AND DetailID=@detail"
                    : "INSERT dbo.TDAPPurchaseRequestDetail(RequestID,ItemText,Quantity,EstimatedMin,EstimatedMax,Remark,NeededDate,UrgencyLevel,SortOrder,ReferenceUrl1,ReferenceUrl2,ReferenceUrl3,PreviousPONo,PreviousPRNo,Vendor1Name,Vendor1CreditDays,Vendor1Remark,Vendor2Name,Vendor2CreditDays,Vendor2Remark,Vendor1Phone,Vendor2Phone) OUTPUT INSERTED.DetailID VALUES(@request,@item,@quantity,@min,@max,@remark,@needed,@urgency,@sort,@url1,@url2,@url3,@detailPo,@detailPr,@vendor1Name,@vendor1Days,@vendor1Remark,@vendor2Name,@vendor2Days,@vendor2Remark,@vendor1Phone,@vendor2Phone)";
                await using var command=new SqlCommand(sql,db,tx);AddDetailParameters(command,id,item,sort++);if(item.DetailId.HasValue)Add(command,"@detail",SqlDbType.BigInt,item.DetailId.Value);var newId=await command.ExecuteScalarAsync(token);if(newId is null)throw new InvalidOperationException("Item update failed");ids.Add(Convert.ToInt64(newId));
            }
            await LogSubmittedChange(db,(SqlTransaction)tx,company,user,id,"EDIT",token);
            await tx.CommitAsync(token);
            var cleanupFailed=false;
            foreach(var file in deletedFiles) { try { System.IO.File.Delete(file); } catch (IOException) { cleanupFailed=true; } catch (UnauthorizedAccessException) { cleanupFailed=true; } }
            return Ok(new {requestId=id,detailIds=ids,statusCode="DRAFT",attachmentCleanupFailed=cleanupFailed});
        } catch {await tx.RollbackAsync(token);throw;}
    }

    [HttpDelete("{id:long}")]
    public async Task<IActionResult> Delete(long id, CancellationToken token = default)
    {
        if (!TryScope(out var company, out var user)) return Forbid();
        await using var db = new SqlConnection(ConnectionString); await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "DELETE", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(token);
        try {
            await using var check = new SqlCommand("SELECT StatusCode FROM dbo.TDAPPurchaseRequest WITH (UPDLOCK,HOLDLOCK) WHERE RequestID=@id AND CompanyID=@company AND dbo.LaooMenuDataAccessAllowed(@company,@user,RequesterUserID,N'69002',N'DELETE')=1",db,tx);
            Add(check,"@id",SqlDbType.BigInt,id); Add(check,"@company",SqlDbType.BigInt,company); Add(check,"@user",SqlDbType.BigInt,user);
            var status = await check.ExecuteScalarAsync(token);
            if (status is null) { await tx.RollbackAsync(token); return NotFound(); }
            if (!string.Equals(Convert.ToString(status),"DRAFT",StringComparison.Ordinal)) { await tx.RollbackAsync(token); return Conflict(new {message="ลบได้เฉพาะแบบร่าง"}); }
            await using(var retained=new SqlCommand("SELECT COUNT(*) FROM dbo.TDSTPurchaseApprovalReturn WHERE CompanyID=@company AND RequestID=@id",db,tx)) {
                Add(retained,"@company",SqlDbType.BigInt,company);Add(retained,"@id",SqlDbType.BigInt,id);
                if(Convert.ToInt32(await retained.ExecuteScalarAsync(token))>0) {await tx.RollbackAsync(token);return Conflict(new {message="เอกสารเคยส่งอนุมัติแล้ว กรุณาใช้การยกเลิกเอกสารเพื่อเก็บประวัติ"});}
            }
            var files = new List<string>();
            await using (var attachments = new SqlCommand("SELECT StoredPath FROM dbo.TDAPPurchaseRequestAttachment WHERE RequestID=@id",db,tx))
            {
                Add(attachments,"@id",SqlDbType.BigInt,id);
                await using var reader = await attachments.ExecuteReaderAsync(token);
                while(await reader.ReadAsync(token))
                {
                    var path = SafeAttachmentPath(company,id,reader.GetString(0));
                    if(path is null) { await reader.DisposeAsync(); await tx.RollbackAsync(token); return Conflict(new {message="ตำแหน่งไฟล์แนบไม่ถูกต้อง"}); }
                    files.Add(path);
                }
            }
            await using var delete = new SqlCommand("DELETE FROM dbo.TDAPPurchaseRequestAttachment WHERE RequestID=@id; DELETE FROM dbo.TDAPPurchaseRequestDetail WHERE RequestID=@id; DELETE FROM dbo.TDAPPurchaseRequest WHERE RequestID=@id AND CompanyID=@company",db,tx);
            Add(delete,"@id",SqlDbType.BigInt,id); Add(delete,"@company",SqlDbType.BigInt,company); await delete.ExecuteNonQueryAsync(token);
            await LogSubmittedChange(db,(SqlTransaction)tx,company,user,id,"DELETE",token);
            await tx.CommitAsync(token);
            var cleanupFailed=false;
            foreach(var path in files) { try { System.IO.File.Delete(path); } catch(IOException) { cleanupFailed=true; } catch(UnauthorizedAccessException) { cleanupFailed=true; } }
            return Ok(new { attachmentCleanupFailed=cleanupFailed });
        } catch { await tx.RollbackAsync(token); throw; }
    }

    // Completes a save after all attachments have been uploaded. Never sends for approval.
    [HttpPost("{id:long}/complete-save")]
    public async Task<IActionResult> CompleteSave(long id, CancellationToken token = default)
    {
        if (!TryScope(out var company, out var user)) return Forbid();
        await using var db = new SqlConnection(ConnectionString); await db.OpenAsync(token);
        var canCreate = await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "CREATE", token);
        var canEdit = await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "EDIT", token);
        if (!canCreate && !canEdit) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var read = new SqlCommand("SELECT RequestNo,StatusCode,CreateBy,RequesterUserID FROM dbo.TDAPPurchaseRequest WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND RequestID=@id AND ((@edit=1 AND dbo.LaooMenuDataAccessAllowed(@company,@user,RequesterUserID,N'69002',N'EDIT')=1) OR (@create=1 AND CreateBy=@user AND RequesterUserID=@user))", db, tx);
        Add(read,"@edit",SqlDbType.Bit,canEdit);Add(read,"@create",SqlDbType.Bit,canCreate);
        Add(read,"@company",SqlDbType.BigInt,company);Add(read,"@id",SqlDbType.BigInt,id);Add(read,"@user",SqlDbType.BigInt,user);
        string number, status; long createdBy, owner;
        await using(var r=await read.ExecuteReaderAsync(token)) {
            if(!await r.ReadAsync(token)) return NotFound();
            number=r.GetString(0);status=r.GetString(1);createdBy=Convert.ToInt64(r.GetValue(2));owner=Convert.ToInt64(r.GetValue(3));
        }
        if(!canEdit && (!canCreate || createdBy!=user)) return Forbid();
        if(status=="APPROVED") {await tx.CommitAsync(token);return Ok(new {immediateApproved=true,statusCode=status});}
        if(status!="DRAFT") return Conflict(new {message="สถานะเอกสารไม่รองรับการบันทึก"});
        await using var returned=new SqlCommand("SELECT COUNT(*) FROM dbo.TDSTPurchaseApprovalReturn WHERE CompanyID=@company AND RequestID=@id AND IsEditing=1",db,tx);
        Add(returned,"@company",SqlDbType.BigInt,company); Add(returned,"@id",SqlDbType.BigInt,id);
        var returning=Convert.ToInt32(await returned.ExecuteScalarAsync(token))>0;
        var immediate=!returning && owner==user && await ImmediateApprovalPolicy.IsSelectedAsync(db,tx,company,"69002",user,token);
        if(immediate) {
            await using var update=new SqlCommand("UPDATE dbo.TDAPPurchaseRequest SET StatusCode=N'APPROVED',UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND RequestID=@id AND StatusCode=N'DRAFT'",db,tx);
            Add(update,"@company",SqlDbType.BigInt,company);Add(update,"@id",SqlDbType.BigInt,id);Add(update,"@user",SqlDbType.BigInt,user);
            await update.ExecuteNonQueryAsync(token);
            await QueueNotificationAsync(db,tx,company,user,id,number,"APPROVED",true,token);
            await PostApprovalWorkflow.BeginAsync(db,tx,company,"69002",id,user,null,token);
        }
        await tx.CommitAsync(token);
        return Ok(new {immediateApproved=immediate,statusCode=immediate?"APPROVED":"DRAFT"});
    }

    [HttpPost("{id:long}/submit")]
    public async Task<IActionResult> Submit(long id, CancellationToken token = default)
    {
        if (!TryScope(out var company, out var user)) return Forbid();
        await using var db = new SqlConnection(ConnectionString); await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "EDIT", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        try
        {
            await using var config = new SqlCommand("""
SELECT COALESCE(S.IsEnabled,CONVERT(bit,1)),COALESCE(S.ImmediateApprovalEnabled,CONVERT(bit,0)),
       CASE WHEN A.PatternCode IS NULL THEN CONVERT(bit,0) ELSE CONVERT(bit,1) END,COALESCE(PC.PatternType,N'')
FROM (SELECT @company CompanyID) C
LEFT JOIN dbo.TDSTMenuApprovalSwitch S ON S.CompanyID=C.CompanyID AND S.MenuCode=N'69002'
LEFT JOIN dbo.TDSTMenuApprovalAssignment A ON A.CompanyID=C.CompanyID AND A.MenuCode=N'69002'
LEFT JOIN dbo.TDSTApprovalPatternCatalog PC ON PC.CompanyID=A.CompanyID AND PC.PatternCode=A.PatternCode;
""", db, tx);
            Add(config,"@company",SqlDbType.BigInt,company); await using var configReader=await config.ExecuteReaderAsync(token);
            await configReader.ReadAsync(token); var enabled=configReader.GetBoolean(0); var configured=configReader.GetBoolean(2); await configReader.CloseAsync();
            var immediate=await ImmediateApprovalPolicy.IsSelectedAsync(db,tx,company,"69002",user,token);
            await using(var returnCheck=new SqlCommand("SELECT COUNT(*) FROM dbo.TDSTPurchaseApprovalReturn WHERE CompanyID=@company AND RequestID=@id AND IsEditing=1",db,tx)) {
                Add(returnCheck,"@company",SqlDbType.BigInt,company);Add(returnCheck,"@id",SqlDbType.BigInt,id);
                if(Convert.ToInt32(await returnCheck.ExecuteScalarAsync(token))>0) {await tx.RollbackAsync(token);return Conflict(new {message="กรุณาตรวจสอบสายอนุมัติและส่งเอกสารที่ตีกลับใหม่"});}
            }
            configured = configured || immediate;
            if (!enabled || !configured) { await tx.RollbackAsync(token); return Conflict(new { message="ยังไม่ได้กำหนดรูปแบบอนุมัติ",description="กรุณากำหนดรูปแบบอนุมัติของใบแจ้งความต้องการสินค้าก่อนส่งเอกสาร" }); }
            // Legacy submit must not create a request without a confirmed route.
            if (!immediate) { await tx.RollbackAsync(token); return Conflict(new { message="กรุณาเปิดหน้าจอใหม่",description="กรุณาโหลดหน้าจอใหม่เพื่อตรวจสอบและยืนยันสายอนุมัติก่อนส่งเอกสาร" }); }
            var status=immediate ? "APPROVED" : "SUBMITTED";
            await using var update = new SqlCommand("""
UPDATE dbo.TDAPPurchaseRequest SET StatusCode=@status,UpdateDate=SYSUTCDATETIME(),UpdateBy=@user
OUTPUT INSERTED.RequestNo
WHERE RequestID=@id AND CompanyID=@company AND RequesterUserID=@user AND StatusCode=N'DRAFT';
""",db,tx);
            Add(update,"@status",SqlDbType.NVarChar,status);Add(update,"@user",SqlDbType.BigInt,user);Add(update,"@id",SqlDbType.BigInt,id);Add(update,"@company",SqlDbType.BigInt,company);
            var requestNo=await update.ExecuteScalarAsync(token) as string;
            if (string.IsNullOrWhiteSpace(requestNo)) { await tx.RollbackAsync(token); return Conflict(new { message="ส่งอนุมัติไม่ได้",description="พบว่าเอกสารไม่ใช่แบบร่าง หรือผู้จัดทำไม่ตรงกับผู้ใช้งาน" }); }
            await QueueNotificationAsync(db,tx,company,user,id,requestNo,immediate ? "APPROVED" : "APPROVAL_REQUESTED", immediate,token);
            if (immediate) await PostApprovalWorkflow.BeginAsync(db,tx,company,"69002",id,user,null,token);
            await tx.CommitAsync(token);
            return Ok(new { requestId=id,statusCode=status,immediateApproved=immediate });
        }
        catch { await tx.RollbackAsync(token); throw; }
    }

    private static async Task QueueNotificationAsync(SqlConnection db, SqlTransaction tx, long company, long actor, long requestId, string requestNo, string eventCode, bool includeRequester, CancellationToken token)
    {
        var title=eventCode=="APPROVED" ? "ใบแจ้งความต้องการสินค้าอนุมัติแล้ว" : "ใบแจ้งความต้องการสินค้าส่งขออนุมัติ";
        var message=eventCode=="APPROVED" ? $"ใบแจ้งความต้องการสินค้า {requestNo} อนุมัติแล้ว" : $"มีใบแจ้งความต้องการสินค้า {requestNo} ส่งขออนุมัติ";
        const string sql="""
;WITH TargetUsers AS (
 SELECT UE.UserID FROM dbo.TDSTCompanyNotificationRecipient R
 JOIN dbo.TDADEmployee E ON E.CompanyID=R.CompanyID AND E.EmployeeID=R.TargetID AND E.IsActive=1
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
 JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
 WHERE R.CompanyID=@company AND R.MenuCode=N'69002' AND R.EventCode=@event AND R.RecipientType='EMPLOYEE'
 UNION
 SELECT UE.UserID FROM dbo.TDSTCompanyNotificationRecipient R
 JOIN dbo.TDADEmployee E ON E.CompanyID=R.CompanyID AND E.DivisionOrgUnitID=R.TargetID AND E.IsActive=1
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
 JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
 WHERE R.CompanyID=@company AND R.MenuCode=N'69002' AND R.EventCode=@event AND R.RecipientType='DIVISION'
 UNION
 SELECT UE.UserID FROM dbo.TDSTCompanyNotificationRecipient R
 JOIN dbo.TDADEmployee E ON E.CompanyID=R.CompanyID AND E.DepartmentOrgUnitID=R.TargetID AND E.IsActive=1
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
 JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
 WHERE R.CompanyID=@company AND R.MenuCode=N'69002' AND R.EventCode=@event AND R.RecipientType='DEPARTMENT'
 UNION SELECT RequesterUserID FROM dbo.TDAPPurchaseRequest WHERE CompanyID=@company AND RequestID=@request AND @includeRequester=1
)
INSERT dbo.TDSTNotificationOutbox(CompanyID,RecipientUserID,SourceProject,SourceType,SourceID,Title,Message,IdempotencyKey,CreatedBy)
SELECT @company,T.UserID,N'LAOO_PURCHASING',CASE WHEN @event=N'APPROVED' THEN N'PURCHASE_REQUEST_APPROVED' ELSE N'PURCHASE_REQUEST_APPROVAL_REQUESTED' END,@request,@title,@message,
 CONCAT(N'purchase-request:',@request,N':',@event,N':',T.UserID),@actor
FROM (SELECT DISTINCT UserID FROM TargetUsers WHERE UserID IS NOT NULL) T
JOIN dbo.TDSTCompanyNotificationMenu M ON M.CompanyID=@company AND M.MenuCode=N'69002' AND M.IsEnabled=1
JOIN dbo.TDSTCompanyNotificationEvent C ON C.CompanyID=@company AND C.MenuCode=N'69002' AND C.EventCode=@event AND C.IsEnabled=1 AND C.RealtimeEnabled=1
JOIN dbo.TDADUser U ON U.CompanyID=@company AND U.UserID=T.UserID AND U.IsActive=1
LEFT JOIN dbo.TDADPersonNotificationPreference NP ON NP.CompanyID=U.CompanyID AND NP.PersonID=U.PersonID
WHERE COALESCE(NP.NotifyInSystem,CONVERT(bit,1))=1
 AND NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox O WHERE O.CompanyID=@company AND O.SourceProject=N'LAOO_PURCHASING' AND O.IdempotencyKey=CONCAT(N'purchase-request:',@request,N':',@event,N':',T.UserID));
""";
        await using var command=new SqlCommand(sql,db,tx);Add(command,"@company",SqlDbType.BigInt,company);Add(command,"@actor",SqlDbType.BigInt,actor);Add(command,"@request",SqlDbType.BigInt,requestId);Add(command,"@event",SqlDbType.NVarChar,eventCode);Add(command,"@includeRequester",SqlDbType.Bit,includeRequester);Add(command,"@title",SqlDbType.NVarChar,title);Add(command,"@message",SqlDbType.NVarChar,message);await command.ExecuteNonQueryAsync(token);
    }

    [HttpPost("{requestId:long}/details/{detailId:long}/attachments"), RequestSizeLimit(3 * 1024 * 1024)]
    public async Task<IActionResult> Upload(long requestId, long detailId, IFormFile file, CancellationToken token = default)
    {
        if (file.Length <= 0 || file.Length > 3 * 1024 * 1024) return BadRequest(new { message = "ไฟล์ไม่ถูกต้อง", description = "ไฟล์ต้องมีขนาดไม่เกิน 3 MiB" });
        var ext = Path.GetExtension(file.FileName).ToLowerInvariant(); var allowed = new[] { ".jpg", ".jpeg", ".png", ".webp", ".pdf", ".doc", ".docx", ".xls", ".xlsx" }; if (!allowed.Contains(ext)) return BadRequest(new { message = "ชนิดไฟล์ไม่รองรับ", description = "รองรับรูปภาพและเอกสารสำนักงาน" });
        if (!TryScope(out var company, out var user)) return Forbid();
        await using var db = new SqlConnection(ConnectionString); await db.OpenAsync(token);
        var canCreate = await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "CREATE", token);
        var canEdit = await CompanyMenuAccess.IsAllowedAsync(db, User, "69002", "EDIT", token);
        if (!canCreate && !canEdit) return Forbid();
        await using var tx = await db.BeginTransactionAsync(token);
        await using var check = new SqlCommand("SELECT COUNT(1) FROM dbo.TDAPPurchaseRequestDetail d JOIN dbo.TDAPPurchaseRequest h WITH (UPDLOCK,HOLDLOCK) ON h.RequestID=d.RequestID WHERE h.CompanyID=@company AND d.RequestID=@request AND d.DetailID=@detail AND h.StatusCode=N'DRAFT' AND ((@canEdit=1 AND dbo.LaooMenuDataAccessAllowed(@company,@user,h.RequesterUserID,N'69002',N'EDIT')=1) OR (@canCreate=1 AND h.CreateBy=@user AND h.RequesterUserID=@user))", db, (SqlTransaction)tx); Add(check, "@company", SqlDbType.BigInt, company); Add(check, "@user", SqlDbType.BigInt, user); Add(check, "@request", SqlDbType.BigInt, requestId); Add(check, "@detail", SqlDbType.BigInt, detailId); Add(check,"@canEdit",SqlDbType.Bit,canEdit); Add(check,"@canCreate",SqlDbType.Bit,canCreate); if (Convert.ToInt32(await check.ExecuteScalarAsync(token)) != 1) return NotFound();
        var stored = $"{Guid.NewGuid():N}{ext}"; var relative = Path.Combine("uploads", "purchasing", company.ToString(CultureInfo.InvariantCulture), requestId.ToString(CultureInfo.InvariantCulture), detailId.ToString(CultureInfo.InvariantCulture), stored); var full = Path.Combine(environment.WebRootPath ?? Path.Combine(environment.ContentRootPath, "wwwroot"), relative); Directory.CreateDirectory(Path.GetDirectoryName(full)!); await using (var output = System.IO.File.Create(full)) await file.CopyToAsync(output, token);
        await using var insert = new SqlCommand("INSERT dbo.TDAPPurchaseRequestAttachment(RequestID,DetailID,FileName,StoredPath,ContentType,FileSize,CreateBy) OUTPUT INSERTED.AttachmentID VALUES(@request,@detail,@name,@path,@type,@size,@user)", db, (SqlTransaction)tx); Add(insert, "@request", SqlDbType.BigInt, requestId); Add(insert, "@detail", SqlDbType.BigInt, detailId); Add(insert, "@name", SqlDbType.NVarChar, Path.GetFileName(file.FileName)); Add(insert, "@path", SqlDbType.NVarChar, relative.Replace('\\', '/')); Add(insert, "@type", SqlDbType.NVarChar, file.ContentType ?? "application/octet-stream"); Add(insert, "@size", SqlDbType.BigInt, file.Length); Add(insert, "@user", SqlDbType.BigInt, user); var id = Convert.ToInt64(await insert.ExecuteScalarAsync(token)); await LogSubmittedChange(db,(SqlTransaction)tx,company,user,requestId,"ADD_FILE",token);
            await tx.CommitAsync(token); return Ok(new { attachmentId = id, fileName = Path.GetFileName(file.FileName), url = $"/api/purchasing/requests/{requestId}/attachments/{id}" });
    }

    [HttpGet("{requestId:long}/attachments/{attachmentId:long}")]
    public async Task<IActionResult> ReadAttachment(long requestId, long attachmentId, CancellationToken token = default, bool responsibleQueue = false)
    {
        if (!TryScope(out var company, out var user)) return Forbid();
        await using var db = new SqlConnection(ConnectionString); await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db, User, responsibleQueue ? "69003" : "69002", "VIEW", token)) return Forbid();
        await using var cmd = new SqlCommand("SELECT a.StoredPath,a.FileName,a.ContentType FROM dbo.TDAPPurchaseRequestAttachment a JOIN dbo.TDAPPurchaseRequest h ON h.RequestID=a.RequestID WHERE h.CompanyID=@company AND h.RequestID=@request AND a.AttachmentID=@attachment AND (@queue=0 OR h.StatusCode='APPROVED') AND ((@queue=0 AND dbo.LaooMenuDataAccessAllowed(@company,@user,h.RequesterUserID,N'69002',N'VIEW')=1) OR (@queue=1 AND EXISTS(SELECT 1 FROM dbo.PurchasingQueueItems(@company,@user,h.RequestID) visible WHERE visible.DetailID=a.DetailID)))", db);
        cmd.Parameters.AddWithValue("@queue", responsibleQueue); Add(cmd,"@company",SqlDbType.BigInt,company); Add(cmd,"@user",SqlDbType.BigInt,user); Add(cmd,"@request",SqlDbType.BigInt,requestId); Add(cmd,"@attachment",SqlDbType.BigInt,attachmentId);
        await using var reader=await cmd.ExecuteReaderAsync(token); if(!await reader.ReadAsync(token))return NotFound();
        var path=SafeAttachmentPath(company,requestId,reader.GetString(0)); var name=reader.GetString(1);var type=reader.GetString(2);
        if(path is null || !System.IO.File.Exists(path))return NotFound();
        var bytes=await System.IO.File.ReadAllBytesAsync(path,token); return Ok(new {name,contentType=type,base64=Convert.ToBase64String(bytes)});
    }

    [HttpDelete("{requestId:long}/attachments/{attachmentId:long}")]
    public async Task<IActionResult> DeleteAttachment(long requestId, long attachmentId, CancellationToken token = default)
    {
        if (!TryScope(out var company, out var user)) return Forbid();
        await using var db=new SqlConnection(ConnectionString); await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedAsync(db,User,"69002","EDIT",token)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(token);
        try {
            await using var select=new SqlCommand("SELECT a.StoredPath FROM dbo.TDAPPurchaseRequestAttachment a JOIN dbo.TDAPPurchaseRequest h WITH (UPDLOCK,HOLDLOCK) ON h.RequestID=a.RequestID WHERE h.CompanyID=@company AND h.RequestID=@request AND h.StatusCode=N'DRAFT' AND a.AttachmentID=@attachment AND dbo.LaooMenuDataAccessAllowed(@company,@user,h.RequesterUserID,N'69002',N'EDIT')=1",db,tx);
            Add(select,"@company",SqlDbType.BigInt,company); Add(select,"@user",SqlDbType.BigInt,user); Add(select,"@request",SqlDbType.BigInt,requestId); Add(select,"@attachment",SqlDbType.BigInt,attachmentId);
            var stored=await select.ExecuteScalarAsync(token) as string; if(stored is null){await tx.RollbackAsync(token);return NotFound();}
            var path=SafeAttachmentPath(company,requestId,stored); if(path is null){await tx.RollbackAsync(token);return Conflict(new {message="ตำแหน่งไฟล์แนบไม่ถูกต้อง"});}
            await using var delete=new SqlCommand("DELETE dbo.TDAPPurchaseRequestAttachment WHERE RequestID=@request AND AttachmentID=@attachment",db,tx);Add(delete,"@request",SqlDbType.BigInt,requestId);Add(delete,"@attachment",SqlDbType.BigInt,attachmentId);await delete.ExecuteNonQueryAsync(token);
            await LogSubmittedChange(db,(SqlTransaction)tx,company,user,requestId,"REMOVE_FILE",token);
            await tx.CommitAsync(token);var cleanupFailed=false;try{System.IO.File.Delete(path);}catch(IOException){cleanupFailed=true;}catch(UnauthorizedAccessException){cleanupFailed=true;}return Ok(new {attachmentCleanupFailed=cleanupFailed});
        } catch { await tx.RollbackAsync(token); throw; }
    }

    private static async Task LogSubmittedChange(SqlConnection db, SqlTransaction tx, long company, long user, long request, string action, CancellationToken token)
    {
        await using var log = new SqlCommand("""
            INSERT dbo.TDSTPurchaseApprovalHistory(CompanyID,RequestID,EventCode,ActorUserID)
            SELECT @company,@id,@action,@user
            WHERE EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalHistory
                WHERE CompanyID=@company AND RequestID=@id AND EventCode='SUBMITTED')
            """, db, tx);
        Add(log,"@company",SqlDbType.BigInt,company);
        Add(log,"@id",SqlDbType.BigInt,request);
        Add(log,"@action",SqlDbType.VarChar,action);
        Add(log,"@user",SqlDbType.BigInt,user);
        await log.ExecuteNonQueryAsync(token);
    }

    private string? SafeAttachmentPath(long company,long requestId,string stored)
    {
        var webRoot=environment.WebRootPath ?? Path.Combine(environment.ContentRootPath,"wwwroot");
        var root=Path.GetFullPath(Path.Combine(webRoot,"uploads","purchasing",company.ToString(CultureInfo.InvariantCulture),requestId.ToString(CultureInfo.InvariantCulture)))+Path.DirectorySeparatorChar;
        var full=Path.GetFullPath(Path.Combine(webRoot,stored.Replace('/',Path.DirectorySeparatorChar)));
        return full.StartsWith(root,OperatingSystem.IsWindows()?StringComparison.OrdinalIgnoreCase:StringComparison.Ordinal)?full:null;
    }

    private static async Task<string?> AllocateRequestNumber(SqlConnection db, SqlTransaction tx, long company, CancellationToken token)
    {
        await using var command = new SqlCommand(Laoo.Shared.Contracts.DocumentNumbering.Sql("69002"), db, tx);
        Add(command, "@company", SqlDbType.BigInt, company);
        return await command.ExecuteScalarAsync(token) as string;
    }

    private bool TryScope(out long company, out long user)
    {
        company = 0; user = 0;
        return User.FindFirst("user_type")?.Value == "COMPANY_USER"
            && long.TryParse(User.FindFirst("company_id")?.Value, out company) && company > 0
            && long.TryParse(User.FindFirst("user_id")?.Value, out user) && user > 0;
    }
    private static void Add(SqlCommand command, string name, SqlDbType type, object value) { var p = command.Parameters.Add(name, type); p.Value = value; }
    private static object ReferenceValue(string? value) => string.IsNullOrWhiteSpace(value) ? DBNull.Value : value.Trim();
    private static bool ValidDate(string? value, bool optional) => string.IsNullOrWhiteSpace(value) ? optional : DateTime.TryParseExact(value,"yyyy-MM-dd",CultureInfo.InvariantCulture,DateTimeStyles.None,out var date) && date.Year is >= 1900 and <= 2100;
    private static bool ValidVendor(PurchaseRequestDetailWriteRequest x) => (x.Vendor1Phone?.Length ?? 0) <= 50 && (x.Vendor2Phone?.Length ?? 0) <= 50 && (x.Vendor1Name?.Length ?? 0) <= 200 && (x.Vendor2Name?.Length ?? 0) <= 200 && (x.Vendor1Remark?.Length ?? 0) <= 500 && (x.Vendor2Remark?.Length ?? 0) <= 500 && x.Vendor1CreditDays is not < 0 && x.Vendor2CreditDays is not < 0;
    private static bool ValidReference(string? value) => string.IsNullOrWhiteSpace(value) || (value.Trim().Length <= 2048 && Uri.TryCreate(value.Trim(),UriKind.Absolute,out var uri) && !string.IsNullOrEmpty(uri.Host) && (uri.Scheme==Uri.UriSchemeHttp || uri.Scheme==Uri.UriSchemeHttps));
    private static void AddDetailParameters(SqlCommand detail,long requestId,PurchaseRequestDetailWriteRequest item,int sort) {
        Add(detail,"@request",SqlDbType.BigInt,requestId);Add(detail,"@item",SqlDbType.NVarChar,item.ItemText.Trim());Add(detail,"@quantity",SqlDbType.Decimal,item.Quantity??(object)DBNull.Value);Add(detail,"@min",SqlDbType.Decimal,item.EstimatedMin??(object)DBNull.Value);Add(detail,"@max",SqlDbType.Decimal,item.EstimatedMax??(object)DBNull.Value);Add(detail,"@remark",SqlDbType.NVarChar,item.Remark??(object)DBNull.Value);Add(detail,"@needed",SqlDbType.Date,DateTime.TryParse(item.NeededDate,CultureInfo.InvariantCulture,DateTimeStyles.None,out var needed)?needed.Date:DBNull.Value);Add(detail,"@urgency",SqlDbType.TinyInt,item.UrgencyLevel);Add(detail,"@sort",SqlDbType.Int,sort);
        Add(detail,"@url1",SqlDbType.NVarChar,string.IsNullOrWhiteSpace(item.ReferenceUrl1)?DBNull.Value:item.ReferenceUrl1.Trim());Add(detail,"@url2",SqlDbType.NVarChar,string.IsNullOrWhiteSpace(item.ReferenceUrl2)?DBNull.Value:item.ReferenceUrl2.Trim());Add(detail,"@url3",SqlDbType.NVarChar,string.IsNullOrWhiteSpace(item.ReferenceUrl3)?DBNull.Value:item.ReferenceUrl3.Trim());
        Add(detail,"@vendor1Phone",SqlDbType.NVarChar,ReferenceValue(item.Vendor1Phone));Add(detail,"@vendor2Phone",SqlDbType.NVarChar,ReferenceValue(item.Vendor2Phone));Add(detail,"@vendor1Name",SqlDbType.NVarChar,ReferenceValue(item.Vendor1Name));Add(detail,"@vendor1Days",SqlDbType.Int,item.Vendor1CreditDays??(object)DBNull.Value);Add(detail,"@vendor1Remark",SqlDbType.NVarChar,ReferenceValue(item.Vendor1Remark));Add(detail,"@vendor2Name",SqlDbType.NVarChar,ReferenceValue(item.Vendor2Name));Add(detail,"@vendor2Days",SqlDbType.Int,item.Vendor2CreditDays??(object)DBNull.Value);Add(detail,"@vendor2Remark",SqlDbType.NVarChar,ReferenceValue(item.Vendor2Remark));
        Add(detail,"@detailPo",SqlDbType.NVarChar,ReferenceValue(item.PreviousPoNo));Add(detail,"@detailPr",SqlDbType.NVarChar,ReferenceValue(item.PreviousPrNo));Add(detail,"@hasDetailPo",SqlDbType.Bit,item.HasPreviousPoNo);Add(detail,"@hasDetailPr",SqlDbType.Bit,item.HasPreviousPrNo);
    }
}

public sealed class PurchaseRequestWriteRequest
{
    private string? _previousPoNo, _previousPrNo;
    [JsonIgnore] public bool HasPreviousPoNo { get; private set; }
    [JsonIgnore] public bool HasPreviousPrNo { get; private set; }
    public string? PreviousPoNo { get => _previousPoNo; set { _previousPoNo=value; HasPreviousPoNo=true; } }
    public string? PreviousPrNo { get => _previousPrNo; set { _previousPrNo=value; HasPreviousPrNo=true; } }
    public string? RequestNo { get; init; }
    public string? RequestDate { get; init; }
    public long? DivisionId { get; init; }
    public long? DepartmentId { get; init; }
    public string? Remark { get; init; }
    public List<PurchaseRequestDetailWriteRequest> Details { get; init; } = [];
}
public sealed class PurchaseRequestDetailWriteRequest
{
    private string? _previousPoNo, _previousPrNo;
    [JsonIgnore] public bool HasPreviousPoNo { get; private set; }
    [JsonIgnore] public bool HasPreviousPrNo { get; private set; }
    public string? PreviousPoNo { get => _previousPoNo; set { _previousPoNo=value; HasPreviousPoNo=true; } }
    public string? PreviousPrNo { get => _previousPrNo; set { _previousPrNo=value; HasPreviousPrNo=true; } }
    public long? DetailId { get; init; }
    public string ItemText { get; init; } = string.Empty;
    public decimal? Quantity { get; init; }
    public decimal? EstimatedMin { get; init; }
    public decimal? EstimatedMax { get; init; }
    public string? Remark { get; init; }
    public string? NeededDate { get; init; }
    public byte UrgencyLevel { get; init; }
    public string? ReferenceUrl1 { get; init; }
    public string? ReferenceUrl2 { get; init; }
    public string? ReferenceUrl3 { get; init; }
    public string? Vendor1Phone { get; init; }
    public string? Vendor2Phone { get; init; }
    public string? Vendor1Name { get; init; }
    public int? Vendor1CreditDays { get; init; }
    public string? Vendor1Remark { get; init; }
    public string? Vendor2Name { get; init; }
    public int? Vendor2CreditDays { get; init; }
    public string? Vendor2Remark { get; init; }
}
