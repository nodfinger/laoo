IF OBJECT_ID(N'dbo.TDSTTravelApprovalAcknowledgement',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTTravelApprovalAcknowledgement(
  CompanyID bigint NOT NULL,
  UserID bigint NOT NULL,
  HistoryID bigint NOT NULL,
  AcknowledgedAt datetime2 NOT NULL CONSTRAINT DF_TravelApprovalAcknowledgedAt DEFAULT SYSUTCDATETIME(),
  CONSTRAINT PK_TravelApprovalAcknowledgement PRIMARY KEY(CompanyID,UserID,HistoryID)
 );
END;
