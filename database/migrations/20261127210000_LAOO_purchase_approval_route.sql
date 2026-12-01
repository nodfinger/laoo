SET XACT_ABORT ON;
IF OBJECT_ID(N'dbo.TDSTPurchaseApprovalCandidate', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTPurchaseApprovalCandidate (
  CompanyID bigint NOT NULL, RequestID bigint NOT NULL, StepNo int NOT NULL,
  PositionCode nvarchar(50) NOT NULL, EmployeeID bigint NOT NULL,
  ConditionCode varchar(3) NOT NULL, Decision varchar(12) NULL,
  DecisionBy bigint NULL, DecidedAt datetime2 NULL, Reason nvarchar(500) NULL,
  CONSTRAINT PK_PurchaseApprovalCandidate PRIMARY KEY(CompanyID,RequestID,StepNo,PositionCode,EmployeeID),
  CONSTRAINT CK_PurchaseApprovalCandidate_Condition CHECK(ConditionCode IN ('ANY','ALL'))
 );
 CREATE INDEX IX_PurchaseApprovalCandidate_Inbox ON dbo.TDSTPurchaseApprovalCandidate(CompanyID,EmployeeID,RequestID,StepNo);
END;
IF OBJECT_ID(N'dbo.TDSTPurchaseApprovalReturn', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTPurchaseApprovalReturn (
  CompanyID bigint NOT NULL, RequestID bigint NOT NULL, StepNo int NOT NULL,
  RestartMode varchar(10) NOT NULL, IsEditing bit NOT NULL DEFAULT 0,
  CONSTRAINT PK_PurchaseApprovalReturn PRIMARY KEY(CompanyID,RequestID),
  CONSTRAINT CK_PurchaseApprovalReturn_Mode CHECK(RestartMode IN ('RESTART','CONTINUE'))
 );
END;
IF OBJECT_ID(N'dbo.TDSTPurchaseApprovalHold', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTPurchaseApprovalHold (
  CompanyID bigint NOT NULL, RequestID bigint NOT NULL, PreviousStatus nvarchar(30) NOT NULL,
  CONSTRAINT PK_PurchaseApprovalHold PRIMARY KEY(CompanyID,RequestID),
  CONSTRAINT CK_PurchaseApprovalHold_Status CHECK(PreviousStatus IN (N'DRAFT',N'RETURNED',N'SUBMITTED'))
 );
END;
IF OBJECT_ID(N'dbo.TDSTPurchaseApprovalRouteArchive', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTPurchaseApprovalRouteArchive (
  ArchiveID bigint IDENTITY PRIMARY KEY, CompanyID bigint NOT NULL, RequestID bigint NOT NULL,
  StepsJson nvarchar(max) NOT NULL, SpecialDefinitionJson nvarchar(max) NULL, SegmentIndex int NULL, ArchivedBy bigint NOT NULL,
  ArchivedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
  CONSTRAINT CK_PurchaseApprovalRouteArchive_Json CHECK(ISJSON(StepsJson)=1 AND (SpecialDefinitionJson IS NULL OR ISJSON(SpecialDefinitionJson)=1))
 );
 CREATE INDEX IX_PurchaseApprovalRouteArchive_Document ON dbo.TDSTPurchaseApprovalRouteArchive(CompanyID,RequestID,ArchiveID);
END;
IF OBJECT_ID(N'dbo.TDSTPurchaseApprovalHistory', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTPurchaseApprovalHistory (
  HistoryID bigint IDENTITY PRIMARY KEY, CompanyID bigint NOT NULL, RequestID bigint NOT NULL,
  EventCode varchar(20) NOT NULL, StepNo int NULL, ActorUserID bigint NOT NULL,
  EmployeeID bigint NULL, PositionCode nvarchar(50) NULL, Reason nvarchar(500) NULL,
  CreatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME()
 );
END;
