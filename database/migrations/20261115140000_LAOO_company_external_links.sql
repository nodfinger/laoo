-- Company-owned URLs. MenuCode is allocated from the external-menu range and
-- remains unique across companies because the central menu registry is global.
IF OBJECT_ID(N'dbo.TDSTCompanyExternalLink', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTCompanyExternalLink
    (
        ExternalLinkID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        CompanyID bigint NOT NULL,
        MenuCode char(5) NOT NULL,
        Url nvarchar(2048) NOT NULL,
        IsActive bit NOT NULL CONSTRAINT DF_CompanyExternalLink_IsActive DEFAULT(1),
        CreateDate datetime2 NOT NULL CONSTRAINT DF_CompanyExternalLink_CreateDate DEFAULT(SYSUTCDATETIME()),
        CreateBy bigint NOT NULL,
        UpdateDate datetime2 NULL,
        UpdateBy bigint NULL,
        CONSTRAINT UQ_CompanyExternalLink_MenuCode UNIQUE(MenuCode),
        CONSTRAINT FK_CompanyExternalLink_Menu FOREIGN KEY(MenuCode) REFERENCES dbo.TDADMainMenu(MenuCode)
    );
    CREATE INDEX IX_CompanyExternalLink_Company ON dbo.TDSTCompanyExternalLink(CompanyID, IsActive);
END;

-- The management screen remains inactive until its UI and navigation are ready.
IF EXISTS (SELECT 1 FROM dbo.TDADMenuGroup WHERE MenuGroupCode='71' AND MenuGroupName<>N'ระบบภายนอก')
    THROW 54001, N'External menu group code already exists.', 1;
IF EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode='71001' AND ISNULL(RouteName,N'')<>N'companyExternalLinks')
    THROW 54002, N'External link management menu code already exists.', 1;
DECLARE @projectId bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_MY' AND IsActive=1);
IF @projectId IS NULL THROW 54003, N'My System project not found.', 1;
IF NOT EXISTS (SELECT 1 FROM dbo.TDADMenuGroup WHERE MenuGroupCode='71')
    INSERT dbo.TDADMenuGroup(MenuGroupCode,MenuGroupName,AudienceType,SortOrder,IsExpandedDefault,IsActive)
    VALUES('71',N'ระบบภายนอก',N'C',6,0,0);
IF NOT EXISTS (SELECT 1 FROM dbo.TDADProjectMenuGroup WHERE ProjectID=@projectId AND MenuGroupCode='71')
    INSERT dbo.TDADProjectMenuGroup(ProjectID,MenuGroupCode,SortOrder,IsActive) VALUES(@projectId,'71',6,0);
IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode='71001')
    INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,SortOrder,IsVisible,IsFavoriteAllowed,IsActive)
    VALUES('71001','71',N'กำหนดระบบภายนอก',1,N'companyExternalLinks',N'/company/my-system/external-links',1,0,0,0);
IF NOT EXISTS (SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@projectId AND MenuCode='71001')
    INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive) VALUES(@projectId,'71001','71',1,0);
