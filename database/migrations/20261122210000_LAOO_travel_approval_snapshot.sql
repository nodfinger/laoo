SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF OBJECT_ID(N'dbo.TDSTTravelApprovalSubmission',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTTravelApprovalSubmission(
  SubmissionID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
  CompanyID bigint NOT NULL,
  ClaimID bigint NOT NULL,
  OwnerUserID bigint NOT NULL,
  SubmittedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME()
 );
 CREATE INDEX IX_TravelApprovalSubmission_Owner ON dbo.TDSTTravelApprovalSubmission(CompanyID,OwnerUserID,SubmissionID DESC);
END;
IF OBJECT_ID(N'dbo.TDSTTravelApprovalSubmissionStep',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTTravelApprovalSubmissionStep(
  SubmissionID bigint NOT NULL,
  StepNo int NOT NULL,
  EmployeeID bigint NOT NULL,
  CONSTRAINT PK_TravelApprovalSubmissionStep PRIMARY KEY(SubmissionID,StepNo),
  CONSTRAINT FK_TravelApprovalSubmissionStep_Submission FOREIGN KEY(SubmissionID)
   REFERENCES dbo.TDSTTravelApprovalSubmission(SubmissionID)
 );
END;
COMMIT;
