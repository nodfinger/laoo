using System.Data;
using Microsoft.Data.SqlClient;

namespace LaooApi.Services;

/// <summary>Enqueues an approval notice for the current purchase approval step.</summary>
internal static class PurchaseApprovalNotification
{
    internal static string ActionEligibleSql(string source, string user, string key) => $$"""
EXISTS(SELECT 1 FROM dbo.TDAPPurchaseRequest R
 CROSS APPLY (SELECT TOP(1) H.HistoryID,H.EventCode,H.ActorUserID FROM dbo.TDSTPurchaseApprovalHistory H
   WHERE H.CompanyID=R.CompanyID AND H.RequestID=R.RequestID ORDER BY H.HistoryID DESC) H
 JOIN dbo.TDSTCompanyNotificationMenu M ON M.CompanyID=R.CompanyID AND M.MenuCode=N'69002' AND M.IsEnabled=1
 JOIN dbo.TDSTCompanyNotificationEvent CFG ON CFG.CompanyID=R.CompanyID AND CFG.MenuCode=M.MenuCode
   AND CFG.EventCode=CASE H.EventCode WHEN 'RETURN' THEN 'RETURNED' WHEN 'HOLD' THEN 'HOLD' WHEN 'CANCEL' THEN 'CANCELLED' WHEN 'APPROVED' THEN 'APPROVED' WHEN 'REJECTED' THEN 'REJECTED' END
   AND CFG.IsEnabled=1 AND CFG.RealtimeEnabled=1
 JOIN dbo.TDSTNotificationEvent EV ON EV.MenuCode=CFG.MenuCode AND EV.EventCode=CFG.EventCode AND EV.IsActive=1
 JOIN dbo.TDADUser U ON U.CompanyID=R.CompanyID AND U.UserID={{user}} AND U.IsActive=1
 OUTER APPLY (SELECT TOP(1) E.NotifyInSystem FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1 WHERE UE.CompanyID=U.CompanyID AND UE.UserID=U.UserID AND UE.IsActive=1 ORDER BY E.EmployeeID) EmployeePreference
 LEFT JOIN dbo.TDADPersonNotificationPreference NP ON NP.CompanyID=U.CompanyID AND NP.PersonID=U.PersonID
 WHERE R.CompanyID=@company AND R.RequestID={{source}} AND U.UserID<>H.ActorUserID
 AND {{key}}=CONCAT(N'purchase-action:',R.RequestID,N':',H.HistoryID,N':',U.UserID)
 AND ((H.EventCode='RETURN' AND R.StatusCode='RETURNED' AND U.UserID=R.RequesterUserID)
   OR (H.EventCode='HOLD' AND R.StatusCode='HOLD' AND U.UserID=R.RequesterUserID)
   OR (H.EventCode='APPROVED' AND R.StatusCode='APPROVED' AND U.UserID=R.RequesterUserID)
   OR (H.EventCode='REJECTED' AND R.StatusCode='REJECTED' AND U.UserID=R.RequesterUserID)
   OR (H.EventCode='CANCEL' AND R.StatusCode='CANCELLED' AND EXISTS(
      SELECT 1 FROM dbo.TDSTPurchaseApprovalCandidate S JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=S.CompanyID AND UE.EmployeeID=S.EmployeeID AND UE.UserID=U.UserID AND UE.IsActive=1
      JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1
      WHERE S.CompanyID=R.CompanyID AND S.RequestID=R.RequestID AND S.Decision IS NULL AND S.StepNo=(SELECT MIN(X.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate X WHERE X.CompanyID=R.CompanyID AND X.RequestID=R.RequestID AND X.Decision IS NULL))))
 AND COALESCE(NP.NotifyInSystem,EmployeePreference.NotifyInSystem,CONVERT(bit,1))=1
 AND (EV.AvailableFree=1 OR EXISTS(SELECT 1 FROM dbo.TDSTCompanySetUp CS
  JOIN dbo.TDADProject P ON P.ProjectCode=N'LAOO_NOTIFICATION' AND P.IsActive=1
  JOIN dbo.TDADCompanyProject CP ON CP.CompanyID=CS.CompanyID AND CP.PartnerID=CS.PartnerID AND CP.ProjectID=P.ProjectID AND CP.IsEnabled=1 AND (CP.StartDate IS NULL OR CP.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CP.ExpireDate IS NULL OR CP.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
  JOIN dbo.TDADCompanyProjectSubscription SUB ON SUB.CompanyID=CS.CompanyID AND SUB.PartnerID=CS.PartnerID AND SUB.ProjectID=P.ProjectID AND SUB.IsCurrent=1 AND SUB.StatusCode IN(N'ACTIVE',N'TRIAL') AND SUB.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (SUB.ExpireDate IS NULL OR SUB.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
  JOIN dbo.TDADProjectPackage PK ON PK.PackageID=SUB.PackageID AND PK.ProjectID=P.ProjectID AND PK.IsActive=1
  JOIN dbo.TDADProjectPackageFeature PF ON PF.PackageID=PK.PackageID AND PF.FeatureCode=N'NOTIFICATION_SYSTEM' AND PF.IsEnabled=1
  JOIN dbo.TDADCompanyFeature CF ON CF.CompanyID=CS.CompanyID AND CF.PartnerID=CS.PartnerID AND CF.ProjectID=P.ProjectID AND CF.FeatureCode=PF.FeatureCode AND CF.IsEnabled=1 AND (CF.StartDate IS NULL OR CF.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CF.ExpireDate IS NULL OR CF.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
  JOIN dbo.TDADFeature F ON F.FeatureCode=CF.FeatureCode AND F.IsActive=1 WHERE CS.CompanyID=R.CompanyID AND CS.IsActive=1)))
""";

    public static async Task EnqueueActionAsync(SqlConnection db, SqlTransaction tx, long companyId,
        long requestId, long actorId, string action, CancellationToken token)
    {
        if (action is not ("RETURN" or "HOLD" or "CANCEL" or "APPROVED" or "REJECTED")) throw new ArgumentException("Invalid action", nameof(action));
        await using var command = new SqlCommand("""
INSERT dbo.TDSTNotificationOutbox(CompanyID,RecipientUserID,SourceProject,SourceType,SourceID,Title,Message,IdempotencyKey,CreatedBy)
SELECT D.CompanyID,Target.UserID,N'LAOO_PURCHASING',N'PURCHASE_APPROVAL_ACTION',D.RequestID,
 CASE A.EventCode WHEN 'RETURN' THEN N'ใบแจ้งความต้องการสินค้าถูกตีกลับ' WHEN 'HOLD' THEN N'ใบแจ้งความต้องการสินค้าพักไว้' WHEN 'APPROVED' THEN N'ใบแจ้งความต้องการสินค้าอนุมัติแล้ว' WHEN 'REJECTED' THEN N'ใบแจ้งความต้องการสินค้าไม่อนุมัติ' ELSE N'ใบแจ้งความต้องการสินค้าถูกยกเลิก' END,
 CONCAT(N'เอกสาร ',D.RequestNo,CASE A.EventCode WHEN 'RETURN' THEN N' ถูกตีกลับ' WHEN 'HOLD' THEN N' ถูกพักไว้' WHEN 'APPROVED' THEN N' อนุมัติแล้ว' WHEN 'REJECTED' THEN N' ไม่อนุมัติ' ELSE N' ถูกยกเลิก' END),
 CONCAT(N'purchase-action:',D.RequestID,N':',A.HistoryID,N':',Target.UserID),@actor
FROM dbo.TDAPPurchaseRequest D CROSS APPLY (SELECT TOP(1) HistoryID,EventCode FROM dbo.TDSTPurchaseApprovalHistory H
 WHERE H.CompanyID=D.CompanyID AND H.RequestID=D.RequestID ORDER BY HistoryID DESC) A
JOIN dbo.TDADUser Target ON Target.CompanyID=D.CompanyID AND Target.IsActive=1
WHERE D.CompanyID=@company AND D.RequestID=@request AND A.EventCode=@action AND
""" + " " + ActionEligibleSql("@request", "Target.UserID", "CONCAT(N'purchase-action:',D.RequestID,N':',A.HistoryID,N':',Target.UserID)") + " " + """
 AND NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox O WITH(UPDLOCK,HOLDLOCK)
 WHERE O.CompanyID=D.CompanyID AND O.SourceProject=N'LAOO_PURCHASING' AND O.IdempotencyKey=CONCAT(N'purchase-action:',D.RequestID,N':',A.HistoryID,N':',Target.UserID));
""",db,tx);
        command.Parameters.Add("@company",SqlDbType.BigInt).Value=companyId;
        command.Parameters.Add("@request",SqlDbType.BigInt).Value=requestId;
        command.Parameters.Add("@actor",SqlDbType.BigInt).Value=actorId;
        command.Parameters.Add("@action",SqlDbType.VarChar,20).Value=action;
        await command.ExecuteNonQueryAsync(token);
    }

    // All expressions are fixed server-owned SQL fragments, never client input.
    internal static string EligibleSql(string source, string user, string key) => $$"""
EXISTS(SELECT 1 FROM dbo.TDAPPurchaseRequest R
 CROSS APPLY (SELECT MAX(H.HistoryID) HistoryID FROM dbo.TDSTPurchaseApprovalHistory H
   WHERE H.CompanyID=R.CompanyID AND H.RequestID=R.RequestID AND H.EventCode IN(N'SUBMITTED',N'RESUME')) Submission
 JOIN dbo.TDSTCompanyNotificationMenu MC ON MC.CompanyID=R.CompanyID AND MC.MenuCode=N'69002' AND MC.IsEnabled=1
 JOIN dbo.TDSTCompanyNotificationEvent CFG ON CFG.CompanyID=R.CompanyID AND CFG.MenuCode=MC.MenuCode
   AND CFG.EventCode=N'APPROVAL_REQUESTED' AND CFG.IsEnabled=1 AND CFG.RealtimeEnabled=1
 JOIN dbo.TDSTNotificationEvent EV ON EV.MenuCode=CFG.MenuCode AND EV.EventCode=CFG.EventCode AND EV.IsActive=1
 JOIN dbo.TDSTPurchaseApprovalCandidate S ON S.CompanyID=R.CompanyID AND S.RequestID=R.RequestID AND S.Decision IS NULL
   AND S.StepNo=(SELECT MIN(X.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate X WHERE X.CompanyID=R.CompanyID AND X.RequestID=R.RequestID AND X.Decision IS NULL)
 JOIN dbo.TDADEmployee E ON E.CompanyID=S.CompanyID AND E.EmployeeID=S.EmployeeID AND E.IsActive=1
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
 JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
 LEFT JOIN dbo.TDADPersonNotificationPreference NP ON NP.CompanyID=U.CompanyID AND NP.PersonID=U.PersonID
 WHERE R.CompanyID=@company AND R.RequestID={{source}} AND R.StatusCode=N'SUBMITTED'
 AND U.UserID={{user}} AND U.UserID<>R.RequesterUserID
 AND {{key}}=CONCAT(N'purchase-step:',R.RequestID,N':',Submission.HistoryID,N':',S.StepNo,N':',U.UserID)
 AND COALESCE(NP.NotifyInSystem,E.NotifyInSystem,CONVERT(bit,1))=1
 AND (EV.AvailableFree=1 OR EXISTS(
  SELECT 1 FROM dbo.TDSTCompanySetUp CS
  JOIN dbo.TDADProject P ON P.ProjectCode=N'LAOO_NOTIFICATION' AND P.IsActive=1
  JOIN dbo.TDADCompanyProject CP ON CP.CompanyID=CS.CompanyID AND CP.PartnerID=CS.PartnerID AND CP.ProjectID=P.ProjectID AND CP.IsEnabled=1
   AND (CP.StartDate IS NULL OR CP.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CP.ExpireDate IS NULL OR CP.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
  JOIN dbo.TDADCompanyProjectSubscription SUB ON SUB.CompanyID=CS.CompanyID AND SUB.PartnerID=CS.PartnerID AND SUB.ProjectID=P.ProjectID AND SUB.IsCurrent=1
   AND SUB.StatusCode IN (N'ACTIVE',N'TRIAL') AND SUB.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (SUB.ExpireDate IS NULL OR SUB.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
  JOIN dbo.TDADProjectPackage PK ON PK.PackageID=SUB.PackageID AND PK.ProjectID=P.ProjectID AND PK.IsActive=1
  JOIN dbo.TDADProjectPackageFeature PF ON PF.PackageID=PK.PackageID AND PF.FeatureCode=N'NOTIFICATION_SYSTEM' AND PF.IsEnabled=1
  JOIN dbo.TDADCompanyFeature CF ON CF.CompanyID=CS.CompanyID AND CF.PartnerID=CS.PartnerID AND CF.ProjectID=P.ProjectID AND CF.FeatureCode=PF.FeatureCode AND CF.IsEnabled=1
   AND (CF.StartDate IS NULL OR CF.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CF.ExpireDate IS NULL OR CF.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
  JOIN dbo.TDADFeature F ON F.FeatureCode=CF.FeatureCode AND F.IsActive=1 WHERE CS.CompanyID=R.CompanyID AND CS.IsActive=1)))
""";

    public static async Task EnqueueAsync(SqlConnection db, SqlTransaction tx, long companyId,
        long requestId, long actorId, CancellationToken token)
    {
        await using var command = new SqlCommand("""
INSERT dbo.TDSTNotificationOutbox
 (CompanyID,RecipientUserID,SourceProject,SourceType,SourceID,Title,Message,IdempotencyKey,CreatedBy)
SELECT DISTINCT R.CompanyID,U.UserID,N'LAOO_PURCHASING',N'PURCHASE_APPROVAL_STEP_REQUESTED',R.RequestID,
 N'ใบแจ้งความต้องการสินค้ารออนุมัติ',CONCAT(N'เอกสาร ',R.RequestNo,N' รอการพิจารณา'),
 CONCAT(N'purchase-step:',R.RequestID,N':',Submission.HistoryID,N':',S.StepNo,N':',U.UserID),@actor
FROM dbo.TDAPPurchaseRequest R
CROSS APPLY (SELECT MAX(H.HistoryID) HistoryID FROM dbo.TDSTPurchaseApprovalHistory H
 WHERE H.CompanyID=R.CompanyID AND H.RequestID=R.RequestID AND H.EventCode IN(N'SUBMITTED',N'RESUME')) Submission
JOIN dbo.TDSTCompanyNotificationMenu MC ON MC.CompanyID=R.CompanyID AND MC.MenuCode=N'69002' AND MC.IsEnabled=1
JOIN dbo.TDSTCompanyNotificationEvent CFG ON CFG.CompanyID=R.CompanyID AND CFG.MenuCode=MC.MenuCode
 AND CFG.EventCode=N'APPROVAL_REQUESTED' AND CFG.IsEnabled=1 AND CFG.RealtimeEnabled=1
JOIN dbo.TDSTNotificationEvent EV ON EV.MenuCode=CFG.MenuCode AND EV.EventCode=CFG.EventCode AND EV.IsActive=1
JOIN dbo.TDSTPurchaseApprovalCandidate S ON S.CompanyID=R.CompanyID AND S.RequestID=R.RequestID AND S.Decision IS NULL
 AND S.StepNo=(SELECT MIN(X.StepNo) FROM dbo.TDSTPurchaseApprovalCandidate X WHERE X.CompanyID=R.CompanyID AND X.RequestID=R.RequestID AND X.Decision IS NULL)
JOIN dbo.TDADEmployee E ON E.CompanyID=S.CompanyID AND E.EmployeeID=S.EmployeeID AND E.IsActive=1
JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
LEFT JOIN dbo.TDADPersonNotificationPreference NP ON NP.CompanyID=U.CompanyID AND NP.PersonID=U.PersonID
WHERE R.CompanyID=@company AND R.RequestID=@request AND R.StatusCode=N'SUBMITTED' AND U.UserID<>R.RequesterUserID
 AND Submission.HistoryID IS NOT NULL
 AND NOT EXISTS (SELECT 1 FROM dbo.TDSTNotificationOutbox N WITH(UPDLOCK,HOLDLOCK)
   WHERE N.CompanyID=R.CompanyID AND N.SourceProject=N'LAOO_PURCHASING'
    AND N.IdempotencyKey=CONCAT(N'purchase-step:',R.RequestID,N':',Submission.HistoryID,N':',S.StepNo,N':',U.UserID))
 AND COALESCE(NP.NotifyInSystem,E.NotifyInSystem,CONVERT(bit,1))=1
 AND (EV.AvailableFree=1 OR EXISTS(
  SELECT 1 FROM dbo.TDSTCompanySetUp CS
  JOIN dbo.TDADProject P ON P.ProjectCode=N'LAOO_NOTIFICATION' AND P.IsActive=1
  JOIN dbo.TDADCompanyProject CP ON CP.CompanyID=CS.CompanyID AND CP.PartnerID=CS.PartnerID AND CP.ProjectID=P.ProjectID AND CP.IsEnabled=1
   AND (CP.StartDate IS NULL OR CP.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CP.ExpireDate IS NULL OR CP.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
  JOIN dbo.TDADCompanyProjectSubscription SUB ON SUB.CompanyID=CS.CompanyID AND SUB.PartnerID=CS.PartnerID AND SUB.ProjectID=P.ProjectID AND SUB.IsCurrent=1
   AND SUB.StatusCode IN (N'ACTIVE',N'TRIAL') AND SUB.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (SUB.ExpireDate IS NULL OR SUB.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
  JOIN dbo.TDADProjectPackage PK ON PK.PackageID=SUB.PackageID AND PK.ProjectID=P.ProjectID AND PK.IsActive=1
  JOIN dbo.TDADProjectPackageFeature PF ON PF.PackageID=PK.PackageID AND PF.FeatureCode=N'NOTIFICATION_SYSTEM' AND PF.IsEnabled=1
  JOIN dbo.TDADCompanyFeature CF ON CF.CompanyID=CS.CompanyID AND CF.PartnerID=CS.PartnerID AND CF.ProjectID=P.ProjectID AND CF.FeatureCode=PF.FeatureCode AND CF.IsEnabled=1
   AND (CF.StartDate IS NULL OR CF.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CF.ExpireDate IS NULL OR CF.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
  JOIN dbo.TDADFeature F ON F.FeatureCode=CF.FeatureCode AND F.IsActive=1
  WHERE CS.CompanyID=R.CompanyID AND CS.IsActive=1));
""", db, tx);
        command.Parameters.Add("@company", SqlDbType.BigInt).Value = companyId;
        command.Parameters.Add("@request", SqlDbType.BigInt).Value = requestId;
        command.Parameters.Add("@actor", SqlDbType.BigInt).Value = actorId;
        await command.ExecuteNonQueryAsync(token);
    }
}
