from pathlib import Path

source = Path('laoo_api/Controllers/TravelClaimController.Approval.cs').read_text(encoding='utf-8')
pending = source.split('public async Task<IActionResult> MyPendingApprovals', 1)[1].split('new SqlCommand("""', 1)[1].split('""",db)', 1)[0]
ack = source.split('public async Task<IActionResult> AcknowledgeApprovalEvent', 1)[1].split('new SqlCommand("""', 1)[1].split('""",db,tx)', 1)[0]
sql = r'''
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @company bigint,@user bigint,@id bigint,@history bigint;
SELECT TOP(1) @company=CompanyID,@user=UserID,@id=Id FROM dbo.TDSTTravelClaim ORDER BY Id DESC;
IF @id IS NULL THROW 55501,'No travel document for test',1;
UPDATE dbo.TDSTTravelClaim SET ApprovalStatus='HOLD' WHERE CompanyID=@company AND Id=@id;
INSERT dbo.TDSTTravelApprovalHistory(CompanyID,ClaimID,EventCode,ActorUserID,Reason) VALUES(@company,@id,'HOLD',@user+1000000,N'test');
SET @history=SCOPE_IDENTITY();
''' + pending + '\n' + ack + r'''
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalAcknowledgement WHERE CompanyID=@company AND UserID=@user AND HistoryID=@history)
 THROW 55502,'Acknowledgement missing',1;
''' + ack + r'''
IF (SELECT COUNT(*) FROM dbo.TDSTTravelApprovalAcknowledgement WHERE CompanyID=@company AND UserID=@user AND HistoryID=@history)<>1
 THROW 55503,'Acknowledgement is not idempotent',1;
UPDATE dbo.TDSTTravelClaim SET ApprovalStatus='CANCELLED' WHERE CompanyID=@company AND Id=@id;
INSERT dbo.TDSTTravelApprovalHistory(CompanyID,ClaimID,EventCode,ActorUserID,Reason) VALUES(@company,@id,'CANCEL',@user+1000000,N'test');
SET @history=SCOPE_IDENTITY();
''' + pending + '\n' + ack + r'''
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalAcknowledgement WHERE CompanyID=@company AND UserID=@user AND HistoryID=@history)
 THROW 55504,'Cancellation acknowledgement missing',1;
''' + pending + r'''
ROLLBACK;
PRINT 'Pending status query and event acknowledgement passed; data rolled back.';
'''
Path('tmp_approval_pending_ack_check.sql').write_text(sql, encoding='utf-8')
