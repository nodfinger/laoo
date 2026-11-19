SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF COL_LENGTH(N'dbo.TDSTCompanySetupSystemIntranet',N'BirthdayCardDisplayMode') IS NULL
 ALTER TABLE dbo.TDSTCompanySetupSystemIntranet ADD BirthdayCardDisplayMode nvarchar(10) NOT NULL CONSTRAINT DF_Intranet_BirthdayCardDisplayMode DEFAULT N'AUTO';
IF COL_LENGTH(N'dbo.TDSTCompanySetupSystemIntranet',N'WelcomeCardDisplayMode') IS NULL
 ALTER TABLE dbo.TDSTCompanySetupSystemIntranet ADD WelcomeCardDisplayMode nvarchar(10) NOT NULL CONSTRAINT DF_Intranet_WelcomeCardDisplayMode DEFAULT N'AUTO';
COMMIT;
