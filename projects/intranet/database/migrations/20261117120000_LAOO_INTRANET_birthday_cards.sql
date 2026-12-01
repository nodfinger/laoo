IF OBJECT_ID(N'dbo.TDINBirthdayCard',N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDINBirthdayCard(
        CompanyID bigint NOT NULL,
        EmployeeID bigint NOT NULL,
        BirthDay tinyint NULL,
        BirthMonth tinyint NULL,
        PhotoData varbinary(max) NULL,
        UpdateBy bigint NOT NULL,
        UpdateDate datetime2 NOT NULL CONSTRAINT DF_TDINBirthdayCard_UpdateDate DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_TDINBirthdayCard PRIMARY KEY(CompanyID,EmployeeID),
        CONSTRAINT CK_TDINBirthdayCard_Date CHECK((BirthDay IS NULL AND BirthMonth IS NULL) OR (BirthDay BETWEEN 1 AND 31 AND BirthMonth BETWEEN 1 AND 12))
    );
END;
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_INTRANET');
IF @project IS NULL THROW 51000, 'Intranet project not found', 1;
IF EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'43007' AND RouteName<>N'intranetBirthdayCards')
    THROW 51000, 'MenuCode 43007 already used', 1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'43007')
    INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,FeatureCode,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,CreateBy,ShowPermissionPoint,AllowListDisplaySettings,AllowResponsibleOrgUnit,SendToNotificationSystem,AllowDivisionWorkView,AllowDepartmentWorkView)
    VALUES(N'43007',N'43',N'การ์ดอวยพรวันเกิด',3,N'intranetBirthdayCards',N'/company/intranet-birthday-cards',N'INTRANET_SETTINGS',N'cake',22,1,1,1,0,0,1,0,0,0,0);
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode=N'43007')
    INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive,CreateBy) VALUES(@project,N'43007',N'43',22,1,0);
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive,CreatedDate)
SELECT @project,N'43007',N'การ์ดอวยพรวันเกิด',N'Birthday cards',a.Code,a.Label,a.Code,1,SYSUTCDATETIME()
FROM (VALUES(N'VIEW',N'ดู'),(N'EDIT',N'แก้ไข')) a(Code,Label)
WHERE NOT EXISTS(SELECT 1 FROM dbo.TDADPermission p WHERE p.ProjectID=@project AND p.ScreenCode=N'43007' AND p.ActionCode=a.Code);
