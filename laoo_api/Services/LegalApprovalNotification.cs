using System.Data;
using Microsoft.Data.SqlClient;

namespace LaooApi.Services;

internal static class LegalApprovalNotification
{
    public static async Task EnqueueAsync(SqlConnection db, SqlTransaction tx, long companyId,
        long claimId, long actorId, CancellationToken token)
    {
        await using var command = new SqlCommand("""
DECLARE @eventKey nvarchar(100)=CONVERT(nvarchar(36),NEWID());
INSERT dbo.TDSTNotificationOutbox
 (CompanyID,RecipientUserID,SourceProject,SourceType,SourceID,Title,Message,IdempotencyKey,CreatedBy)
SELECT DISTINCT C.CompanyID,U.UserID,N'LAOO_MY',N'LEGAL_APPROVAL_REQUESTED',C.Id,
 N'ใบเบิกค่าเดินทางรออนุมัติ',CONCAT(N'เอกสาร ',C.RequestNo,N' รอการพิจารณา'),
 CONCAT(N'legal:',C.Id,N':',@eventKey,N':',U.UserID),@actor
FROM dbo.TDSTLegalRequest C
JOIN dbo.TDSTCompanyNotificationMenu MENUCFG ON MENUCFG.CompanyID=C.CompanyID AND MENUCFG.MenuCode=N'70002' AND MENUCFG.IsEnabled=1
JOIN dbo.TDSTCompanyNotificationEvent CFG ON CFG.CompanyID=C.CompanyID AND CFG.MenuCode=N'70002'
 AND CFG.EventCode=N'APPROVAL_REQUESTED' AND CFG.IsEnabled=1 AND CFG.RealtimeEnabled=1
JOIN dbo.TDSTNotificationEvent EV ON EV.MenuCode=CFG.MenuCode AND EV.EventCode=CFG.EventCode AND EV.IsActive=1
JOIN dbo.TDSTLegalRequestStep Step ON Step.RequestID=C.Id AND Step.DecidedAt IS NULL AND Step.StepNo=(SELECT MIN(S.StepNo) FROM dbo.TDSTLegalRequestStep S WHERE S.RequestID=C.Id AND S.DecidedAt IS NULL)
JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=Step.EmployeeID AND E.IsActive=1
JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
LEFT JOIN dbo.TDADPersonNotificationPreference NP ON NP.CompanyID=U.CompanyID AND NP.PersonID=U.PersonID
WHERE C.CompanyID=@company AND C.Id=@claim AND C.Status='PENDING' AND U.UserID<>C.UserID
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
  WHERE CS.CompanyID=C.CompanyID AND CS.IsActive=1))
 AND COALESCE(NP.NotifyInSystem,E.NotifyInSystem,CONVERT(bit,1))=1
 AND NOT EXISTS (SELECT 1 FROM dbo.TDSTNotificationOutbox N WITH(UPDLOCK,HOLDLOCK)
   WHERE N.CompanyID=C.CompanyID AND N.SourceProject=N'LAOO_MY' AND N.IdempotencyKey=CONCAT(N'legal:',C.Id,N':',@eventKey,N':',U.UserID));
""", db, tx);
        command.Parameters.Add("@company",SqlDbType.BigInt).Value=companyId;
        command.Parameters.Add("@claim",SqlDbType.BigInt).Value=claimId;
        command.Parameters.Add("@actor",SqlDbType.BigInt).Value=actorId;
        await command.ExecuteNonQueryAsync(token);
    }

}
