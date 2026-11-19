SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF OBJECT_ID(N'dbo.TDSTCompanySetupSystemIntranet',N'U') IS NULL THROW 54510,N'Intranet settings not found',1;
IF COL_LENGTH(N'dbo.TDSTCompanySetupSystemIntranet',N'GreetingPhotoWidthPercent') IS NULL
 ALTER TABLE dbo.TDSTCompanySetupSystemIntranet ADD GreetingPhotoWidthPercent int NOT NULL CONSTRAINT DF_Intranet_GreetingPhotoWidth DEFAULT 22;
IF COL_LENGTH(N'dbo.TDSTCompanySetupSystemIntranet',N'GreetingPhotoHeightPercent') IS NULL
 ALTER TABLE dbo.TDSTCompanySetupSystemIntranet ADD GreetingPhotoHeightPercent int NOT NULL CONSTRAINT DF_Intranet_GreetingPhotoHeight DEFAULT 55;
COMMIT;
