from pathlib import Path

src=Path('laoo_api/Controllers/TravelClaimController.DocumentActions.cs').read_text(encoding='utf-8')
save=src.split('await using var save=new SqlCommand("""',1)[1].split('""",db,tx)',1)[0].replace("'","''")
call="EXEC sp_executesql N'"+save+"',N'@company bigint,@id bigint,@user bigint,@next varchar(32),@status varchar(32),@action varchar(32),@reason nvarchar(500)',@company,@id,@user,@next,@status,@action,@reason;\n"
setup=r"""
SET XACT_ABORT ON; BEGIN TRANSACTION;
DECLARE @company bigint,@id bigint,@user bigint,@next varchar(32),@status varchar(32),@action varchar(32),@reason nvarchar(500)=NULL;
SELECT TOP(1) @company=CompanyID,@id=Id,@user=UserID FROM dbo.TDSTTravelClaim ORDER BY Id DESC;
IF @id IS NULL THROW 55201,'No test document',1;
DECLARE @steps int=(SELECT COUNT(*) FROM dbo.TDSTTravelApprovalStep WHERE CompanyID=@company AND ClaimID=@id);
UPDATE dbo.TDSTTravelClaim SET ApprovalStatus='PENDING',HoldPreviousStatus=NULL WHERE CompanyID=@company AND Id=@id;
SET @action='HOLD';SET @status='PENDING';SET @next='HOLD';
"""
check1=r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelClaim WHERE CompanyID=@company AND Id=@id AND ApprovalStatus='HOLD' AND HoldPreviousStatus='PENDING') THROW 55202,'Hold did not preserve pending status',1;
SET @action='RESUME';SET @status='HOLD';SET @next='PENDING';
"""
check2=r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelClaim WHERE CompanyID=@company AND Id=@id AND ApprovalStatus='PENDING' AND HoldPreviousStatus IS NULL) THROW 55203,'Resume did not restore pending status',1;
IF @steps<>(SELECT COUNT(*) FROM dbo.TDSTTravelApprovalStep WHERE CompanyID=@company AND ClaimID=@id) THROW 55204,'Hold changed approval steps',1;
SET @action='RETURN';SET @status='PENDING';SET @next='RETURNED';SET @reason=N'test';
"""
check3=r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelClaim WHERE CompanyID=@company AND Id=@id AND ApprovalStatus='RETURNED') THROW 55205,'Return failed',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalHistory WHERE CompanyID=@company AND ClaimID=@id AND EventCode='RETURN' AND Reason=N'test') THROW 55206,'Return history missing',1;
SET @action='CANCEL';SET @status='RETURNED';SET @next='CANCELLED';SET @reason=NULL;
"""
check4=r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelClaim WHERE CompanyID=@company AND Id=@id AND ApprovalStatus='CANCELLED') THROW 55207,'Cancel failed',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalHistory WHERE CompanyID=@company AND ClaimID=@id AND EventCode='CANCEL') THROW 55208,'Cancel history missing',1;
ROLLBACK; PRINT 'Hold, resume, return, cancel and history transaction passed; all changes rolled back.';
"""
Path('tmp_approval_document_actions_check.sql').write_text(setup+call+check1+call+check2+call+check3+call+check4,encoding='utf-8')
