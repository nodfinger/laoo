using System.Data;
using LaooApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/approval-assignment")]
public sealed class CompanyApprovalAssignmentController(IConfiguration configuration) : ControllerBase
{
    private long CompanyId => RegistryControllerSupport.ClaimLong(User,"company_id");
    private long UserId => RegistryControllerSupport.ClaimLong(User,"user_id");
    private Task<bool> Can(SqlConnection db,string menu,string action,CancellationToken ct) =>
        CompanyProjectPermission.IsAllowedAsync(db,User,menu,action,ct);
    public sealed record Input(string PatternCode);
    public sealed record PersonalInput(long RequesterEmployeeId, List<long> ApproverEmployeeIds);
    public sealed record EnabledInput(bool? Enabled);
    public sealed record DelegationInput(string Scope);
    public sealed record DocumentActionsInput(bool AllowReturn, bool AllowCancel, bool AllowHold, string? ReturnRestartMode);
    public sealed record ImmediateEmployeesInput(List<long> EmployeeIds);
    public sealed record PostApprovalInput(List<string>? Events);

    [HttpGet("purchasing-availability")]
    public async Task<IActionResult> PurchasingAvailability(CancellationToken ct)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (CompanyId <= 0 || UserId <= 0 || !await Can(db, "69001", "VIEW", ct)) return Forbid();
        var enabled = await Laoo.Shared.Contracts.CompanyApprovalAvailability.IsEnabledAsync(
            db, null, CompanyId, "69002", ct, includeDisabledMenu: true);
        return Ok(new { enabled });
    }

    [HttpGet("{menuCode}/post-approval")]
    public async Task<IActionResult> GetPostApproval(string menuCode,CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(CompanyId<=0 || UserId<=0 || !await Can(db,"68002","VIEW",ct) || !await Can(db,menuCode,"VIEW",ct)) return Forbid();
        await using var q=new SqlCommand("SELECT EventCode FROM dbo.TDSTCompanyNotificationPostApprovalEvent WHERE CompanyID=@company AND MenuCode=@menu ORDER BY SortOrder,EventCode",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@menu",menuCode);
        var events=new List<string>();await using var r=await q.ExecuteReaderAsync(ct);while(await r.ReadAsync(ct))events.Add(r.GetString(0));return Ok(new {events});
    }

    [HttpPut("{menuCode}/post-approval")]
    public async Task<IActionResult> SavePostApproval(string menuCode,PostApprovalInput input,CancellationToken ct)
    {
        var allowed = Laoo.Shared.Contracts.PostApprovalWorkflow.Events;
        var values=input?.Events;
        if(values is null || values.Any(x=>!allowed.Contains(x,StringComparer.OrdinalIgnoreCase)) || values.Distinct(StringComparer.OrdinalIgnoreCase).Count()!=values.Count || (values.Contains("CLOSE_ON_ASSIGN_SAVE",StringComparer.OrdinalIgnoreCase) && values.Any(x=>new[]{"RECEIVE_WORK","ASSIGN_RESPONSIBILITY","START_WORK"}.Contains(x,StringComparer.OrdinalIgnoreCase))))return BadRequest(new {message="เงื่อนไขเหตุการณ์ไม่ถูกต้อง"});
        values = Laoo.Shared.Contracts.PostApprovalWorkflow.Normalize(values).ToList();
        if (values.Any(code => code is "FINISH_WORK" or "REQUESTER_CLOSE" or "EVALUATE_LATER") &&
            (menuCode != "69002" || !values.Contains("FINISH_WORK") ||
             values.Contains("REQUESTER_CLOSE") == values.Contains("COMPLETED") ||
             values.Contains("CLOSE_ON_ASSIGN_SAVE") ||
             values.Contains("SEND_EVALUATION") && values.Contains("EVALUATE_LATER")))
            return BadRequest(new { message = "กรุณาตรวจสอบกติกาปิดงานและการประเมิน" });
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(CompanyId<=0 || UserId<=0 || !await Can(db,"68002","VIEW",ct) || !await Can(db,"10011","VIEW",ct) || !await Can(db,"10011","EDIT",ct) || !await Can(db,menuCode,"VIEW",ct))return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using(var check=new SqlCommand("SELECT COUNT(*) FROM dbo.TDADMainMenu M LEFT JOIN dbo.TDSTMenuApprovalSwitch S ON S.CompanyID=@company AND S.MenuCode=M.MenuCode WHERE M.MenuCode=@menu AND M.IsActive=1 AND M.IsVisible=1 AND M.RequiresApproval=1 AND COALESCE(S.IsEnabled,1)=1",db,tx)){check.Parameters.AddWithValue("@company",CompanyId);check.Parameters.AddWithValue("@menu",menuCode);if(Convert.ToInt32(await check.ExecuteScalarAsync(ct))!=1)return BadRequest(new {message="เมนูไม่เปิดใช้งานอนุมัติ"});}
        await using(var delete=new SqlCommand("DELETE FROM dbo.TDSTCompanyNotificationPostApprovalEvent WHERE CompanyID=@company AND MenuCode=@menu",db,tx)){delete.Parameters.AddWithValue("@company",CompanyId);delete.Parameters.AddWithValue("@menu",menuCode);await delete.ExecuteNonQueryAsync(ct);}
        for(var i=0;i<values.Count;i++){await using var insert=new SqlCommand("INSERT dbo.TDSTCompanyNotificationPostApprovalEvent(CompanyID,MenuCode,EventCode,SortOrder,UpdatedBy) VALUES(@company,@menu,@event,@order,@user)",db,tx);insert.Parameters.AddWithValue("@company",CompanyId);insert.Parameters.AddWithValue("@menu",menuCode);insert.Parameters.AddWithValue("@event",values[i].ToUpperInvariant());insert.Parameters.AddWithValue("@order",i+1);insert.Parameters.AddWithValue("@user",UserId);await insert.ExecuteNonQueryAsync(ct);}
        await tx.CommitAsync(ct);return Ok(new {saved=true});
    }

    [HttpGet("{menuCode}/immediate-employees")]
    public async Task<IActionResult> ImmediateEmployees(string menuCode, CancellationToken ct)
    {
        if(menuCode is not ("66001" or "69002")) return BadRequest(new {message="เอกสารนี้ยังไม่รองรับอนุมัติทันที"});
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(CompanyId<=0 || UserId<=0 || !await Can(db,"68002","VIEW",ct) || !await Can(db,menuCode,"VIEW",ct)) return Forbid();
        await using var q=new SqlCommand("""
SELECT E.EmployeeID,CASE WHEN C.EmployeeNameDisplay='NICK' AND NULLIF(E.NickName,N'') IS NOT NULL THEN E.NickName WHEN C.EmployeeNameDisplay='BOTH' AND NULLIF(E.NickName,N'') IS NOT NULL THEN CONCAT(E.FullName,N' (',E.NickName,N')') ELSE COALESCE(E.FullName,N'') END,COALESCE(D.NameTH,N''),CONVERT(bit,CASE WHEN I.EmployeeID IS NULL THEN 0 ELSE 1 END)
FROM dbo.TDADEmployee E LEFT JOIN dbo.TDADOrganizationUnit D ON D.CompanyID=E.CompanyID AND D.OrgUnitID=E.DepartmentOrgUnitID
OUTER APPLY(SELECT TOP(1) EmployeeNameDisplay FROM dbo.TDSTCompanySetUp WHERE CompanyID=E.CompanyID AND OwnerType='C' AND IsActive=1) C
LEFT JOIN dbo.TDSTMenuImmediateApprovalEmployee I ON I.CompanyID=E.CompanyID AND I.EmployeeID=E.EmployeeID AND I.MenuCode=@menu
WHERE E.CompanyID=@company AND E.IsActive=1 ORDER BY E.FullName,E.EmployeeID
""",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@menu",menuCode);
        var employees=new List<object>();await using var reader=await q.ExecuteReaderAsync(ct);
        while(await reader.ReadAsync(ct))employees.Add(new {id=reader.GetInt64(0),name=reader.GetString(1),department=reader.GetString(2),selected=reader.GetBoolean(3)});
        return Ok(new {employees});
    }

    [HttpPut("{menuCode}/immediate-employees")]
    public async Task<IActionResult> SaveImmediateEmployees(string menuCode,ImmediateEmployeesInput input,CancellationToken ct)
    {
        if(menuCode is not ("66001" or "69002")) return BadRequest(new {message="เอกสารนี้ยังไม่รองรับอนุมัติทันที"});
        if(input?.EmployeeIds is null || input.EmployeeIds.Any(x=>x<=0) || input.EmployeeIds.Distinct().Count()!=input.EmployeeIds.Count) return BadRequest();
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(CompanyId<=0 || UserId<=0 || !await Can(db,"68002","VIEW",ct) || !await Can(db,"10011","EDIT",ct) || !await Can(db,menuCode,"VIEW",ct)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using(var enabled=new SqlCommand("SELECT COALESCE((SELECT IsEnabled FROM dbo.TDSTMenuApprovalSwitch WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND MenuCode=@menu),CONVERT(bit,1))",db,tx)) {
            enabled.Parameters.AddWithValue("@company",CompanyId);enabled.Parameters.AddWithValue("@menu",menuCode);
            if(!Convert.ToBoolean(await enabled.ExecuteScalarAsync(ct))) return Conflict(new {message="กรุณาเปิดใช้งานการอนุมัติก่อนกำหนดพนักงาน"});
        }
        await using(var check=new SqlCommand("SELECT COUNT(*) FROM dbo.TDADMainMenu WHERE MenuCode=@menu AND IsActive=1 AND IsVisible=1 AND RequiresApproval=1",db,tx)) {check.Parameters.AddWithValue("@menu",menuCode);if(Convert.ToInt32(await check.ExecuteScalarAsync(ct))!=1)return BadRequest();}
        foreach(var id in input.EmployeeIds) {await using var check=new SqlCommand("SELECT COUNT(*) FROM dbo.TDADEmployee WHERE CompanyID=@company AND EmployeeID=@id AND IsActive=1",db,tx);check.Parameters.AddWithValue("@company",CompanyId);check.Parameters.AddWithValue("@id",id);if(Convert.ToInt32(await check.ExecuteScalarAsync(ct))!=1)return BadRequest(new {message="ไม่พบพนักงานที่เปิดใช้งาน"});}
        await using(var clear=new SqlCommand("DELETE FROM dbo.TDSTMenuImmediateApprovalEmployee WHERE CompanyID=@company AND MenuCode=@menu",db,tx)){clear.Parameters.AddWithValue("@company",CompanyId);clear.Parameters.AddWithValue("@menu",menuCode);await clear.ExecuteNonQueryAsync(ct);}
        foreach(var id in input.EmployeeIds){await using var add=new SqlCommand("INSERT dbo.TDSTMenuImmediateApprovalEmployee(CompanyID,MenuCode,EmployeeID,UpdateBy) VALUES(@company,@menu,@id,@user)",db,tx);add.Parameters.AddWithValue("@company",CompanyId);add.Parameters.AddWithValue("@menu",menuCode);add.Parameters.AddWithValue("@id",id);add.Parameters.AddWithValue("@user",UserId);await add.ExecuteNonQueryAsync(ct);}
        await using(var audit=new SqlCommand("UPDATE dbo.TDSTMenuApprovalSwitch SET UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND MenuCode=@menu; IF @@ROWCOUNT=0 INSERT dbo.TDSTMenuApprovalSwitch(CompanyID,MenuCode,IsEnabled,UpdateBy) VALUES(@company,@menu,1,@user)",db,tx)) {audit.Parameters.AddWithValue("@company",CompanyId);audit.Parameters.AddWithValue("@menu",menuCode);audit.Parameters.AddWithValue("@user",UserId);await audit.ExecuteNonQueryAsync(ct);}
        await tx.CommitAsync(ct);return Ok(new {count=input.EmployeeIds.Count});
    }

    [HttpGet]
    public async Task<IActionResult> List(CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(CompanyId<=0 || UserId<=0 || !await Can(db,"68002","VIEW",ct)) return Forbid();
        var canManage=await Can(db,"10011","VIEW",ct) && await Can(db,"10011","EDIT",ct);
        const string sql="""
SELECT DISTINCT M.MenuCode,M.MenuName,P.ProjectNameTH,A.PatternCode,C.PatternName,C.PatternType,P.ProjectCode,
 COALESCE(E.FullName,N''),COALESCE(E.NickName,N''),COALESCE(S.EmployeeNameDisplay,'FULL'),COALESCE(U.Username,N''),Audit.UpdateDate,
 (SELECT COUNT(DISTINCT PS.RequesterEmployeeID) FROM dbo.TDSTPersonalApprovalStep PS WHERE PS.CompanyID=@company AND PS.MenuCode=M.MenuCode),COALESCE(SW.IsEnabled,CAST(1 AS bit)),COALESCE(SW.SubmitAfterSave,CAST(0 AS bit)),COALESCE(SW.DelegateScope,'NONE'),COALESCE(SW.AllowReturn,CAST(0 AS bit)),COALESCE(SW.AllowCancel,CAST(0 AS bit)),COALESCE(SW.AllowHold,CAST(0 AS bit)),COALESCE(SW.ReturnRestartMode,'RESTART'),COALESCE(SW.ImmediateApprovalEnabled,CAST(0 AS bit)),(SELECT COUNT(*) FROM dbo.TDSTMenuImmediateApprovalEmployee IE JOIN dbo.TDADEmployee E2 ON E2.CompanyID=IE.CompanyID AND E2.EmployeeID=IE.EmployeeID AND E2.IsActive=1 WHERE IE.CompanyID=@company AND IE.MenuCode=M.MenuCode)
FROM dbo.TDADMainMenu M JOIN dbo.TDADProjectMenu PM ON PM.MenuCode=M.MenuCode AND PM.IsActive=1
JOIN dbo.TDADProject P ON P.ProjectID=PM.ProjectID AND P.IsActive=1
LEFT JOIN dbo.TDSTMenuApprovalAssignment A ON A.CompanyID=@company AND A.MenuCode=M.MenuCode
LEFT JOIN dbo.TDSTMenuApprovalSwitch SW ON SW.CompanyID=@company AND SW.MenuCode=M.MenuCode
LEFT JOIN dbo.TDSTMenuApprovalEnding AE ON AE.CompanyID=@company AND AE.MenuCode=M.MenuCode
LEFT JOIN dbo.TDSTApprovalPatternCatalog C ON C.CompanyID=A.CompanyID AND C.PatternCode=A.PatternCode
OUTER APPLY (
 SELECT TOP(1) T.UpdateBy,T.UpdateDate FROM (
  SELECT A.UpdateBy,A.UpdateDate WHERE A.MenuCode IS NOT NULL
  UNION ALL
  SELECT PS.UpdateBy,PS.UpdateDate FROM dbo.TDSTPersonalApprovalStep PS WHERE PS.CompanyID=@company AND PS.MenuCode=M.MenuCode
  UNION ALL
  SELECT SW.UpdateBy,SW.UpdateDate WHERE SW.MenuCode IS NOT NULL
  UNION ALL
  SELECT AE.UpdateBy,AE.UpdateDate WHERE AE.MenuCode IS NOT NULL
 ) T ORDER BY T.UpdateDate DESC,T.UpdateBy DESC
) Audit
LEFT JOIN dbo.TDADUser U ON U.UserID=Audit.UpdateBy AND U.CompanyID=@company
OUTER APPLY (SELECT TOP(1) E.FullName,E.NickName FROM dbo.TDADUserEmployee UE
 JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID
 WHERE UE.CompanyID=@company AND UE.UserID=Audit.UpdateBy ORDER BY UE.IsActive DESC,E.IsActive DESC,E.EmployeeID) E
OUTER APPLY (SELECT TOP(1) EmployeeNameDisplay FROM dbo.TDSTCompanySetUp WHERE CompanyID=@company AND OwnerType='C' AND IsActive=1) S
WHERE M.IsActive=1 AND M.IsVisible=1 AND M.RequiresApproval=1 ORDER BY P.ProjectNameTH,M.MenuName;
""";
        var candidates=new List<(string Code,string Name,string Project,string? PatternCode,string? PatternName,string? PatternType,string ProjectCode,string Editor,DateTime? UpdatedAt,int PersonalCount,bool Enabled,bool SubmitAfterSave,string DelegateScope,bool AllowReturn,bool AllowCancel,bool AllowHold,string ReturnRestartMode,bool ImmediateEnabled,int ImmediateCount)>();
        await using(var q=new SqlCommand(sql,db)) {
            q.Parameters.AddWithValue("@company",CompanyId);await using var r=await q.ExecuteReaderAsync(ct);
            while(await r.ReadAsync(ct)) {
                var full=r.GetString(7).Trim();var nick=r.GetString(8).Trim();var mode=r.GetString(9);var username=r.GetString(10).Trim();
                var editor=mode=="NICK" && nick.Length>0?nick:mode=="BOTH" && full.Length>0 && nick.Length>0?$"{full} ({nick})":full.Length>0?full:nick.Length>0?nick:username.Length>0?username:"-";
                candidates.Add((r.GetString(0).Trim(),r.GetString(1),r.GetString(2),r.IsDBNull(3)?null:r.GetString(3),r.IsDBNull(4)?null:r.GetString(4),r.IsDBNull(5)?null:r.GetString(5),r.GetString(6),editor,r.IsDBNull(11)?null:DateTime.SpecifyKind(r.GetDateTime(11),DateTimeKind.Utc),r.GetInt32(12),r.GetBoolean(13),r.GetBoolean(14),r.GetString(15),r.GetBoolean(16),r.GetBoolean(17),r.GetBoolean(18),r.GetString(19),r.GetBoolean(20),r.GetInt32(21)));
            }
        }
        var rows=new List<object>();
        foreach(var row in candidates) {
            if(!await Laoo.Shared.Contracts.CompanyMenuAccess.IsAllowedForProjectAsync(db,User,row.ProjectCode,row.Code,"VIEW",ct)) continue;
            var saveAndApprove = row.PatternType is "IMMEDIATE" or "SAVE_AND_APPROVE" || (row.PatternName?.Contains("บันทึกและอนุมัติ", StringComparison.Ordinal) ?? false);
            rows.Add(new {code=row.Code,name=row.Name,project=row.Project,patternCode=row.PatternCode,patternName=row.PatternName,patternType=row.PatternType,updatedByName=row.Editor,updatedAt=row.UpdatedAt,personalCount=row.PersonalCount,approvalEnabled=row.Enabled,submitAfterSave=row.SubmitAfterSave,delegateScope=row.DelegateScope,allowReturn=row.AllowReturn,allowCancel=row.AllowCancel,allowHold=row.AllowHold,returnRestartMode=row.ReturnRestartMode,immediateEnabled=row.ImmediateCount > 0,immediateCount=row.ImmediateCount});
        }
        var patterns=new List<object>();
        if(canManage) {
            await using var q=new SqlCommand("SELECT PatternCode,PatternName FROM dbo.TDSTApprovalPatternCatalog WHERE CompanyID=@company ORDER BY PatternName,PatternCode",db);
            q.Parameters.AddWithValue("@company",CompanyId);await using var r=await q.ExecuteReaderAsync(ct);
            while(await r.ReadAsync(ct)) patterns.Add(new {code=r.GetString(0),name=r.GetString(1)});
        }
        return Ok(new {rows,patterns,canManage});
    }

    [HttpPut("{menuCode}/document-actions")]
    public async Task<IActionResult> SetDocumentActions(string menuCode,DocumentActionsInput input,CancellationToken ct)
    {
        if(input is null || (input.ReturnRestartMode is not null && input.ReturnRestartMode is not ("RESTART" or "CONTINUE" or "CHOOSE")))return BadRequest();
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(CompanyId<=0 || UserId<=0 || !await Can(db,"68002","VIEW",ct) || !await Can(db,"10011","VIEW",ct) || !await Can(db,"10011","EDIT",ct) || !await Can(db,menuCode,"VIEW",ct)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WITH(UPDLOCK,HOLDLOCK) WHERE MenuCode=@menu AND IsActive=1 AND IsVisible=1 AND RequiresApproval=1) THROW 54231,N'Invalid approval menu',1;
UPDATE dbo.TDSTMenuApprovalSwitch WITH(UPDLOCK,HOLDLOCK) SET AllowReturn=@return,AllowCancel=@cancel,AllowHold=@hold,ReturnRestartMode=COALESCE(@mode,ReturnRestartMode),UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND MenuCode=@menu;
IF @@ROWCOUNT=0 INSERT dbo.TDSTMenuApprovalSwitch(CompanyID,MenuCode,IsEnabled,AllowReturn,AllowCancel,AllowHold,ReturnRestartMode,UpdateBy) VALUES(@company,@menu,1,@return,@cancel,@hold,COALESCE(@mode,'RESTART'),@user);
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@user",UserId);q.Parameters.AddWithValue("@menu",menuCode);q.Parameters.AddWithValue("@return",input.AllowReturn);q.Parameters.AddWithValue("@cancel",input.AllowCancel);q.Parameters.AddWithValue("@hold",input.AllowHold);q.Parameters.AddWithValue("@mode",(object?)input.ReturnRestartMode??DBNull.Value);
        try {await q.ExecuteNonQueryAsync(ct);await tx.CommitAsync(ct);return Ok(new {saved=true});}
        catch(SqlException ex) when(ex.Number==54231){return BadRequest(new {message="เมนูนี้ไม่รองรับการอนุมัติ"});}
    }

    [HttpPut("{menuCode}/delegate-scope")]
    public async Task<IActionResult> SetDelegateScope(string menuCode, DelegationInput input, CancellationToken ct)
    {
        if (input?.Scope is not ("NONE" or "DEPARTMENT" or "DIVISION")) return BadRequest();
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if (CompanyId<=0 || UserId<=0 || !await Can(db,"68002","VIEW",ct) || !await Can(db,"10011","VIEW",ct) || !await Can(db,"10011","EDIT",ct) || !await Can(db,menuCode,"VIEW",ct)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WITH(UPDLOCK,HOLDLOCK) WHERE MenuCode=@menu AND IsActive=1 AND IsVisible=1 AND RequiresApproval=1) THROW 54231,N'Invalid approval menu',1;
UPDATE dbo.TDSTMenuApprovalSwitch WITH(UPDLOCK,HOLDLOCK) SET DelegateScope=@scope,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND MenuCode=@menu;
IF @@ROWCOUNT=0 INSERT dbo.TDSTMenuApprovalSwitch(CompanyID,MenuCode,IsEnabled,DelegateScope,UpdateBy) VALUES(@company,@menu,1,@scope,@user);
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@user",UserId);q.Parameters.AddWithValue("@menu",menuCode);q.Parameters.AddWithValue("@scope",input.Scope);
        try { await q.ExecuteNonQueryAsync(ct);await tx.CommitAsync(ct);return Ok(new {scope=input.Scope}); }
        catch(SqlException ex) when(ex.Number==54231) { return BadRequest(); }
    }

    [HttpPut("{menuCode}/immediate-enabled")]
    public IActionResult SetImmediateEnabled(string menuCode, EnabledInput input) =>
        StatusCode(410, new {message="กรุณาใช้การกำหนดพนักงานอนุมัติทันทีรายเมนู และสวิตช์เปิดใช้งาน"});

    [HttpPut("{menuCode}/submit-after-save")]
    public IActionResult SetSubmitAfterSave(string menuCode, EnabledInput input) =>
        StatusCode(410, new {message="กรุณาใช้การกำหนดพนักงานอนุมัติทันทีรายเมนู และสวิตช์เปิดใช้งาน"});

    [HttpPut("{menuCode}/enabled")]
    public async Task<IActionResult> SetEnabled(string menuCode, EnabledInput input, CancellationToken ct)
    {
        if (input?.Enabled is null) return BadRequest();
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if (CompanyId<=0 || UserId<=0 || !await Can(db,"68002","VIEW",ct) || !await Can(db,"10011","VIEW",ct) || !await Can(db,"10011","EDIT",ct) || !await Can(db,menuCode,"VIEW",ct)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WITH(UPDLOCK,HOLDLOCK) WHERE MenuCode=@menu AND IsActive=1 AND IsVisible=1 AND RequiresApproval=1) THROW 54231,N'Menu does not support approval.',1;
UPDATE dbo.TDSTMenuApprovalSwitch WITH(UPDLOCK,HOLDLOCK) SET IsEnabled=@enabled,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND MenuCode=@menu;
IF @@ROWCOUNT=0 INSERT dbo.TDSTMenuApprovalSwitch(CompanyID,MenuCode,IsEnabled,UpdateBy) VALUES(@company,@menu,@enabled,@user);
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@user",UserId);q.Parameters.AddWithValue("@menu",menuCode);q.Parameters.AddWithValue("@enabled",input.Enabled.Value);
        try { await q.ExecuteNonQueryAsync(ct);await tx.CommitAsync(ct);return Ok(new { enabled=input.Enabled }); }
        catch(SqlException ex) when(ex.Number==54231) { return BadRequest(new { message="เมนูนี้ไม่รองรับการกำหนดอนุมัติ" }); }
    }

    [HttpPut("{menuCode}")]
    public async Task<IActionResult> Save(string menuCode,Input input,CancellationToken ct)
    {
        var pattern=input?.PatternCode?.Trim();
        if(string.IsNullOrEmpty(pattern) || pattern.Length>50) return BadRequest(new {message="กรุณาเลือกรูปแบบการอนุมัติ"});
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(CompanyId<=0 || UserId<=0 || !await Can(db,"68002","VIEW",ct) || !await Can(db,"10011","VIEW",ct) || !await Can(db,"10011","EDIT",ct) || !await Can(db,menuCode,"VIEW",ct)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WITH(UPDLOCK,HOLDLOCK) WHERE MenuCode=@menu AND IsActive=1 AND IsVisible=1 AND RequiresApproval=1)
 THROW 54231,N'Menu does not require approval.',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTApprovalPatternCatalog WITH(HOLDLOCK) WHERE CompanyID=@company AND PatternCode=@pattern)
 THROW 54232,N'Approval pattern is not available.',1;
IF @menu NOT IN(N'66001',N'69002') AND EXISTS(SELECT 1 FROM dbo.TDSTApprovalImmediatePattern WITH(HOLDLOCK) WHERE CompanyID=@company AND PatternCode=@pattern)
 THROW 54233,N'Immediate approval is not supported by this document.',1;
IF @menu<>N'66001' AND EXISTS(SELECT 1 FROM dbo.TDSTApprovalPatternCatalog WITH(HOLDLOCK) WHERE CompanyID=@company AND PatternCode=@pattern AND PatternType='SPECIAL')
 THROW 54234,N'Special approval is not supported by this document yet.',1;
UPDATE dbo.TDSTMenuApprovalAssignment WITH(UPDLOCK,HOLDLOCK) SET PatternCode=@pattern,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND MenuCode=@menu;
IF @@ROWCOUNT=0 INSERT dbo.TDSTMenuApprovalAssignment(CompanyID,MenuCode,PatternCode,UpdateBy) VALUES(@company,@menu,@pattern,@user);
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@user",UserId);q.Parameters.AddWithValue("@menu",menuCode);q.Parameters.AddWithValue("@pattern",pattern);
        try {await q.ExecuteNonQueryAsync(ct);await tx.CommitAsync(ct);return Ok(new {saved=true});}
        catch(SqlException ex) when(ex.Number==54233) {return BadRequest(new {message="รูปแบบอนุมัติทันทีไม่รองรับเมนูนี้"});}
        catch(SqlException ex) when(ex.Number==54234) {return BadRequest(new {message="แบบพิเศษยังรองรับใบเบิกค่าเดินทางเท่านั้น"});}
        catch(SqlException ex) when(ex.Number is 54231 or 54232) {return BadRequest(new {message="บันทึกไม่ได้ เมนูหรือรูปแบบอนุมัติเปลี่ยนไป กรุณาโหลดข้อมูลใหม่"});}
    }

    private async Task<bool> CanManagePersonal(SqlConnection db,string menuCode,CancellationToken ct) =>
        CompanyId>0 && UserId>0 && await Can(db,"68002","VIEW",ct) && await Can(db,"10011","VIEW",ct) &&
        await Can(db,"10011","EDIT",ct) && await Can(db,menuCode,"VIEW",ct);


    [HttpGet("{menuCode}/personal")]
    public async Task<IActionResult> Personal(string menuCode,CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await CanManagePersonal(db,menuCode,ct))return Forbid();
        await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=@menu AND IsActive=1 AND IsVisible=1 AND RequiresApproval=1) THROW 54240,N'Invalid approval menu.',1;
SELECT E.EmployeeID,COALESCE(E.FullName,N''),COALESCE(E.NickName,N''),COALESCE(D.NameTH,N''),E.IsActive,COALESCE(C.EmployeeNameDisplay,'FULL')
FROM dbo.TDADEmployee E LEFT JOIN dbo.TDADOrganizationUnit D ON D.OrgUnitID=E.DepartmentOrgUnitID AND D.CompanyID=E.CompanyID
OUTER APPLY(SELECT TOP(1) EmployeeNameDisplay FROM dbo.TDSTCompanySetUp WHERE CompanyID=@company AND OwnerType='C' AND IsActive=1) C
WHERE E.CompanyID=@company ORDER BY E.FullName,E.EmployeeID;
SELECT RequesterEmployeeID,ApproverEmployeeID,StepNo FROM dbo.TDSTPersonalApprovalStep WHERE CompanyID=@company AND MenuCode=@menu ORDER BY RequesterEmployeeID,StepNo;
""",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@menu",menuCode);
        try {
            await using var r=await q.ExecuteReaderAsync(ct);var employees=new List<object>();
            while(await r.ReadAsync(ct)) {
                var full=r.GetString(1).Trim();var nick=r.GetString(2).Trim();var mode=r.GetString(5);
                var name=mode=="NICK" && nick.Length>0?nick:mode=="BOTH" && full.Length>0 && nick.Length>0?$"{full} ({nick})":full.Length>0?full:nick.Length>0?nick:"-";
                employees.Add(new {id=r.GetInt64(0),name,department=r.GetString(3),active=r.GetBoolean(4)});
            }
            await r.NextResultAsync(ct);var steps=new List<object>();while(await r.ReadAsync(ct))steps.Add(new {requesterId=r.GetInt64(0),approverId=r.GetInt64(1),order=r.GetInt32(2)});
            return Ok(new {employees,steps});
        } catch(SqlException ex) when(ex.Number==54240) {return BadRequest(new {message="เมนูนี้ไม่รองรับการอนุมัติ กรุณาโหลดข้อมูลใหม่"});}
    }

    [HttpDelete("{menuCode}/personal/{requesterEmployeeId:long}")]
    public async Task<IActionResult> DeletePersonal(string menuCode,long requesterEmployeeId,CancellationToken ct)
    {
        if(requesterEmployeeId<=0)return BadRequest();
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await CanManagePersonal(db,menuCode,ct))return Forbid();
        await using var q=new SqlCommand("DELETE dbo.TDSTPersonalApprovalStep WHERE CompanyID=@company AND MenuCode=@menu AND RequesterEmployeeID=@requester",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@menu",menuCode);q.Parameters.AddWithValue("@requester",requesterEmployeeId);
        await q.ExecuteNonQueryAsync(ct);
        return Ok(new {deleted=true});
    }

    [HttpPut("{menuCode}/personal")]
    public async Task<IActionResult> SavePersonal(string menuCode,PersonalInput input,CancellationToken ct)
    {
        if(input is null || input.RequesterEmployeeId<=0 || input.ApproverEmployeeIds is null || input.ApproverEmployeeIds.Count==0 ||
           input.ApproverEmployeeIds.Any(x=>x<=0 || x==input.RequesterEmployeeId) || input.ApproverEmployeeIds.Distinct().Count()!=input.ApproverEmployeeIds.Count)
            return BadRequest(new {message="กรุณาเลือกผู้ทำรายการและผู้อนุมัติอย่างน้อยหนึ่งคน โดยไม่เลือกตนเองหรือชื่อซ้ำ"});
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await CanManagePersonal(db,menuCode,ct))return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using(var valid=new SqlCommand("IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WITH(HOLDLOCK) WHERE MenuCode=@menu AND IsActive=1 AND IsVisible=1 AND RequiresApproval=1) THROW 54240,N'Invalid approval menu.',1; SELECT COUNT(*) FROM dbo.TDADEmployee WITH(HOLDLOCK) WHERE CompanyID=@company AND EmployeeID=@employee AND IsActive=1",db,tx)) {
            valid.Parameters.AddWithValue("@menu",menuCode);valid.Parameters.AddWithValue("@company",CompanyId);var id=valid.Parameters.Add("@employee",SqlDbType.BigInt);
            foreach(var employee in input.ApproverEmployeeIds.Prepend(input.RequesterEmployeeId)) {id.Value=employee;try {if(Convert.ToInt32(await valid.ExecuteScalarAsync(ct))!=1)return BadRequest(new {message="ไม่พบพนักงานที่เปิดใช้งานในบริษัท กรุณาโหลดใหม่"});} catch(SqlException ex) when(ex.Number==54240) {return BadRequest(new {message="เมนูนี้ไม่รองรับการอนุมัติ"});}}
        }
        await using(var delete=new SqlCommand("DELETE dbo.TDSTPersonalApprovalStep WHERE CompanyID=@company AND MenuCode=@menu AND RequesterEmployeeID=@requester",db,tx)) {
            delete.Parameters.AddWithValue("@company",CompanyId);delete.Parameters.AddWithValue("@menu",menuCode);delete.Parameters.AddWithValue("@requester",input.RequesterEmployeeId);await delete.ExecuteNonQueryAsync(ct);
        }
        for(var i=0;i<input.ApproverEmployeeIds.Count;i++) {
            await using var insert=new SqlCommand("INSERT dbo.TDSTPersonalApprovalStep(CompanyID,MenuCode,RequesterEmployeeID,StepNo,ApproverEmployeeID,UpdateBy) VALUES(@company,@menu,@requester,@step,@approver,@user)",db,tx);
            insert.Parameters.AddWithValue("@company",CompanyId);insert.Parameters.AddWithValue("@menu",menuCode);insert.Parameters.AddWithValue("@requester",input.RequesterEmployeeId);insert.Parameters.AddWithValue("@step",i+1);insert.Parameters.AddWithValue("@approver",input.ApproverEmployeeIds[i]);insert.Parameters.AddWithValue("@user",UserId);await insert.ExecuteNonQueryAsync(ct);
        }
        await tx.CommitAsync(ct);return Ok(new {saved=true});
    }
}
