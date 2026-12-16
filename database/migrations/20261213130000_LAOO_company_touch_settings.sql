SET NOCOUNT ON;
SET XACT_ABORT ON;
IF OBJECT_ID(N'dbo.TDSTCompanyTouchSetting', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTCompanyTouchSetting (
        CompanyID bigint NOT NULL PRIMARY KEY,
        TouchWidth int NOT NULL,
        FontIncrease int NOT NULL,
        TouchTheme varchar(5) NOT NULL,
        UpdateBy bigint NOT NULL,
        UpdateDate datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
        CONSTRAINT CK_CompanyTouchSetting_Width CHECK (TouchWidth BETWEEN 1 AND 10000),
        CONSTRAINT CK_CompanyTouchSetting_Font CHECK (FontIncrease IN (10,20,30,40,50)),
        CONSTRAINT CK_CompanyTouchSetting_Theme CHECK (TouchTheme IN ('light','dark'))
    );
END;
IF OBJECT_ID(N'dbo.TDQualitySetting', N'U') IS NOT NULL
    EXEC(N'INSERT dbo.TDSTCompanyTouchSetting (CompanyID,TouchWidth,FontIncrease,TouchTheme,UpdateBy,UpdateDate)
           SELECT q.CompanyID,q.TouchWidth,q.FontIncrease,q.TouchTheme,q.UpdateBy,q.UpdateDate
           FROM dbo.TDQualitySetting q
           WHERE NOT EXISTS (SELECT 1 FROM dbo.TDSTCompanyTouchSetting c WHERE c.CompanyID=q.CompanyID)');
UPDATE dbo.TDADMainMenu SET IsVisible=0 WHERE MenuCode=N'88001';
