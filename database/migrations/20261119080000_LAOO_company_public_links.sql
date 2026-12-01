IF COL_LENGTH(N'dbo.TDSTCompanySetUp', N'WebsiteUrl') IS NULL
    ALTER TABLE dbo.TDSTCompanySetUp ADD WebsiteUrl nvarchar(500) NULL;
IF COL_LENGTH(N'dbo.TDSTCompanySetUp', N'FacebookUrl') IS NULL
    ALTER TABLE dbo.TDSTCompanySetUp ADD FacebookUrl nvarchar(500) NULL;
IF COL_LENGTH(N'dbo.TDSTCompanySetUp', N'YoutubeUrl') IS NULL
    ALTER TABLE dbo.TDSTCompanySetUp ADD YoutubeUrl nvarchar(500) NULL;
