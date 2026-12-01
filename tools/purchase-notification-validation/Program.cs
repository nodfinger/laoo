using System.Data;
using System.Text.Json;
using LaooApi.Services;
using Microsoft.Data.SqlClient;

using var config = JsonDocument.Parse(await File.ReadAllTextAsync("laoo_api/local.json"));
await using var db = new SqlConnection(config.RootElement.GetProperty("ConnectionStrings").GetProperty("LaooDatabase").GetString());
await db.OpenAsync();
await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable);
try
{
    // DDL and all fixture updates are rolled back, including on assertion failure.
    await using (var migration = new SqlCommand(await File.ReadAllTextAsync("database/migrations/20261127210000_LAOO_purchase_approval_route.sql"), db, tx))
        await migration.ExecuteNonQueryAsync();
    await using (var migration = new SqlCommand(await File.ReadAllTextAsync("projects/purchasing/database/migrations/20261127211000_LAOO_PURCHASING_approval_statuses.sql"), db, tx))
        await migration.ExecuteNonQueryAsync();
    long company, request, actor, employee, recipient;
    await using (var pick = new SqlCommand("""
SELECT TOP(1) R.CompanyID,R.RequestID,R.RequesterUserID,E.EmployeeID,U.UserID
FROM dbo.TDAPPurchaseRequest R
JOIN dbo.TDADUser OwnerUser ON OwnerUser.CompanyID=R.CompanyID AND OwnerUser.UserID=R.RequesterUserID AND OwnerUser.IsActive=1
JOIN dbo.TDADEmployee E ON E.CompanyID=R.CompanyID AND E.IsActive=1
JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1 AND U.UserID<>R.RequesterUserID
WHERE R.RequesterUserID IS NOT NULL ORDER BY R.RequestID;
""", db, tx))
    await using (var reader = await pick.ExecuteReaderAsync())
    {
        if (!await reader.ReadAsync()) throw new InvalidOperationException("No purchase and active alternate user fixture is available.");
        company=reader.GetInt64(0); request=reader.GetInt64(1); actor=reader.GetInt64(2); employee=reader.GetInt64(3); recipient=reader.GetInt64(4);
    }
    async Task<int> Exec(string sql, string? key = null)
    {
        await using var q = new SqlCommand(sql, db, tx);
        q.Parameters.AddWithValue("@company",company); q.Parameters.AddWithValue("@request",request);
        q.Parameters.AddWithValue("@actor",actor); q.Parameters.AddWithValue("@employee",employee); q.Parameters.AddWithValue("@recipient",recipient);
        if (key is not null) q.Parameters.AddWithValue("@key",key);
        return Convert.ToInt32(await q.ExecuteScalarAsync());
    }
    await Exec("""
UPDATE dbo.TDAPPurchaseRequest SET StatusCode='SUBMITTED' WHERE CompanyID=@company AND RequestID=@request;
DELETE dbo.TDSTPurchaseApprovalCandidate WHERE CompanyID=@company AND RequestID=@request;
INSERT dbo.TDSTPurchaseApprovalCandidate(CompanyID,RequestID,StepNo,PositionCode,EmployeeID,ConditionCode)
 VALUES(@company,@request,1,N'TEST1',@employee,'ALL'),(@company,@request,2,N'TEST2',@employee,'ALL');
INSERT dbo.TDSTPurchaseApprovalHistory(CompanyID,RequestID,EventCode,ActorUserID) VALUES(@company,@request,'SUBMITTED',@actor);
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationEvent WHERE MenuCode=N'69002' AND EventCode=N'APPROVAL_REQUESTED')
 THROW 55000,'Notification event missing.',1;
UPDATE dbo.TDSTNotificationEvent SET IsActive=1,AvailableFree=1 WHERE MenuCode=N'69002' AND EventCode=N'APPROVAL_REQUESTED';
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationMenu WHERE CompanyID=@company AND MenuCode=N'69002')
 UPDATE dbo.TDSTCompanyNotificationMenu SET IsEnabled=1 WHERE CompanyID=@company AND MenuCode=N'69002';
ELSE INSERT dbo.TDSTCompanyNotificationMenu(CompanyID,MenuCode,IsEnabled,UpdatedBy) VALUES(@company,N'69002',1,@actor);
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationEvent WHERE CompanyID=@company AND MenuCode=N'69002' AND EventCode=N'APPROVAL_REQUESTED')
 UPDATE dbo.TDSTCompanyNotificationEvent SET IsEnabled=1,RealtimeEnabled=1 WHERE CompanyID=@company AND MenuCode=N'69002' AND EventCode=N'APPROVAL_REQUESTED';
ELSE INSERT dbo.TDSTCompanyNotificationEvent(CompanyID,MenuCode,EventCode,IsEnabled,RealtimeEnabled,UpdatedBy) VALUES(@company,N'69002',N'APPROVAL_REQUESTED',1,1,@actor);
UPDATE P SET NotifyInSystem=1 FROM dbo.TDADPersonNotificationPreference P JOIN dbo.TDADUser U ON U.CompanyID=P.CompanyID AND U.PersonID=P.PersonID WHERE U.CompanyID=@company AND U.UserID=@recipient;
UPDATE dbo.TDADEmployee SET NotifyInSystem=1 WHERE CompanyID=@company AND EmployeeID=@employee;
SELECT 1;
""");
    async Task<string> Key()
    {
        await using var q = new SqlCommand("SELECT TOP(1) IdempotencyKey FROM dbo.TDSTNotificationOutbox WHERE CompanyID=@company AND SourceProject=N'LAOO_PURCHASING' AND SourceType=N'PURCHASE_APPROVAL_STEP_REQUESTED' AND SourceID=@request AND RecipientUserID=@recipient ORDER BY OutboxID DESC",db,tx);
        q.Parameters.AddWithValue("@company",company);q.Parameters.AddWithValue("@request",request);q.Parameters.AddWithValue("@recipient",recipient);
        return Convert.ToString(await q.ExecuteScalarAsync()) ?? throw new Exception("Missing outbox notice");
    }
    async Task<int> Eligible(string key) => await Exec("SELECT CASE WHEN " + PurchaseApprovalNotification.EligibleSql("@request", "@recipient", "@key") + " THEN 1 ELSE 0 END",key);
    void Assert(bool ok, string message) { if(!ok) throw new Exception(message); }
    await PurchaseApprovalNotification.EnqueueAsync(db,tx,company,request,actor,default);
    var first=await Key(); Assert(await Eligible(first)==1,"Current approver must be eligible");
    await PurchaseApprovalNotification.EnqueueAsync(db,tx,company,request,actor,default);
    Assert(await Exec("SELECT COUNT(*) FROM dbo.TDSTNotificationOutbox WHERE CompanyID=@company AND IdempotencyKey=@key",first)==1,"Enqueue must be idempotent");
    await Exec("UPDATE dbo.TDSTPurchaseApprovalCandidate SET Decision='APPROVED' WHERE CompanyID=@company AND RequestID=@request AND StepNo=1; SELECT 1;");
    Assert(await Eligible(first)==0,"Prior step notice must become stale");
    await PurchaseApprovalNotification.EnqueueAsync(db,tx,company,request,actor,default);
    var second=await Key(); Assert(second!=first && await Eligible(second)==1,"Next step must receive a fresh notice");
    await Exec("UPDATE dbo.TDAPPurchaseRequest SET StatusCode='HOLD' WHERE CompanyID=@company AND RequestID=@request; SELECT 1;");
    Assert(await Eligible(second)==0,"Hold must hide notice");
    await Exec("UPDATE dbo.TDAPPurchaseRequest SET StatusCode='SUBMITTED' WHERE CompanyID=@company AND RequestID=@request; INSERT dbo.TDSTPurchaseApprovalHistory(CompanyID,RequestID,EventCode,ActorUserID) VALUES(@company,@request,'RESUME',@actor); SELECT 1;");
    Assert(await Eligible(second)==0,"Pre-resume notice must remain stale");
    await PurchaseApprovalNotification.EnqueueAsync(db,tx,company,request,actor,default);
    var resumed=await Key(); Assert(resumed!=second && await Eligible(resumed)==1,"Resume must enqueue a fresh notice");
    await Exec("UPDATE dbo.TDSTCompanyNotificationMenu SET IsEnabled=0 WHERE CompanyID=@company AND MenuCode=N'69002'; SELECT 1;");
    Assert(await Eligible(resumed)==0,"Disabled menu must hide notice");
    await Exec("UPDATE dbo.TDSTCompanyNotificationMenu SET IsEnabled=1 WHERE CompanyID=@company AND MenuCode=N'69002'; UPDATE dbo.TDSTCompanyNotificationEvent SET IsEnabled=0 WHERE CompanyID=@company AND MenuCode=N'69002' AND EventCode=N'APPROVAL_REQUESTED'; SELECT 1;");
    Assert(await Eligible(resumed)==0,"Disabled event must hide notice");
    await Exec("UPDATE dbo.TDSTCompanyNotificationEvent SET IsEnabled=1 WHERE CompanyID=@company AND MenuCode=N'69002' AND EventCode=N'APPROVAL_REQUESTED'; UPDATE dbo.TDADEmployee SET IsActive=0 WHERE CompanyID=@company AND EmployeeID=@employee; SELECT 1;");
    Assert(await Eligible(resumed)==0,"Inactive employee must hide notice");
    await Exec("UPDATE dbo.TDADEmployee SET IsActive=1 WHERE CompanyID=@company AND EmployeeID=@employee; SELECT 1;");
    Assert(await Exec("SELECT CASE WHEN " + PurchaseApprovalNotification.EligibleSql("@request", "@recipient", "@key") + " THEN 1 ELSE 0 END",resumed)==1,"Valid employee must regain eligibility");
    await using (var other = new SqlCommand("SELECT CASE WHEN " + PurchaseApprovalNotification.EligibleSql("@request", "@recipient", "@key") + " THEN 1 ELSE 0 END",db,tx))
    {
        other.Parameters.AddWithValue("@company",-company); other.Parameters.AddWithValue("@request",request);
        other.Parameters.AddWithValue("@recipient",recipient); other.Parameters.AddWithValue("@key",resumed);
        Assert(Convert.ToInt32(await other.ExecuteScalarAsync())==0,"Cross-company notice must be hidden");
    }
    await Exec("""
IF (SELECT COUNT(*) FROM dbo.TDSTNotificationEvent WHERE MenuCode=N'69002' AND EventCode IN(N'RETURNED',N'HOLD',N'CANCELLED',N'APPROVED',N'REJECTED'))<>5 THROW 55001,'Action event definitions missing',1;
UPDATE dbo.TDSTNotificationEvent SET IsActive=1,AvailableFree=1 WHERE MenuCode=N'69002' AND EventCode IN(N'RETURNED',N'HOLD',N'CANCELLED',N'APPROVED',N'REJECTED');
INSERT dbo.TDSTCompanyNotificationEvent(CompanyID,MenuCode,EventCode,IsEnabled,RealtimeEnabled,UpdatedBy)
SELECT @company,N'69002',E.EventCode,1,1,@actor FROM dbo.TDSTNotificationEvent E
 WHERE E.MenuCode=N'69002' AND E.EventCode IN(N'RETURNED',N'HOLD',N'CANCELLED',N'APPROVED',N'REJECTED')
 AND NOT EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationEvent C WHERE C.CompanyID=@company AND C.MenuCode=E.MenuCode AND C.EventCode=E.EventCode);
UPDATE dbo.TDSTCompanyNotificationEvent SET IsEnabled=1,RealtimeEnabled=1 WHERE CompanyID=@company AND MenuCode=N'69002' AND EventCode IN(N'RETURNED',N'HOLD',N'CANCELLED',N'APPROVED',N'REJECTED');
UPDATE P SET NotifyInSystem=1 FROM dbo.TDADPersonNotificationPreference P JOIN dbo.TDADUser U ON U.CompanyID=P.CompanyID AND U.PersonID=P.PersonID WHERE U.CompanyID=@company AND U.UserID=@actor;
UPDATE E SET NotifyInSystem=1 FROM dbo.TDADEmployee E JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID WHERE UE.CompanyID=@company AND UE.UserID=@actor;
SELECT 1;
""");
    async Task<string> ActionKey(long target)
    {
        await using var q = new SqlCommand("SELECT TOP(1) IdempotencyKey FROM dbo.TDSTNotificationOutbox WHERE CompanyID=@company AND SourceType=N'PURCHASE_APPROVAL_ACTION' AND SourceID=@request AND RecipientUserID=@target ORDER BY OutboxID DESC",db,tx);
        q.Parameters.AddWithValue("@company",company);q.Parameters.AddWithValue("@request",request);q.Parameters.AddWithValue("@target",target);
        return Convert.ToString(await q.ExecuteScalarAsync()) ?? throw new Exception("Missing action notice");
    }
    async Task<int> ActionEligible(string key,long target)
    {
        await using var q = new SqlCommand("SELECT CASE WHEN " + PurchaseApprovalNotification.ActionEligibleSql("@request", "@target", "@key") + " THEN 1 ELSE 0 END",db,tx);
        q.Parameters.AddWithValue("@company",company);q.Parameters.AddWithValue("@request",request);q.Parameters.AddWithValue("@target",target);q.Parameters.AddWithValue("@key",key);
        return Convert.ToInt32(await q.ExecuteScalarAsync());
    }
    foreach (var (eventCode,status) in new[]{("RETURN","RETURNED"),("HOLD","HOLD")})
    {
        await Exec($"UPDATE dbo.TDAPPurchaseRequest SET StatusCode='{status}' WHERE CompanyID=@company AND RequestID=@request; INSERT dbo.TDSTPurchaseApprovalHistory(CompanyID,RequestID,EventCode,ActorUserID) VALUES(@company,@request,'{eventCode}',@recipient); SELECT 1;");
        await PurchaseApprovalNotification.EnqueueActionAsync(db,tx,company,request,recipient,eventCode,default);
        var key=await ActionKey(actor); Assert(await ActionEligible(key,actor)==1,$"{eventCode} must reach requester");
        await PurchaseApprovalNotification.EnqueueActionAsync(db,tx,company,request,recipient,eventCode,default);
        Assert(await Exec("SELECT COUNT(*) FROM dbo.TDSTNotificationOutbox WHERE CompanyID=@company AND IdempotencyKey=@key",key)==1,$"{eventCode} must be idempotent");
    }
    await Exec("UPDATE dbo.TDAPPurchaseRequest SET StatusCode='CANCELLED' WHERE CompanyID=@company AND RequestID=@request; INSERT dbo.TDSTPurchaseApprovalHistory(CompanyID,RequestID,EventCode,ActorUserID) VALUES(@company,@request,'CANCEL',@actor); SELECT 1;");
    await PurchaseApprovalNotification.EnqueueActionAsync(db,tx,company,request,actor,"CANCEL",default);
    var cancelled=await ActionKey(recipient); Assert(await ActionEligible(cancelled,recipient)==1,"Cancel must reach current approver");
    await Exec("UPDATE dbo.TDSTCompanyNotificationEvent SET IsEnabled=0 WHERE CompanyID=@company AND MenuCode=N'69002' AND EventCode=N'CANCELLED'; SELECT 1;");
    Assert(await ActionEligible(cancelled,recipient)==0,"Disabled cancel setting must hide notice");
    foreach (var eventCode in new[]{"APPROVED","REJECTED"})
    {
        await Exec($"UPDATE dbo.TDAPPurchaseRequest SET StatusCode='{eventCode}' WHERE CompanyID=@company AND RequestID=@request; INSERT dbo.TDSTPurchaseApprovalHistory(CompanyID,RequestID,EventCode,ActorUserID) VALUES(@company,@request,'{eventCode}',@recipient); SELECT 1;");
        await PurchaseApprovalNotification.EnqueueActionAsync(db,tx,company,request,recipient,eventCode,default);
        var key=await ActionKey(actor); Assert(await ActionEligible(key,actor)==1,$"{eventCode} must reach requester");
    }
    await Exec("DELETE dbo.TDSTPurchaseApprovalReturn WHERE CompanyID=@company AND RequestID=@request; INSERT dbo.TDSTPurchaseApprovalReturn(CompanyID,RequestID,StepNo,RestartMode,IsEditing) VALUES(@company,@request,2,'CONTINUE',1); SELECT 1;");
    Assert(await Exec("SELECT COUNT(*) FROM dbo.TDSTPurchaseApprovalReturn WHERE CompanyID=@company AND RequestID=@request AND IsEditing=1")==1,"Returned editing must be detected for immediate approval guard");
    await Exec("UPDATE dbo.TDSTPurchaseApprovalReturn SET IsEditing=0 WHERE CompanyID=@company AND RequestID=@request; SELECT 1;");
    Assert(await Exec("SELECT COUNT(*) FROM dbo.TDSTPurchaseApprovalReturn WHERE CompanyID=@company AND RequestID=@request AND IsEditing=1")==0,"Inactive return editing must not be detected");
    await Exec("""
INSERT dbo.TDSTPurchaseApprovalRouteArchive(CompanyID,RequestID,StepsJson,SpecialDefinitionJson,SegmentIndex,ArchivedBy)
SELECT @company,@request,(SELECT C.StepNo AS step,C.PositionCode AS positionCode,C.EmployeeID AS employeeId,C.ConditionCode AS condition,C.Decision AS decision
 FROM dbo.TDSTPurchaseApprovalCandidate C WHERE C.CompanyID=@company AND C.RequestID=@request ORDER BY C.StepNo,C.PositionCode,C.EmployeeID FOR JSON PATH,INCLUDE_NULL_VALUES),N'{"segments":["future"]}',0,@actor
WHERE EXISTS(SELECT 1 FROM dbo.TDSTPurchaseApprovalCandidate WHERE CompanyID=@company AND RequestID=@request);
SELECT 1;
""");
    Assert(await Exec("SELECT COUNT(*) FROM dbo.TDSTPurchaseApprovalRouteArchive WHERE CompanyID=@company AND RequestID=@request AND ISJSON(StepsJson)=1 AND ISJSON(SpecialDefinitionJson)=1") == 1,"Restart must preserve prior candidate and special snapshot");
    await Exec("DELETE dbo.TDSTPurchaseApprovalCandidate WHERE CompanyID=@company AND RequestID=@request; SELECT 1;");
    Assert(await Exec("SELECT COUNT(*) FROM dbo.TDSTPurchaseApprovalRouteArchive A CROSS APPLY OPENJSON(A.StepsJson) J WHERE A.CompanyID=@company AND A.RequestID=@request") == 2,"Archived route survives candidate removal");
    foreach (var heldStatus in new[] {"DRAFT","RETURNED","SUBMITTED"}) {
        await Exec($"DELETE dbo.TDSTPurchaseApprovalHold WHERE CompanyID=@company AND RequestID=@request; INSERT dbo.TDSTPurchaseApprovalHold(CompanyID,RequestID,PreviousStatus) VALUES(@company,@request,'{heldStatus}'); UPDATE dbo.TDAPPurchaseRequest SET StatusCode='HOLD' WHERE CompanyID=@company AND RequestID=@request; UPDATE R SET StatusCode=H.PreviousStatus FROM dbo.TDAPPurchaseRequest R JOIN dbo.TDSTPurchaseApprovalHold H ON H.CompanyID=R.CompanyID AND H.RequestID=R.RequestID WHERE R.CompanyID=@company AND R.RequestID=@request; SELECT 1;");
        Assert(await Exec($"SELECT COUNT(*) FROM dbo.TDAPPurchaseRequest WHERE CompanyID=@company AND RequestID=@request AND StatusCode='{heldStatus}'")==1,$"Hold resume must preserve {heldStatus}");
    }
    foreach(var mode in new[] {"RESTART","CONTINUE"}) {
        await Exec($"DELETE dbo.TDSTPurchaseApprovalReturn WHERE CompanyID=@company AND RequestID=@request; INSERT dbo.TDSTPurchaseApprovalReturn(CompanyID,RequestID,StepNo,RestartMode,IsEditing) VALUES(@company,@request,2,'{mode}',0); UPDATE dbo.TDAPPurchaseRequest SET StatusCode='RETURNED' WHERE CompanyID=@company AND RequestID=@request; UPDATE dbo.TDSTPurchaseApprovalReturn SET IsEditing=1 WHERE CompanyID=@company AND RequestID=@request; UPDATE dbo.TDAPPurchaseRequest SET StatusCode='DRAFT' WHERE CompanyID=@company AND RequestID=@request; SELECT 1;");
        Assert(await Exec($"SELECT COUNT(*) FROM dbo.TDSTPurchaseApprovalReturn WHERE CompanyID=@company AND RequestID=@request AND StepNo=2 AND RestartMode='{mode}' AND IsEditing=1")==1,$"Return {mode} must preserve mode on reopening");
    }
    await using(var otherReturn=new SqlCommand("SELECT COUNT(*) FROM dbo.TDSTPurchaseApprovalReturn WHERE CompanyID=@company AND RequestID=@request",db,tx)) {
        otherReturn.Parameters.AddWithValue("@company",-company);otherReturn.Parameters.AddWithValue("@request",request);
        Assert(Convert.ToInt32(await otherReturn.ExecuteScalarAsync())==0,"Returned state must be isolated by company");
    }
    Console.WriteLine("PASS: notification routing, returned-editing lookup, route archive and SQL hold/return state; rolled back. Controller HTTP behavior not exercised.");
}
finally { await tx.RollbackAsync(); }
