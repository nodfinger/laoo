IF OBJECT_ID(N'dbo.TDAPPurchaseResponsibility', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDAPPurchaseResponsibility (
   CompanyID bigint NOT NULL,
   OrgUnitID bigint NOT NULL,
   EmployeeID bigint NOT NULL,
   CreateBy bigint NOT NULL,
   CreateDate datetime2 NOT NULL CONSTRAINT DF_TDAPPurchaseResponsibility_CreateDate DEFAULT SYSUTCDATETIME(),
   CONSTRAINT PK_TDAPPurchaseResponsibility PRIMARY KEY (CompanyID, OrgUnitID, EmployeeID)
 );
END;
