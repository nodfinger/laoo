SET XACT_ABORT ON;
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_NOTIFICATION' AND IsActive=1);
IF @project IS NULL THROW 54501,N'Notification project unavailable',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'10012' AND RouteName=N'companyNotificationSettings' AND IsActive=1)
 THROW 54502,N'Notification settings menu unavailable',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMenuGroup WHERE MenuGroupCode=N'10' AND IsActive=1)
 THROW 54503,N'Notification menu group unavailable',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectMenuGroup WHERE ProjectID=@project AND MenuGroupCode=N'10')
 INSERT dbo.TDADProjectMenuGroup(ProjectID,MenuGroupCode,SortOrder,IsActive) VALUES(@project,N'10',1,1);
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode=N'10012')
 INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive) VALUES(@project,N'10012',N'10',120,1);
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive)
SELECT @project,N'10012',N'กำหนดแจ้งเตือน',N'Notification settings',A.Code,A.NameTH,A.NameEN,1
FROM (VALUES(N'VIEW',N'ดูข้อมูล',N'View'),(N'EDIT',N'แก้ไข',N'Edit')) A(Code,NameTH,NameEN)
WHERE NOT EXISTS(SELECT 1 FROM dbo.TDADPermission P WHERE P.ProjectID=@project AND P.ScreenCode=N'10012' AND P.ActionCode=A.Code);
