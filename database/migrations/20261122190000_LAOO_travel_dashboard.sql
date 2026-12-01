SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_MY' AND IsActive=1);
IF @project IS NULL OR NOT EXISTS(SELECT 1 FROM dbo.TDADMenuGroup WHERE MenuGroupCode=N'67')
 THROW 54030,N'Travel project or menu group not found.',1;
IF EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'67003' AND (RouteName<>N'travelDashboard' OR ScreenType<>3))
 THROW 54031,N'Travel dashboard menu code already in use.',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'67003')
 INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,FeatureCode,RunData,CreateDate)
 VALUES(N'67003',N'67',N'Dashboard เบิกค่าเดินทาง',3,N'travelDashboard',N'/company/my-system/travel-dashboard',N'dashboard',30,1,1,1,N'MY_SYSTEM',0,SYSUTCDATETIME());
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode=N'67003')
 INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive)
 VALUES(@project,N'67003',N'67',30,1);
IF NOT EXISTS(SELECT 1 FROM dbo.TDADPermission WHERE ProjectID=@project AND ScreenCode=N'67003' AND ActionCode=N'VIEW')
 INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive)
 VALUES(@project,N'67003',N'Dashboard เบิกค่าเดินทาง',N'Travel dashboard',N'VIEW',N'ดูข้อมูล',N'View',1);
COMMIT;
