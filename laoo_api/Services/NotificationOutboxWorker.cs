using System.Data;
using Microsoft.Data.SqlClient;

namespace LaooApi.Services;

internal sealed class NotificationOutboxWorker(IConfiguration configuration, ILogger<NotificationOutboxWorker> logger, NotificationSignal signal) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        var nextTaskScan = DateTime.MinValue;
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                if (DateTime.UtcNow >= nextTaskScan)
                {
                    nextTaskScan = DateTime.UtcNow.AddMinutes(1);
                    try { await EnqueueDueTasks(stoppingToken); }
                    catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { throw; }
                    catch (Exception ex) { logger.LogError(ex, "Personal task reminder scan failed"); }
                }
                var delivered = await DeliverOne(stoppingToken);
                if (!delivered) await Task.Delay(TimeSpan.FromSeconds(5), stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { break; }
            catch (Exception ex)
            {
                logger.LogError(ex, "Notification outbox delivery failed");
                await Task.Delay(TimeSpan.FromSeconds(10), stoppingToken);
            }
        }
    }

    private async Task EnqueueDueTasks(CancellationToken token)
    {
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var cmd = new SqlCommand("""
INSERT dbo.TDSTNotificationOutbox(CompanyID,RecipientUserID,SourceProject,SourceType,SourceID,Title,Message,IdempotencyKey,CreatedBy)
SELECT DISTINCT H.CompanyID,H.UserID,N'LAOO',N'PERSONAL_TASK_DUE',NULL,N'งานส่วนตัวใกล้ครบกำหนด',
 LEFT(CONCAT(N'งาน ',T.taskName,N' ครบกำหนด ',CONVERT(nvarchar(10),T.dueDate,103)),2000),
 CONCAT(N'task:',T.taskId,N':',CONVERT(char(10),T.dueDate,23),N':',CONVERT(char(10),Z.today,23),N':',H.UserID),H.UserID
FROM dbo.TDSTUserWorkspaceHome H
JOIN dbo.TDADUser U ON U.CompanyID=H.CompanyID AND U.UserID=H.UserID AND U.IsActive=1
JOIN dbo.TDSTCompanyNotificationMenu M ON M.CompanyID=H.CompanyID AND M.MenuCode=N'HOME_TASKS' AND M.IsEnabled=1
JOIN dbo.TDSTCompanyNotificationEvent C ON C.CompanyID=H.CompanyID AND C.MenuCode=M.MenuCode
 AND C.EventCode=N'TASK_DUE' AND C.IsEnabled=1 AND C.ScheduledEnabled=1
JOIN dbo.TDSTNotificationEvent V ON V.MenuCode=C.MenuCode AND V.EventCode=C.EventCode AND V.IsActive=1 AND V.AvailableFree=1
LEFT JOIN dbo.TDSTCompanyNotificationSettings NS ON NS.CompanyID=H.CompanyID
CROSS APPLY(SELECT CONVERT(datetime2,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE COALESCE(NS.TimeZoneId,N'SE Asia Standard Time')) localNow) L
CROSS APPLY(SELECT CONVERT(date,L.localNow) today) Z
LEFT JOIN dbo.TDADPersonNotificationPreference NP ON NP.CompanyID=U.CompanyID AND NP.PersonID=U.PersonID
OUTER APPLY (SELECT TOP(1) E.NotifyInSystem FROM dbo.TDADEmployee E WHERE E.CompanyID=U.CompanyID AND E.PersonID=U.PersonID AND E.IsActive=1 ORDER BY E.EmployeeID) E
CROSS APPLY OPENJSON(H.Settings,N'$.personal') WITH(taskId nvarchar(32) '$.id',taskName nvarchar(1000) '$.name',done bit '$.done',dueText nvarchar(40) '$.dueDate') J
CROSS APPLY(SELECT J.taskId,J.taskName,TRY_CONVERT(date,J.dueText,23) dueDate) T
WHERE LEN(T.taskId)=32 AND T.taskId NOT LIKE N'%[^0-9a-f]%' AND NULLIF(LTRIM(RTRIM(T.taskName)),N'') IS NOT NULL
 AND COALESCE(J.done,0)=0 AND T.dueDate IS NOT NULL AND COALESCE(NP.NotifyInSystem,E.NotifyInSystem,CONVERT(bit,1))=1
 AND CONVERT(time,L.localNow)>=C.ReminderTime
 AND (T.dueDate=Z.today OR (C.ReminderDays>0 AND T.dueDate=DATEADD(day,C.ReminderDays,Z.today)))
 AND NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox O WITH(UPDLOCK,HOLDLOCK)
  WHERE O.CompanyID=H.CompanyID AND O.SourceProject=N'LAOO' AND O.IdempotencyKey=CONCAT(N'task:',T.taskId,N':',CONVERT(char(10),T.dueDate,23),N':',CONVERT(char(10),Z.today,23),N':',H.UserID));
""", db, tx);
        await cmd.ExecuteNonQueryAsync(token);
        await tx.CommitAsync(token);
    }

    private async Task<bool> DeliverOne(CancellationToken token)
    {
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.ReadCommitted, token);
        await using var pick = new SqlCommand("""
SELECT TOP(1) OutboxID FROM dbo.TDSTNotificationOutbox WITH(UPDLOCK,READPAST,ROWLOCK)
WHERE StatusCode='PENDING' AND (NextAttemptAt IS NULL OR NextAttemptAt<=SYSUTCDATETIME())
ORDER BY OutboxID;
""",db,tx);
        var selected = await pick.ExecuteScalarAsync(token);
        if (selected is null) { await tx.CommitAsync(token); return false; }
        var outboxId = Convert.ToInt64(selected);
        await using var cmd = new SqlCommand("""
DECLARE @company bigint,@recipient bigint,@project nvarchar(50),@type nvarchar(80),
 @source bigint,@title nvarchar(200),@message nvarchar(2000),@key nvarchar(200),@actor bigint,@notification bigint;
SELECT @company=CompanyID,@recipient=RecipientUserID,@project=SourceProject,
 @type=SourceType,@source=SourceID,@title=Title,@message=Message,@key=IdempotencyKey,@actor=CreatedBy
FROM dbo.TDSTNotificationOutbox WHERE OutboxID=@id AND StatusCode='PENDING';
IF @type=N'PERSONAL_TASK_DUE' AND NOT EXISTS(
 SELECT 1 FROM dbo.TDSTUserWorkspaceHome H
 JOIN dbo.TDADUser U ON U.CompanyID=H.CompanyID AND U.UserID=H.UserID AND U.IsActive=1
 JOIN dbo.TDSTCompanyNotificationMenu M ON M.CompanyID=H.CompanyID AND M.MenuCode=N'HOME_TASKS' AND M.IsEnabled=1
 JOIN dbo.TDSTCompanyNotificationEvent C ON C.CompanyID=H.CompanyID AND C.MenuCode=M.MenuCode AND C.EventCode=N'TASK_DUE' AND C.IsEnabled=1 AND C.ScheduledEnabled=1
 JOIN dbo.TDSTNotificationEvent V ON V.MenuCode=C.MenuCode AND V.EventCode=C.EventCode AND V.IsActive=1 AND V.AvailableFree=1
 LEFT JOIN dbo.TDSTCompanyNotificationSettings NS ON NS.CompanyID=H.CompanyID
 LEFT JOIN dbo.TDADPersonNotificationPreference NP ON NP.CompanyID=U.CompanyID AND NP.PersonID=U.PersonID
 OUTER APPLY (SELECT TOP(1) E.NotifyInSystem FROM dbo.TDADEmployee E WHERE E.CompanyID=U.CompanyID AND E.PersonID=U.PersonID AND E.IsActive=1 ORDER BY E.EmployeeID) E
 CROSS APPLY OPENJSON(H.Settings,N'$.personal') WITH(taskId nvarchar(32) '$.id',done bit '$.done',dueText nvarchar(40) '$.dueDate') J
 CROSS APPLY (SELECT TRY_CONVERT(date,J.dueText,23) dueDate,CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE COALESCE(NS.TimeZoneId,N'SE Asia Standard Time')) today) D
 WHERE H.CompanyID=@company AND H.UserID=@recipient AND COALESCE(J.done,0)=0 AND D.dueDate IS NOT NULL
 AND COALESCE(NP.NotifyInSystem,E.NotifyInSystem,CONVERT(bit,1))=1
 AND @key=CONCAT(N'task:',J.taskId,N':',CONVERT(char(10),D.dueDate,23),N':',CONVERT(char(10),D.today,23),N':',H.UserID)
 AND (D.dueDate=D.today OR (C.ReminderDays>0 AND D.dueDate=DATEADD(day,C.ReminderDays,D.today))))
BEGIN
 UPDATE dbo.TDSTNotificationOutbox SET StatusCode='CANCELLED' WHERE OutboxID=@id;
 SELECT CAST(1 AS bit); RETURN;
END;
IF @type=N'PURCHASE_APPROVAL_ACTION' AND NOT (
""" + PurchaseApprovalNotification.ActionEligibleSql("@source", "@recipient", "@key") + """
)
BEGIN
 UPDATE dbo.TDSTNotificationOutbox SET StatusCode='CANCELLED' WHERE OutboxID=@id;
 SELECT CAST(1 AS bit); RETURN;
END;
IF @type=N'PURCHASE_APPROVAL_STEP_REQUESTED' AND NOT (
""" + PurchaseApprovalNotification.EligibleSql("@source", "@recipient", "@key") + """
)
BEGIN
 UPDATE dbo.TDSTNotificationOutbox SET StatusCode='CANCELLED' WHERE OutboxID=@id;
 SELECT CAST(1 AS bit); RETURN;
END;
IF @type=N'TRAVEL_APPROVAL_REQUESTED' AND NOT EXISTS(
 SELECT 1 FROM dbo.TDSTTravelClaim C
 JOIN dbo.TDSTCompanyNotificationMenu MC ON MC.CompanyID=C.CompanyID AND MC.MenuCode=N'66001' AND MC.IsEnabled=1
 JOIN dbo.TDSTCompanyNotificationEvent CFG ON CFG.CompanyID=C.CompanyID AND CFG.MenuCode=MC.MenuCode
  AND CFG.EventCode=N'APPROVAL_REQUESTED' AND CFG.IsEnabled=1 AND CFG.RealtimeEnabled=1
 JOIN dbo.TDSTNotificationEvent EV ON EV.MenuCode=CFG.MenuCode AND EV.EventCode=CFG.EventCode AND EV.IsActive=1
 JOIN dbo.VTravelCurrentApprover NextStep ON NextStep.CompanyID=C.CompanyID AND NextStep.ClaimID=C.Id
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=C.CompanyID AND UE.EmployeeID=NextStep.ApproverEmployeeID AND UE.IsActive=1
 JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
 JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1
 LEFT JOIN dbo.TDADPersonNotificationPreference NP ON NP.CompanyID=U.CompanyID AND NP.PersonID=U.PersonID
 WHERE C.CompanyID=@company AND C.Id=@source AND C.ApprovalStatus='PENDING' AND U.UserID=@recipient
  AND (SELECT CreatedAt FROM dbo.TDSTNotificationOutbox WHERE OutboxID=@id) >= COALESCE((SELECT MAX(H.EventAt) FROM dbo.TDSTTravelApprovalHistory H WHERE H.CompanyID=C.CompanyID AND H.ClaimID=C.Id AND H.EventCode IN(N'SUBMITTED',N'RESUME')),CONVERT(datetime2,'1900-01-01'))
  AND COALESCE(NP.NotifyInSystem,E.NotifyInSystem,CONVERT(bit,1))=1
  AND (EV.AvailableFree=1 OR EXISTS(
   SELECT 1 FROM dbo.TDSTCompanySetUp CS JOIN dbo.TDADProject P ON P.ProjectCode=N'LAOO_NOTIFICATION' AND P.IsActive=1
   JOIN dbo.TDADCompanyProject CP ON CP.CompanyID=CS.CompanyID AND CP.PartnerID=CS.PartnerID AND CP.ProjectID=P.ProjectID AND CP.IsEnabled=1
    AND (CP.StartDate IS NULL OR CP.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CP.ExpireDate IS NULL OR CP.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
   JOIN dbo.TDADCompanyProjectSubscription SUB ON SUB.CompanyID=CS.CompanyID AND SUB.PartnerID=CS.PartnerID AND SUB.ProjectID=P.ProjectID AND SUB.IsCurrent=1
    AND SUB.StatusCode IN (N'ACTIVE',N'TRIAL') AND SUB.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (SUB.ExpireDate IS NULL OR SUB.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
   JOIN dbo.TDADProjectPackage PK ON PK.PackageID=SUB.PackageID AND PK.ProjectID=P.ProjectID AND PK.IsActive=1
   JOIN dbo.TDADProjectPackageFeature PF ON PF.PackageID=PK.PackageID AND PF.FeatureCode=N'NOTIFICATION_SYSTEM' AND PF.IsEnabled=1
   JOIN dbo.TDADCompanyFeature CF ON CF.CompanyID=CS.CompanyID AND CF.PartnerID=CS.PartnerID AND CF.ProjectID=P.ProjectID AND CF.FeatureCode=PF.FeatureCode AND CF.IsEnabled=1
    AND (CF.StartDate IS NULL OR CF.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CF.ExpireDate IS NULL OR CF.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
   JOIN dbo.TDADFeature F ON F.FeatureCode=CF.FeatureCode AND F.IsActive=1 WHERE CS.CompanyID=C.CompanyID AND CS.IsActive=1)))
BEGIN
 UPDATE dbo.TDSTNotificationOutbox SET StatusCode='CANCELLED' WHERE OutboxID=@id;
 SELECT CAST(1 AS bit); RETURN;
END;
IF @type=N'TRAVEL_APPROVAL_RETURNED' AND NOT EXISTS(
 SELECT 1 FROM dbo.TDSTTravelClaim C
 JOIN dbo.TDSTCompanyNotificationMenu MC ON MC.CompanyID=C.CompanyID AND MC.MenuCode=N'66001' AND MC.IsEnabled=1
 JOIN dbo.TDSTCompanyNotificationEvent CFG ON CFG.CompanyID=C.CompanyID AND CFG.MenuCode=MC.MenuCode
  AND CFG.EventCode=N'APPROVAL_REQUESTED' AND CFG.IsEnabled=1 AND CFG.RealtimeEnabled=1
 JOIN dbo.TDSTNotificationEvent EV ON EV.MenuCode=CFG.MenuCode AND EV.EventCode=CFG.EventCode AND EV.IsActive=1
 JOIN dbo.TDADUser U ON U.CompanyID=C.CompanyID AND U.UserID=C.UserID AND U.IsActive=1
 OUTER APPLY (SELECT TOP(1) E.NotifyInSystem FROM dbo.TDADEmployee E WHERE E.CompanyID=U.CompanyID AND E.PersonID=U.PersonID AND E.IsActive=1 ORDER BY E.EmployeeID) E
 LEFT JOIN dbo.TDADPersonNotificationPreference NP ON NP.CompanyID=U.CompanyID AND NP.PersonID=U.PersonID
 WHERE C.CompanyID=@company AND C.Id=@source AND C.ApprovalStatus='RETURNED' AND U.UserID=@recipient
  AND (SELECT CreatedAt FROM dbo.TDSTNotificationOutbox WHERE OutboxID=@id) >= COALESCE((SELECT MAX(H.EventAt) FROM dbo.TDSTTravelApprovalHistory H WHERE H.CompanyID=C.CompanyID AND H.ClaimID=C.Id AND H.EventCode=N'RETURN'),CONVERT(datetime2,'1900-01-01'))
  AND COALESCE(NP.NotifyInSystem,E.NotifyInSystem,CONVERT(bit,1))=1
  AND (EV.AvailableFree=1 OR EXISTS(
   SELECT 1 FROM dbo.TDSTCompanySetUp CS JOIN dbo.TDADProject P ON P.ProjectCode=N'LAOO_NOTIFICATION' AND P.IsActive=1
   JOIN dbo.TDADCompanyProject CP ON CP.CompanyID=CS.CompanyID AND CP.PartnerID=CS.PartnerID AND CP.ProjectID=P.ProjectID AND CP.IsEnabled=1
    AND (CP.StartDate IS NULL OR CP.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CP.ExpireDate IS NULL OR CP.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
   JOIN dbo.TDADCompanyProjectSubscription SUB ON SUB.CompanyID=CS.CompanyID AND SUB.PartnerID=CS.PartnerID AND SUB.ProjectID=P.ProjectID AND SUB.IsCurrent=1
    AND SUB.StatusCode IN (N'ACTIVE',N'TRIAL') AND SUB.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (SUB.ExpireDate IS NULL OR SUB.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
   JOIN dbo.TDADProjectPackage PK ON PK.PackageID=SUB.PackageID AND PK.ProjectID=P.ProjectID AND PK.IsActive=1
   JOIN dbo.TDADProjectPackageFeature PF ON PF.PackageID=PK.PackageID AND PF.FeatureCode=N'NOTIFICATION_SYSTEM' AND PF.IsEnabled=1
   JOIN dbo.TDADCompanyFeature CF ON CF.CompanyID=CS.CompanyID AND CF.PartnerID=CS.PartnerID AND CF.ProjectID=P.ProjectID AND CF.FeatureCode=PF.FeatureCode AND CF.IsEnabled=1
    AND (CF.StartDate IS NULL OR CF.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CF.ExpireDate IS NULL OR CF.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
   JOIN dbo.TDADFeature F ON F.FeatureCode=CF.FeatureCode AND F.IsActive=1 WHERE CS.CompanyID=C.CompanyID AND CS.IsActive=1)))
BEGIN
 UPDATE dbo.TDSTNotificationOutbox SET StatusCode='CANCELLED' WHERE OutboxID=@id;
 SELECT CAST(1 AS bit); RETURN;
END;
SELECT @notification=NotificationID FROM dbo.TDADNotification WITH(UPDLOCK,HOLDLOCK)
 WHERE CompanyID=@company AND SourceProject=@project AND IdempotencyKey=@key;
IF @notification IS NULL
BEGIN
 INSERT dbo.TDADNotification(CompanyID,RecipientUserID,RecipientPersonID,SourceProject,SourceType,SourceID,
  Title,Message,PayloadJson,IdempotencyKey,StatusCode,SentDate,CreateBy)
 SELECT @company,U.UserID,U.PersonID,@project,@type,@source,@title,@message,NULL,@key,N'SENT',SYSUTCDATETIME(),@actor
 FROM dbo.TDADUser U WHERE U.CompanyID=@company AND U.UserID=@recipient AND U.IsActive=1;
 IF @@ROWCOUNT=0 BEGIN
  UPDATE dbo.TDSTNotificationOutbox SET StatusCode='CANCELLED' WHERE OutboxID=@id;
  SELECT CAST(1 AS bit); RETURN;
 END;
 SET @notification=SCOPE_IDENTITY();
END;
UPDATE dbo.TDSTNotificationOutbox SET StatusCode='DELIVERED',NotificationID=@notification WHERE OutboxID=@id;
SELECT CAST(1 AS bit);
""",db,tx);
        cmd.Parameters.Add("@id", SqlDbType.BigInt).Value=outboxId;
        try
        {
            var result = Convert.ToBoolean(await cmd.ExecuteScalarAsync(token));
            long? company=null, recipient=null;
            await using (var delivered = new SqlCommand("SELECT CompanyID,RecipientUserID FROM dbo.TDSTNotificationOutbox WHERE OutboxID=@id AND StatusCode='DELIVERED' AND NotificationID IS NOT NULL",db,tx))
            {
                delivered.Parameters.Add("@id",SqlDbType.BigInt).Value=outboxId;
                await using var reader=await delivered.ExecuteReaderAsync(token);
                if(await reader.ReadAsync(token)) { company=reader.GetInt64(0); recipient=reader.GetInt64(1); }
            }
            await tx.CommitAsync(token);
            if(company.HasValue && recipient.HasValue) signal.Publish(company.Value,recipient.Value);
            return result;
        }
        catch (SqlException ex)
        {
            await tx.RollbackAsync(token);
            logger.LogError(ex, "Notification outbox item {OutboxID} failed", outboxId);
            await using var retry = new SqlCommand("""
UPDATE dbo.TDSTNotificationOutbox
 SET Attempts=Attempts+1,LastError=N'เกิดข้อผิดพลาดในการส่งแจ้งเตือน',
 StatusCode=CASE WHEN Attempts+1>=5 THEN 'FAILED' ELSE 'PENDING' END,
 NextAttemptAt=DATEADD(second,60,SYSUTCDATETIME())
 WHERE OutboxID=@id AND StatusCode='PENDING';
""",db);
            retry.Parameters.Add("@id",SqlDbType.BigInt).Value=outboxId;
            await retry.ExecuteNonQueryAsync(token);
            return true;
        }
    }
}
