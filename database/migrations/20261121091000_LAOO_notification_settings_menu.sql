SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO' AND IsActive=1);
IF @project IS NULL THROW 54401,N'Core project unavailable',1;
IF EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'10012' AND ISNULL(RouteName,N'')<>N'companyNotificationSettings')
 THROW 54402,N'Menu code 10012 already in use',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'10012')
 INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,RunData,AllowPrint,AllowExport,AllowListDisplaySettings,AllowDataAccessSettings,RequiresApproval,AllowResponsibleOrgUnit,SendToNotificationSystem,AllowDivisionWorkView,AllowDepartmentWorkView,CreateDate)
 VALUES(N'10012',N'10',N'กำหนดแจ้งเตือน',1,N'companyNotificationSettings',N'/company/notification-settings',N'notifications',120,1,1,1,0,0,0,0,0,0,0,0,0,0,SYSUTCDATETIME());
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode=N'10012')
 INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive) VALUES(@project,N'10012',N'10',120,1);
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive)
SELECT @project,N'10012',N'กำหนดแจ้งเตือน',N'Notification settings',A.Code,A.NameTH,A.NameEN,1
FROM (VALUES(N'VIEW',N'ดูข้อมูล',N'View'),(N'EDIT',N'แก้ไข',N'Edit')) A(Code,NameTH,NameEN)
WHERE NOT EXISTS(SELECT 1 FROM dbo.TDADPermission P WHERE P.ProjectID=@project AND P.ScreenCode=N'10012' AND P.ActionCode=A.Code);
COMMIT;
