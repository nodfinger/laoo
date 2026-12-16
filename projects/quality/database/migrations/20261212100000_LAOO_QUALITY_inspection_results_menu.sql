SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @Project bigint = (SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_QUALITY');
IF @Project IS NULL THROW 58804,N'LAOO_QUALITY not found',1;
IF EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'88003') THROW 58805,N'Menu 88003 already exists',1;

INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,FeatureCode,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,CreateDate,ShowPermissionPoint)
VALUES(N'88003',N'88',N'บันทึกผลการตรวจ',3,N'quality-inspection-results',N'/company/quality-inspection-results',N'QUALITY_88003',N'fact_check_outlined',30,1,1,1,SYSUTCDATETIME(),0);
INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive,CreateDate)
VALUES(@Project,N'88003',N'88',30,0,SYSUTCDATETIME());
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive,CreatedDate)
VALUES(@Project,N'88003',N'บันทึกผลการตรวจ',N'quality-inspection-results',N'VIEW',N'ดู',N'View',1,SYSUTCDATETIME());
INSERT dbo.TDADProjectPackageFeature(PackageID,FeatureCode,IsEnabled)
SELECT PackageID,N'QUALITY_88003',1 FROM dbo.TDADProjectPackage WHERE ProjectID=@Project;
