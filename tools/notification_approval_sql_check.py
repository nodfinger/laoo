from pathlib import Path

controller = Path('laoo_api/Controllers/NotificationController.cs').read_text(encoding='utf-8')
eligible = controller.split('private const string TravelApprovalEligible = """', 1)[1].split('""";', 1)[0]
writer = Path('laoo_api/Services/TravelApprovalNotification.cs').read_text(encoding='utf-8').split('new SqlCommand("""',1)[1].split('""", db, tx)',1)[0].replace("'", "''")
worker = Path('laoo_api/Services/NotificationOutboxWorker.cs').read_text(encoding='utf-8').split('private async Task<bool> DeliverOne',1)[1].split('await using var cmd = new SqlCommand("""',1)[1].split('""",db,tx)',1)[0].replace("'", "''")
setup=r"""
SET XACT_ABORT ON; BEGIN TRANSACTION;
DECLARE @company bigint,@claim bigint,@owner bigint,@user bigint,@employee bigint,@partner bigint,@person bigint,@project bigint,@package bigint;
SELECT TOP(1) @company=C.CompanyID,@claim=C.Id,@owner=C.UserID,@user=U.UserID,@employee=UE.EmployeeID,@person=U.PersonID,@partner=CS.PartnerID
 FROM dbo.TDSTTravelClaim C JOIN dbo.TDSTCompanySetUp CS ON CS.CompanyID=C.CompanyID AND CS.IsActive=1
 JOIN dbo.TDADUser U ON U.CompanyID=C.CompanyID AND U.UserID<>C.UserID AND U.IsActive=1
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=U.CompanyID AND UE.UserID=U.UserID AND UE.IsActive=1
 JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1
 WHERE U.PersonID IS NOT NULL ORDER BY C.Id DESC;
IF @claim IS NULL THROW 55101,'No test claim and approver',1;
SELECT @project=ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_NOTIFICATION';
SELECT @package=PackageID FROM dbo.TDADProjectPackage WHERE ProjectID=@project AND PackageCode=N'STANDARD';
IF @package IS NULL THROW 55102,'No draft package',1;
UPDATE dbo.TDADProjectPackage SET IsActive=1 WHERE PackageID=@package;
IF EXISTS(SELECT 1 FROM dbo.TDADCompanyProject WHERE CompanyID=@company AND PartnerID=@partner AND ProjectID=@project)
 UPDATE dbo.TDADCompanyProject SET IsEnabled=1,StartDate=NULL,ExpireDate=NULL WHERE CompanyID=@company AND PartnerID=@partner AND ProjectID=@project;
ELSE INSERT dbo.TDADCompanyProject(ProjectID,PartnerID,CompanyID,IsEnabled,IsTrial) VALUES(@project,@partner,@company,1,0);
IF EXISTS(SELECT 1 FROM dbo.TDADCompanyProjectSubscription WHERE CompanyID=@company AND PartnerID=@partner AND ProjectID=@project AND IsCurrent=1)
 UPDATE dbo.TDADCompanyProjectSubscription SET PackageID=@package,StatusCode=N'ACTIVE',StartDate='2020-01-01',ExpireDate=NULL WHERE CompanyID=@company AND PartnerID=@partner AND ProjectID=@project AND IsCurrent=1;
ELSE INSERT dbo.TDADCompanyProjectSubscription(PartnerID,CompanyID,ProjectID,PackageID,StatusCode,StartDate,IsCurrent) VALUES(@partner,@company,@project,@package,N'ACTIVE','2020-01-01',1);
IF EXISTS(SELECT 1 FROM dbo.TDADCompanyFeature WHERE CompanyID=@company AND PartnerID=@partner AND ProjectID=@project AND FeatureCode=N'NOTIFICATION_SYSTEM')
 UPDATE dbo.TDADCompanyFeature SET IsEnabled=1,StartDate=NULL,ExpireDate=NULL WHERE CompanyID=@company AND PartnerID=@partner AND ProjectID=@project AND FeatureCode=N'NOTIFICATION_SYSTEM';
ELSE INSERT dbo.TDADCompanyFeature(ProjectID,PartnerID,CompanyID,FeatureCode,IsEnabled,IsTrial) VALUES(@project,@partner,@company,N'NOTIFICATION_SYSTEM',1,0);
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationMenu WHERE CompanyID=@company AND MenuCode=N'66001') UPDATE dbo.TDSTCompanyNotificationMenu SET IsEnabled=1 WHERE CompanyID=@company AND MenuCode=N'66001';
ELSE INSERT dbo.TDSTCompanyNotificationMenu(CompanyID,MenuCode,IsEnabled,UpdatedBy) VALUES(@company,N'66001',1,@user);
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationEvent WHERE CompanyID=@company AND MenuCode=N'66001' AND EventCode=N'APPROVAL_REQUESTED') UPDATE dbo.TDSTCompanyNotificationEvent SET IsEnabled=1,RealtimeEnabled=1 WHERE CompanyID=@company AND MenuCode=N'66001' AND EventCode=N'APPROVAL_REQUESTED';
ELSE INSERT dbo.TDSTCompanyNotificationEvent(CompanyID,MenuCode,EventCode,IsEnabled,RealtimeEnabled,UpdatedBy) VALUES(@company,N'66001',N'APPROVAL_REQUESTED',1,1,@user);
IF EXISTS(SELECT 1 FROM dbo.TDADPersonNotificationPreference WHERE CompanyID=@company AND PersonID=@person) UPDATE dbo.TDADPersonNotificationPreference SET NotifyInSystem=1 WHERE CompanyID=@company AND PersonID=@person;
ELSE INSERT dbo.TDADPersonNotificationPreference(CompanyID,PersonID,NotifyInSystem,CreateBy) VALUES(@company,@person,1,@user);
UPDATE dbo.TDSTTravelClaim SET ApprovalStatus=N'PENDING' WHERE CompanyID=@company AND Id=@claim;
DELETE dbo.TDSTTravelApprovalStep WHERE CompanyID=@company AND ClaimID=@claim;
INSERT dbo.TDSTTravelApprovalStep(CompanyID,ClaimID,StepNo,ApproverEmployeeID) VALUES(@company,@claim,1,@employee);
DECLARE @before bigint=ISNULL((SELECT MAX(OutboxID) FROM dbo.TDSTNotificationOutbox),0);
"""
runwriter="EXEC sp_executesql N'"+writer+"',N'@company bigint,@claim bigint,@actor bigint',@company,@claim,@owner;\n"
check=r"""
DECLARE @id bigint=(SELECT TOP(1) OutboxID FROM dbo.TDSTNotificationOutbox WHERE OutboxID>@before AND CompanyID=@company AND SourceID=@claim AND RecipientUserID=@user AND SourceType=N'TRAVEL_APPROVAL_REQUESTED' ORDER BY OutboxID DESC);
IF @id IS NULL THROW 55103,'Paid approval notification missing',1;
"""+"IF NOT EXISTS(SELECT 1 FROM (SELECT @claim SourceID,SYSUTCDATETIME() CreateDate) N WHERE "+eligible+") THROW 55107,'Current approver could not see entitled claim',1;\n"+"EXEC sp_executesql N'"+worker+"',N'@id bigint',@id=@id;\n"+r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox O JOIN dbo.TDADNotification N ON N.CompanyID=O.CompanyID AND N.RecipientUserID=O.RecipientUserID AND N.NotificationID=O.NotificationID WHERE O.OutboxID=@id AND O.StatusCode='DELIVERED') THROW 55108,'Approval notification not delivered',1;
DELETE dbo.TDSTTravelApprovalStep WHERE CompanyID=@company AND ClaimID=@claim AND StepNo=1;
"""+"IF EXISTS(SELECT 1 FROM (SELECT @claim SourceID,SYSUTCDATETIME() CreateDate) N WHERE "+eligible+") THROW 55113,'Previous approver retained access after step changed',1;\n"+r"""
INSERT dbo.TDSTTravelApprovalStep(CompanyID,ClaimID,StepNo,ApproverEmployeeID) VALUES(@company,@claim,1,@employee);
DECLARE @otherCompany bigint=(SELECT TOP(1) CompanyID FROM dbo.TDSTCompanySetUp WHERE CompanyID<>@company AND IsActive=1);
IF @otherCompany IS NOT NULL
BEGIN
 DECLARE @originalCompany bigint=@company; SET @company=@otherCompany;
"""+" IF EXISTS(SELECT 1 FROM (SELECT @claim SourceID,SYSUTCDATETIME() CreateDate) N WHERE "+eligible+") THROW 55114,'Cross-company notification visible',1;\n"+r"""
 SET @company=@originalCompany;
END;
"""+runwriter+r"""
SET @id=(SELECT TOP(1) OutboxID FROM dbo.TDSTNotificationOutbox WHERE OutboxID>@id AND CompanyID=@company AND SourceID=@claim AND RecipientUserID=@user AND SourceType=N'TRAVEL_APPROVAL_REQUESTED' ORDER BY OutboxID DESC);
IF @id IS NULL THROW 55109,'Approval retry test notification missing',1;
UPDATE dbo.TDADCompanyFeature SET IsEnabled=0 WHERE CompanyID=@company AND PartnerID=@partner AND ProjectID=@project AND FeatureCode=N'NOTIFICATION_SYSTEM';
"""+"IF EXISTS(SELECT 1 FROM (SELECT @claim SourceID,SYSUTCDATETIME() CreateDate) N WHERE "+eligible+") THROW 55110,'Revoked package still visible',1;\n"+"DECLARE @previous bigint=(SELECT ISNULL(MAX(OutboxID),0) FROM dbo.TDSTNotificationOutbox);\n"+runwriter+r"""
IF EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox WHERE OutboxID>@previous AND CompanyID=@company AND SourceID=@claim AND RecipientUserID=@user) THROW 55111,'Free company received paid notification',1;
"""+"EXEC sp_executesql N'"+worker+"',N'@id bigint',@id=@id;\n"+r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox WHERE OutboxID=@id AND StatusCode='CANCELLED') THROW 55104,'Revoked entitlement was not cancelled',1;
UPDATE dbo.TDADCompanyFeature SET IsEnabled=1 WHERE CompanyID=@company AND PartnerID=@partner AND ProjectID=@project AND FeatureCode=N'NOTIFICATION_SYSTEM';
"""+runwriter+r"""
SET @id=(SELECT TOP(1) OutboxID FROM dbo.TDSTNotificationOutbox WHERE OutboxID>@id AND CompanyID=@company AND SourceID=@claim AND RecipientUserID=@user AND SourceType=N'TRAVEL_APPROVAL_REQUESTED' ORDER BY OutboxID DESC);
IF @id IS NULL THROW 55105,'Second approval notification missing',1;
UPDATE dbo.TDSTTravelClaim SET ApprovalStatus=N'DRAFT' WHERE CompanyID=@company AND Id=@claim;
"""+"IF EXISTS(SELECT 1 FROM (SELECT @claim SourceID,SYSUTCDATETIME() CreateDate) N WHERE "+eligible+") THROW 55112,'Withdrawn claim remained visible',1;\n"+r"""
"""+"EXEC sp_executesql N'"+worker+"',N'@id bigint',@id=@id;\n"+r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox WHERE OutboxID=@id AND StatusCode='CANCELLED') THROW 55106,'Withdrawn claim was not cancelled',1;
UPDATE dbo.TDSTTravelClaim SET ApprovalStatus=N'PENDING' WHERE CompanyID=@company AND Id=@claim;
"""+runwriter+r"""
SET @id=(SELECT TOP(1) OutboxID FROM dbo.TDSTNotificationOutbox WHERE CompanyID=@company AND SourceID=@claim AND RecipientUserID=@user AND SourceType=N'TRAVEL_APPROVAL_REQUESTED' ORDER BY OutboxID DESC);
INSERT dbo.TDSTTravelApprovalHistory(CompanyID,ClaimID,EventCode,ActorUserID,EventAt) VALUES(@company,@claim,N'RESUME',@owner,DATEADD(second,1,SYSUTCDATETIME()));
"""+"EXEC sp_executesql N'"+worker+"',N'@id bigint',@id=@id;\n"+r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox WHERE OutboxID=@id AND StatusCode='CANCELLED') THROW 55115,'Previous cycle notification remained deliverable',1;
ROLLBACK; PRINT 'Approval entitlement, recipient and withdrawal checks passed; all changes rolled back.';
"""
Path('tmp_notification_approval_check.sql').write_text(setup+runwriter+check,encoding='utf-8')
