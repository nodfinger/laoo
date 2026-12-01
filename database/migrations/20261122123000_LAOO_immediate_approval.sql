SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF OBJECT_ID(N'dbo.TDSTApprovalImmediatePattern',N'U') IS NULL
 CREATE TABLE dbo.TDSTApprovalImmediatePattern(
   CompanyID bigint NOT NULL,
   PatternCode nvarchar(50) NOT NULL,
   UpdatedBy bigint NOT NULL,
   UpdatedAt datetime2 NOT NULL CONSTRAINT DF_ApprovalImmediatePattern_UpdatedAt DEFAULT SYSUTCDATETIME(),
   CONSTRAINT PK_ApprovalImmediatePattern PRIMARY KEY(CompanyID,PatternCode)
 );
IF OBJECT_ID(N'dbo.TDSTApprovalImmediateEmployee',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTApprovalImmediateEmployee(
   CompanyID bigint NOT NULL,
   PatternCode nvarchar(50) NOT NULL,
   EmployeeID bigint NOT NULL,
   UpdatedBy bigint NOT NULL,
   UpdatedAt datetime2 NOT NULL CONSTRAINT DF_ApprovalImmediateEmployee_UpdatedAt DEFAULT SYSUTCDATETIME(),
   CONSTRAINT PK_ApprovalImmediateEmployee PRIMARY KEY(CompanyID,PatternCode,EmployeeID)
 );
END;
COMMIT;
