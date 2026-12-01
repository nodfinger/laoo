IF OBJECT_ID(N'dbo.TDSTTravelApprovalStep', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTTravelApprovalStep (
   CompanyID bigint NOT NULL,
   ClaimID bigint NOT NULL REFERENCES dbo.TDSTTravelClaim(Id),
   StepNo int NOT NULL,
   ApproverEmployeeID bigint NOT NULL,
   SubmittedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
   Decision varchar(10) NULL CHECK (Decision IN ('APPROVED','REJECTED')),
   DecidedAt datetime2 NULL,
   DecidedBy bigint NULL,
   Reason nvarchar(500) NULL,
   CONSTRAINT PK_TravelApprovalStep PRIMARY KEY (CompanyID, ClaimID, StepNo),
   CONSTRAINT UQ_TravelApprovalRecipient UNIQUE (CompanyID, ClaimID, ApproverEmployeeID)
 );
END;
