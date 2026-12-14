SET XACT_ABORT ON;
DECLARE @projectID bigint = (SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_PAPERLESS');
IF @projectID IS NULL THROW 54822, 'Paperless project not found.', 1;
IF EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'82004' AND (RouteName<>N'paperlessSystemSettings' OR ScreenType<>2))
 THROW 54823, 'Menu 82004 has an incompatible existing definition.', 1;
IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'82004')
 INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,FeatureCode,RunData,AllowPrint,AllowExport,AllowListDisplaySettings,AllowDataAccessSettings,RequiresApproval,AllowResponsibleOrgUnit,SendToNotificationSystem,AllowDivisionWorkView,AllowDepartmentWorkView)
 VALUES(N'82004',N'82',N'กำหนดค่าระบบ',2,N'paperlessSystemSettings',N'/company/paperless/system-settings',N'settings',1,1,1,1,N'PAPERLESS',0,0,0,0,0,0,0,0,0,0);
IF NOT EXISTS (SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@projectID AND MenuCode=N'82004')
 INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive) VALUES(@projectID,N'82004',N'82',1,0);
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive)
SELECT @projectID,N'82004',N'กำหนดค่าระบบ',N'System settings',a.Code,a.Caption,a.English,1
FROM (VALUES (N'VIEW',N'ดูข้อมูล',N'View'),(N'EDIT',N'แก้ไข',N'Edit')) a(Code,Caption,English)
WHERE NOT EXISTS (SELECT 1 FROM dbo.TDADPermission p WHERE p.ProjectID=@projectID AND p.ScreenCode=N'82004' AND p.ActionCode=a.Code);
