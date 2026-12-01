IF OBJECT_ID(N'dbo.TDSTCompanyNotificationMenu',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTCompanyNotificationMenu(
  CompanyID bigint NOT NULL,
  MenuCode nvarchar(50) NOT NULL,
  IsEnabled bit NOT NULL CONSTRAINT DF_CompanyNotificationMenu_Enabled DEFAULT 0,
  UpdatedBy bigint NOT NULL,
  UpdatedAt datetime2 NOT NULL CONSTRAINT DF_CompanyNotificationMenu_UpdatedAt DEFAULT SYSUTCDATETIME(),
  CONSTRAINT PK_CompanyNotificationMenu PRIMARY KEY(CompanyID,MenuCode)
 );
END;
