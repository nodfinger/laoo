IF OBJECT_ID(N'dbo.TDINWelcomeCard',N'U') IS NULL
    CREATE TABLE dbo.TDINWelcomeCard(CompanyID bigint NOT NULL, EmployeeID bigint NOT NULL, PhotoData varbinary(max) NULL, UpdateBy bigint NOT NULL, UpdateDate datetime2 NOT NULL CONSTRAINT DF_TDINWelcomeCard_UpdateDate DEFAULT SYSUTCDATETIME(), CONSTRAINT PK_TDINWelcomeCard PRIMARY KEY(CompanyID,EmployeeID));
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_INTRANET');
IF @project IS NULL THROW 51000, 'Intranet project not found', 1;
IF EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'43008' AND ISNULL(RouteName,N'')<>N'intranetWelcomeCards') THROW 51000, 'MenuCode 43008 already used', 1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'43008')
    INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,FeatureCode,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,CreateBy,ShowPermissionPoint,AllowListDisplaySettings,AllowResponsibleOrgUnit,SendToNotificationSystem,AllowDivisionWorkView,AllowDepartmentWorkView)
    VALUES(N'43008',N'43',N'การ์ดต้อนรับพนักงานใหม่',2,N'intranetWelcomeCards',N'/company/intranet-welcome-cards',N'INTRANET_SETTINGS',N'person_add',23,1,1,1,0,0,1,0,0,0,0);
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode=N'43008')
    INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive,CreateBy) VALUES(@project,N'43008',N'43',23,1,0);
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive,CreatedDate)
SELECT @project,N'43008',N'การ์ดต้อนรับพนักงานใหม่',N'Welcome cards',a.Code,a.Label,a.Code,1,SYSUTCDATETIME()
FROM (VALUES(N'VIEW',N'ดู'),(N'EDIT',N'แก้ไข')) a(Code,Label)
WHERE NOT EXISTS(SELECT 1 FROM dbo.TDADPermission p WHERE p.ProjectID=@project AND p.ScreenCode=N'43008' AND p.ActionCode=a.Code);
