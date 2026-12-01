IF OBJECT_ID(N'dbo.TDSTTravelApprovalHistory',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTTravelApprovalHistory(
  HistoryID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
  CompanyID bigint NOT NULL, ClaimID bigint NOT NULL,
  EventCode nvarchar(30) NOT NULL, ActorUserID bigint NOT NULL,
  StepNo int NULL, Reason nvarchar(500) NULL,
  EventAt datetime2 NOT NULL CONSTRAINT DF_TravelApprovalHistory_EventAt DEFAULT SYSUTCDATETIME()
 );
 CREATE INDEX IX_TravelApprovalHistory_Claim ON dbo.TDSTTravelApprovalHistory(CompanyID,ClaimID,EventAt,HistoryID);
END;
