SET NOCOUNT ON;
SET XACT_ABORT ON;
IF OBJECT_ID(N'dbo.TDQualitySetting',N'U') IS NULL
CREATE TABLE dbo.TDQualitySetting (
    CompanyID bigint NOT NULL PRIMARY KEY,
    TouchWidth int NOT NULL,
    FontIncrease int NOT NULL,
    TouchTheme varchar(5) NOT NULL,
    UpdateBy bigint NOT NULL,
    UpdateDate datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT CK_QualitySetting_Width CHECK (TouchWidth BETWEEN 1 AND 10000),
    CONSTRAINT CK_QualitySetting_Font CHECK (FontIncrease IN (10,20,30,40,50)),
    CONSTRAINT CK_QualitySetting_Theme CHECK (TouchTheme IN ('light','dark'))
);
UPDATE dbo.TDADMainMenu SET ScreenType=2 WHERE MenuCode=N'88001';
IF NOT EXISTS (SELECT 1 FROM dbo.TDADPermission P JOIN dbo.TDADProject J ON J.ProjectID=P.ProjectID WHERE J.ProjectCode=N'LAOO_QUALITY' AND P.ScreenCode=N'88001' AND P.ActionCode=N'EDIT')
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive,CreatedDate)
SELECT ProjectID,N'88001',N'กำหนดค่าระบบ',N'quality-system-settings',N'EDIT',N'แก้ไข',N'Edit',1,SYSUTCDATETIME()
FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_QUALITY';
