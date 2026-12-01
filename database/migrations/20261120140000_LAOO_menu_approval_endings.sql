IF OBJECT_ID(N'dbo.TDSTMenuApprovalEnding',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTMenuApprovalEnding (
  CompanyID bigint NOT NULL, MenuCode nvarchar(20) NOT NULL,
  FirstLine varchar(12) NOT NULL, SecondLine varchar(12) NOT NULL,
  UpdateBy bigint NOT NULL, UpdateDate datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
  CONSTRAINT PK_MenuApprovalEnding PRIMARY KEY (CompanyID,MenuCode),
  CONSTRAINT CK_MenuApprovalEnding_Order CHECK (FirstLine IN ('ENDING','POSITION') AND SecondLine IN ('ENDING','POSITION') AND FirstLine<>SecondLine)
 );
END;
IF OBJECT_ID(N'dbo.TDSTMenuApprovalEndingStep',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTMenuApprovalEndingStep (
  CompanyID bigint NOT NULL, MenuCode nvarchar(20) NOT NULL, StepNo int NOT NULL, Ending nvarchar(200) NOT NULL,
  CONSTRAINT PK_MenuApprovalEndingStep PRIMARY KEY (CompanyID,MenuCode,StepNo),
  CONSTRAINT FK_MenuApprovalEndingStep_Header FOREIGN KEY (CompanyID,MenuCode) REFERENCES dbo.TDSTMenuApprovalEnding(CompanyID,MenuCode),
  CONSTRAINT CK_MenuApprovalEndingStep_No CHECK (StepNo BETWEEN 1 AND 100)
 );
END;
