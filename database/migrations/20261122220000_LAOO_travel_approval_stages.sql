SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
-- Separate snapshot tables keep documents already submitted through the
-- original single-recipient workflow unchanged.
IF OBJECT_ID(N'dbo.TDSTTravelApprovalStage',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTTravelApprovalStage(
  CompanyID bigint NOT NULL, ClaimID bigint NOT NULL, StepNo int NOT NULL,
  ApprovalCondition varchar(3) NOT NULL,
  CONSTRAINT PK_TravelApprovalStage PRIMARY KEY(CompanyID,ClaimID,StepNo),
  CONSTRAINT CK_TravelApprovalStage_Condition CHECK(ApprovalCondition IN ('ANY','ALL')),
  CONSTRAINT CK_TravelApprovalStage_Number CHECK(StepNo>0)
 );
END;
IF OBJECT_ID(N'dbo.TDSTTravelApprovalStagePosition',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTTravelApprovalStagePosition(
  CompanyID bigint NOT NULL, ClaimID bigint NOT NULL, StepNo int NOT NULL,
  PositionCode nvarchar(20) NOT NULL,
  Decision varchar(10) NULL, DecidedAt datetime2 NULL, DecidedBy bigint NULL,
  CONSTRAINT PK_TravelApprovalStagePosition PRIMARY KEY(CompanyID,ClaimID,StepNo,PositionCode),
  CONSTRAINT FK_TravelApprovalStagePosition_Stage FOREIGN KEY(CompanyID,ClaimID,StepNo)
   REFERENCES dbo.TDSTTravelApprovalStage(CompanyID,ClaimID,StepNo),
  CONSTRAINT CK_TravelApprovalStagePosition_Decision CHECK(Decision IS NULL OR Decision IN ('APPROVED','REJECTED'))
 );
END;
IF OBJECT_ID(N'dbo.TDSTTravelApprovalStageCandidate',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTTravelApprovalStageCandidate(
  CompanyID bigint NOT NULL, ClaimID bigint NOT NULL, StepNo int NOT NULL,
  PositionCode nvarchar(20) NOT NULL, EmployeeID bigint NOT NULL,
  CONSTRAINT PK_TravelApprovalStageCandidate PRIMARY KEY(CompanyID,ClaimID,StepNo,PositionCode,EmployeeID),
  CONSTRAINT FK_TravelApprovalStageCandidate_Position FOREIGN KEY(CompanyID,ClaimID,StepNo,PositionCode)
   REFERENCES dbo.TDSTTravelApprovalStagePosition(CompanyID,ClaimID,StepNo,PositionCode)
 );
 CREATE INDEX IX_TravelApprovalStageCandidate_Employee
  ON dbo.TDSTTravelApprovalStageCandidate(CompanyID,EmployeeID,ClaimID,StepNo);
END;
IF OBJECT_ID(N'dbo.TDSTTravelApprovalSubmissionStagePosition',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTTravelApprovalSubmissionStagePosition(
  SubmissionID bigint NOT NULL, StepNo int NOT NULL,
  PositionCode nvarchar(20) NOT NULL, ApprovalCondition varchar(3) NOT NULL,
  CONSTRAINT PK_TravelSubmissionStagePosition PRIMARY KEY(SubmissionID,StepNo,PositionCode),
  CONSTRAINT FK_TravelSubmissionStagePosition_Submission FOREIGN KEY(SubmissionID)
   REFERENCES dbo.TDSTTravelApprovalSubmission(SubmissionID),
  CONSTRAINT CK_TravelSubmissionStagePosition_Condition CHECK(ApprovalCondition IN ('ANY','ALL'))
 );
END;
IF OBJECT_ID(N'dbo.TDSTTravelApprovalSubmissionStageCandidate',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTTravelApprovalSubmissionStageCandidate(
  SubmissionID bigint NOT NULL, StepNo int NOT NULL,
  PositionCode nvarchar(20) NOT NULL, EmployeeID bigint NOT NULL,
  CONSTRAINT PK_TravelSubmissionStageCandidate PRIMARY KEY(SubmissionID,StepNo,PositionCode,EmployeeID),
  CONSTRAINT FK_TravelSubmissionStageCandidate_Position FOREIGN KEY(SubmissionID,StepNo,PositionCode)
   REFERENCES dbo.TDSTTravelApprovalSubmissionStagePosition(SubmissionID,StepNo,PositionCode)
 );
END;
COMMIT;
