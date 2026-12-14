SET XACT_ABORT ON;
DECLARE @project bigint = (SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_PAPERLESS');
IF @project IS NULL OR NOT EXISTS(SELECT 1 FROM dbo.TDADProjectMenuGroup WHERE ProjectID=@project AND MenuGroupCode=N'82')
    THROW 54824, 'Paperless bootstrap is required.', 1;

IF EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE (MenuCode=N'82004' AND MenuGroupCode<>N'82') OR
    (MenuCode<>N'82004' AND (RouteName=N'paperlessSystemSettings' OR RoutePath=N'/company/paperless/system-settings')))
    THROW 54825, 'Paperless settings identifiers already in use.', 1;

IF EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'82004')
 UPDATE dbo.TDADMainMenu SET MenuName=N'กำหนดค่าระบบ', ScreenType=2, RouteName=N'paperlessSystemSettings', RoutePath=N'/company/paperless/system-settings', SortOrder=1, IsVisible=1, IsActive=1, FeatureCode=N'PAPERLESS', AllowPrint=0, AllowExport=0, RequiresApproval=0 WHERE MenuCode=N'82004';
ELSE
INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,FeatureCode,RunData,AllowPrint,AllowExport,AllowListDisplaySettings,AllowDataAccessSettings,RequiresApproval,AllowResponsibleOrgUnit,SendToNotificationSystem,AllowDivisionWorkView,AllowDepartmentWorkView)
VALUES(N'82004',N'82',N'กำหนดค่าระบบ',2,N'paperlessSystemSettings',N'/company/paperless/system-settings',N'settings',1,1,1,1,N'PAPERLESS',0,0,0,0,0,0,0,0,0,0);
IF EXISTS(SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode=N'82004')
 UPDATE dbo.TDADProjectMenu SET MenuGroupCode=N'82',SortOrder=1,IsActive=1 WHERE ProjectID=@project AND MenuCode=N'82004';
ELSE
INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive)
VALUES(@project,N'82004',N'82',1,1);
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive)
SELECT @project,N'82004',N'กำหนดค่าระบบ',N'System settings',a.code,a.th,a.en,1
FROM (VALUES(N'VIEW',N'ดูข้อมูล',N'View'),(N'EDIT',N'แก้ไข',N'Edit')) a(code,th,en)
WHERE NOT EXISTS(SELECT 1 FROM dbo.TDADPermission p WHERE p.ProjectID=@project AND p.ScreenCode=N'82004' AND p.ActionCode=a.code);
UPDATE dbo.TDADPermission SET IsActive=1 WHERE ProjectID=@project AND ScreenCode=N'82004' AND ActionCode IN(N'VIEW',N'EDIT') AND IsActive=0;
