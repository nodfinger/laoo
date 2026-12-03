SET NOCOUNT ON;
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode='LAOO_PURCHASING' AND IsActive=1);
IF @project IS NULL THROW 54601,'Missing purchasing project',1;
IF EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode='69005' AND (RouteName<>'mySystemPurchasePerformance' OR ScreenType<>3))
 THROW 54602,'Menu code 69005 is already in use',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode='69005')
 INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,FeatureCode,AllowPrint,AllowExport,AllowListDisplaySettings,AllowDataAccessSettings,RequiresApproval,CreateDate,SendToNotificationSystem,AllowResponsibleOrgUnit)
 VALUES('69005','69',N'สรุปผลการทำงานจัดซื้อ',3,'mySystemPurchasePerformance','/company/my-system/purchase-performance','bar_chart',50,1,1,1,'PURCHASING',0,0,1,0,0,SYSUTCDATETIME(),0,0);
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode='69005')
 INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive) VALUES(@project,'69005','69',50,1);
IF NOT EXISTS(SELECT 1 FROM dbo.TDADPermission WHERE ProjectID=@project AND ScreenCode='69005' AND ActionCode='VIEW')
 INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive) VALUES(@project,'69005',N'สรุปผลการทำงานจัดซื้อ','Purchasing performance','VIEW',N'ดูข้อมูล','View',1);
