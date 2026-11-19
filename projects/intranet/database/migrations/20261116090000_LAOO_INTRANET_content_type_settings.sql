IF COL_LENGTH(N'dbo.TDSTCompanySetupSystemIntranet', N'ContentTypeSettingsJson') IS NULL
BEGIN
    ALTER TABLE dbo.TDSTCompanySetupSystemIntranet ADD ContentTypeSettingsJson nvarchar(max) NULL;
END;
