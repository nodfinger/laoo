using System.Data;
using Laoo.Shared.Contracts;
using LaooApi.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

public sealed partial class TravelClaimController
{
    public sealed record DocumentActionInput(string Action, string? Reason, string? ReturnRestartMode = null);

    [HttpPost("{id:long}/document-action")]
    public async Task<IActionResult> DocumentAction(long id,DocumentActionInput input,CancellationToken token)
    {
        var action=input?.Action?.Trim().ToUpperInvariant();
        var reason=input?.Reason?.Trim();
        if(action is not ("RETURN" or "CANCEL" or "HOLD" or "RESUME" or "RESUME_EDIT") || reason?.Length>500 || (action=="RETURN" && string.IsNullOrEmpty(reason)))
            return BadRequest(new {message="กรุณาตรวจสอบรายการและเหตุผล"});
        await using var db=await RegistryControllerSupport.Open(configuration,token);
        if(CompanyId<=0 || UserId<=0 || !await Allowed(db,"VIEW",token))return Forbid();
        var canEdit=await Allowed(db,"EDIT",token);
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,token);
        var owner=await ClaimOwner(db,tx,id,true,token);if(owner is null)return NotFound();
        if(action is not ("RESUME" or "RESUME_EDIT") && !await CompanyApprovalAvailability.IsEnabledAsync(db,tx,CompanyId,"66001",token))return Conflict(new {message="ระบบอนุมัติของเอกสารนี้ปิดใช้งาน"});
        await using var state=new SqlCommand("""
SELECT COALESCE(C.ApprovalStatus,'DRAFT'),C.HoldPreviousStatus,
 COALESCE(S.AllowReturn,CAST(0 AS bit)),COALESCE(S.AllowCancel,CAST(0 AS bit)),COALESCE(S.AllowHold,CAST(0 AS bit)),COALESCE(S.ReturnRestartMode,'RESTART')
FROM dbo.TDSTTravelClaim C LEFT JOIN dbo.TDSTMenuApprovalSwitch S WITH(UPDLOCK,HOLDLOCK) ON S.CompanyID=C.CompanyID AND S.MenuCode=N'66001'
WHERE C.CompanyID=@company AND C.Id=@id;
""",db,tx);
        state.Parameters.AddWithValue("@company",CompanyId);state.Parameters.AddWithValue("@id",id);
        string status,returnPolicy;string? prior;bool allowReturn,allowCancel,allowHold;
        await using(var r=await state.ExecuteReaderAsync(token)) {if(!await r.ReadAsync(token))return NotFound();status=r.GetString(0);prior=r.IsDBNull(1)?null:r.GetString(1);allowReturn=r.GetBoolean(2);allowCancel=r.GetBoolean(3);allowHold=r.GetBoolean(4);returnPolicy=r.GetString(5);}
        var ownerCanEdit=owner==UserId && canEdit && await RowAllowed(db,tx,UserId,"EDIT",token);
        var currentApprover=false;
        if(status=="PENDING" && action is ("RETURN" or "CANCEL" or "HOLD")) {
            await using var check=new SqlCommand("SELECT COUNT_BIG(*) "+InboxFrom+" AND C.Id=@id",db,tx);
            check.Parameters.AddWithValue("@company",CompanyId);check.Parameters.AddWithValue("@user",UserId);check.Parameters.AddWithValue("@id",id);
            currentApprover=Convert.ToInt64(await check.ExecuteScalarAsync(token))>0;
        }
        var next=action=="RESUME_EDIT" && ownerCanEdit && status=="HOLD" && prior is ("DRAFT" or "RETURNED" or "PENDING")
            ? prior=="PENDING"?"DRAFT":prior
            : ApprovalDocumentActions.Resolve(action,status,prior,ownerCanEdit,currentApprover,allowReturn,allowCancel,allowHold);
        if(next is null)return Conflict(new {message="ไม่สามารถดำเนินการกับสถานะหรือสิทธิ์ปัจจุบันได้"});
        int? returnStep=null;string? returnMode=null;
        if(action=="RETURN") {
            await using var stepQuery=new SqlCommand("SELECT TOP(1) StepNo FROM dbo.VTravelCurrentApprover WHERE CompanyID=@company AND ClaimID=@id ORDER BY StepNo",db,tx);
            stepQuery.Parameters.AddWithValue("@company",CompanyId);stepQuery.Parameters.AddWithValue("@id",id);
            var stepValue=await stepQuery.ExecuteScalarAsync(token);
            if(stepValue is null)return Conflict(new {message="ไม่พบลำดับอนุมัติปัจจุบัน"});
            returnStep=Convert.ToInt32(stepValue);
            returnMode=returnStep==1?"RESTART":returnPolicy=="CHOOSE"?input?.ReturnRestartMode:returnPolicy;
            if(returnMode is not ("RESTART" or "CONTINUE"))return BadRequest(new {message="กรุณาเลือกวิธีส่งขออนุมัติใหม่"});
        }
        if (action == "CANCEL" || (action == "RETURN" && returnMode == "RESTART") || (action == "RESUME_EDIT" && prior == "PENDING"))
        {
            var special = await LockSpecialIfAvailableAsync(db, tx, id, token);
            if (special is not null)
                await SpecialApprovalInstanceStore.CloseAsync(db, tx, CompanyId, "66001", id, special,
                    action == "CANCEL" ? "CANCELLED" : action == "RETURN" ? "RETURNED" : "WITHDRAWN", token);
        }
        await using var save=new SqlCommand("""
IF @action='RESUME_EDIT' AND @prior='PENDING' BEGIN DELETE dbo.TDSTTravelApprovalStageCandidate WHERE CompanyID=@company AND ClaimID=@id; DELETE dbo.TDSTTravelApprovalStagePosition WHERE CompanyID=@company AND ClaimID=@id; DELETE dbo.TDSTTravelApprovalStage WHERE CompanyID=@company AND ClaimID=@id; DELETE dbo.TDSTTravelApprovalStep WHERE CompanyID=@company AND ClaimID=@id; END;
UPDATE dbo.TDSTTravelClaim SET ApprovalStatus=@next,HoldPreviousStatus=CASE WHEN @action='HOLD' THEN @status ELSE NULL END,SubmittedBy=CASE WHEN @action='RESUME_EDIT' AND @prior='PENDING' THEN NULL ELSE SubmittedBy END,UpdatedAt=SYSUTCDATETIME(),UpdatedBy=@user WHERE CompanyID=@company AND Id=@id;
INSERT dbo.TDSTTravelApprovalHistory(CompanyID,ClaimID,EventCode,ActorUserID,Reason,StepNo,ReturnRestartMode) VALUES(@company,@id,CASE WHEN @action='RESUME_EDIT' THEN 'RESUME' ELSE @action END,@user,@reason,@step,@returnMode);
IF @action='RESUME_EDIT' AND @prior='PENDING' INSERT dbo.TDSTTravelApprovalHistory(CompanyID,ClaimID,EventCode,ActorUserID) VALUES(@company,@id,'WITHDRAWN',@user);
""",db,tx);
        save.Parameters.AddWithValue("@company",CompanyId);save.Parameters.AddWithValue("@id",id);save.Parameters.AddWithValue("@user",UserId);save.Parameters.AddWithValue("@next",next);save.Parameters.AddWithValue("@status",status);save.Parameters.AddWithValue("@action",action);save.Parameters.Add("@reason",SqlDbType.NVarChar,500).Value=(object?)reason??DBNull.Value;
        save.Parameters.AddWithValue("@step",(object?)returnStep??DBNull.Value);save.Parameters.AddWithValue("@returnMode",(object?)returnMode??DBNull.Value);
        save.Parameters.AddWithValue("@prior",(object?)prior??DBNull.Value);
        await save.ExecuteNonQueryAsync(token);
        if(action=="RETURN")await TravelApprovalNotification.EnqueueReturnAsync(db,tx,CompanyId,id,UserId,token);
        if(action=="RESUME" && next=="PENDING")await TravelApprovalNotification.EnqueueAsync(db,tx,CompanyId,id,UserId,token);
        await tx.CommitAsync(token);return Ok(new {status=next});
    }
}
