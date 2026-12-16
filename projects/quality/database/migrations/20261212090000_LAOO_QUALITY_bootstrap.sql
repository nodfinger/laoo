SET NOCOUNT ON;
SET XACT_ABORT ON;
IF EXISTS (SELECT 1 FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_QUALITY') THROW 58801,N'LAOO_QUALITY already exists',1;
IF EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode IN (N'88001',N'88002')) THROW 58802,N'Quality menu code conflict',1;
IF EXISTS (SELECT 1 FROM dbo.TDADMenuGroup WHERE MenuGroupCode=N'88') THROW 58803,N'Quality menu group conflict',1;

INSERT dbo.TDADProject(ProjectCode,ProjectNameTH,ProjectNameEN,DescriptionText,IsActive,CreateDate,ProjectType,SortOrder,IconName,IsExpandedDefault)
VALUES(N'LAOO_QUALITY',N'ระบบตรวจสอบคุณภาพ',N'Quality Inspection',N'ระบบตรวจสอบคุณภาพ',1,SYSUTCDATETIME(),N'BUSINESS',880,N'fact_check_outlined',0);
DECLARE @Project bigint=SCOPE_IDENTITY();
INSERT dbo.TDADMenuGroup(AudienceType,MenuGroupCode,MenuGroupName,IconName,SortOrder,IsExpandedDefault,IsActive,CreateDate,ShowPermissionPoint,OpenOption)
VALUES(N'C',N'88',N'ระบบตรวจสอบคุณภาพ',N'fact_check_outlined',880,0,1,SYSUTCDATETIME(),0,0);
DECLARE @Menus TABLE(Code char(5), Name nvarchar(150), Route nvarchar(150), SortOrder int);
INSERT @Menus VALUES
(N'88001',N'กำหนดค่าระบบ',N'quality-system-settings',10),
(N'88002',N'การใช้แบบฟอร์ม',N'quality-form-usage',20);
INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,FeatureCode,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,CreateDate,ShowPermissionPoint)
SELECT Code,N'88',Name,3,Route,N'/company/'+Route,N'QUALITY_'+Code,N'fact_check_outlined',SortOrder,1,1,1,SYSUTCDATETIME(),0 FROM @Menus;
INSERT dbo.TDADProjectMenuGroup(ProjectID,MenuGroupCode,SortOrder,IsActive,CreateDate) VALUES(@Project,N'88',1,1,SYSUTCDATETIME());
INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive,CreateDate)
SELECT @Project,Code,N'88',SortOrder,0,SYSUTCDATETIME() FROM @Menus;
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive,CreatedDate)
SELECT @Project,Code,Name,Route,N'VIEW',N'ดู',N'View',1,SYSUTCDATETIME() FROM @Menus;
INSERT dbo.TDADProjectPackage(ProjectID,PackageCode,PackageNameTH,TierCode,BillingCycle,SortOrder,IsActive)
VALUES(@Project,N'STANDARD',N'มาตรฐาน',N'STANDARD',N'MONTHLY',10,1);
INSERT dbo.TDADProjectPackageFeature(PackageID,FeatureCode,IsEnabled)
SELECT PK.PackageID,N'QUALITY_'+M.Code,1 FROM dbo.TDADProjectPackage PK CROSS JOIN @Menus M WHERE PK.ProjectID=@Project;
