SET XACT_ABORT ON;
IF OBJECT_ID(N'dbo.TDADSeniorSupervisorTree', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDADSeniorSupervisorTree(
  CompanyID bigint NOT NULL,
  EmployeeID bigint NOT NULL,
  SupervisorEmployeeID bigint NOT NULL,
  UpdatedBy bigint NOT NULL,
  UpdatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
  CONSTRAINT PK_SeniorSupervisorTree PRIMARY KEY (CompanyID,EmployeeID),
  CONSTRAINT CK_SeniorSupervisorTree_NoSelf CHECK (EmployeeID<>SupervisorEmployeeID)
 );
END;
