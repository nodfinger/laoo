SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @Menus TABLE (MenuCode nvarchar(10), ScreenType int, RouteName nvarchar(100), RoutePath nvarchar(200), Caption nvarchar(100), English nvarchar(100), SortOrder int);
INSERT @Menus VALUES
(N'82001', 1, N'paperlessFormDesigner', N'/company/paperless/form-designer', N'ออกแบบแบบฟอร์ม', N'Form designer', 10),
(N'82002', 4, N'paperlessDocumentEntry', N'/company/paperless/document-entry', N'กรอกเอกสาร', N'Document entry', 20),
(N'82003', 3, N'paperlessSubmissionRegister', N'/company/paperless/submission-register', N'ทะเบียนรายการที่กรอก', N'Submission register', 30);

IF EXISTS (SELECT 1 FROM dbo.TDADMenuGroup WHERE MenuGroupCode=N'82')
 OR EXISTS (SELECT 1 FROM dbo.TDADMainMenu m JOIN @Menus n ON m.MenuCode=n.MenuCode OR m.RoutePath=n.RoutePath OR m.RouteName=n.RouteName)
 OR EXISTS (SELECT 1 FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_PAPERLESS')
 OR EXISTS (SELECT 1 FROM dbo.TDADFeature WHERE FeatureCode=N'PAPERLESS')
 THROW 54820, 'Paperless catalog identifiers already in use.', 1;

INSERT dbo.TDADProject(ProjectCode,ProjectNameTH,ProjectNameEN,DescriptionText,ProjectType,SortOrder,IconName,IsExpandedDefault,IsActive)
VALUES(N'LAOO_PAPERLESS',N'ระบบเอกสาร Paperless',N'Paperless',N'Dynamic document forms',N'BUSINESS',820,N'description',0,1);
DECLARE @ProjectID bigint=SCOPE_IDENTITY();
INSERT dbo.TDADFeature(FeatureCode,FeatureName,FeatureDescription,IsActive,SortOrder)
VALUES(N'PAPERLESS',N'ระบบเอกสาร Paperless',N'Dynamic document forms',1,820);
INSERT dbo.TDADProjectPackage(ProjectID,PackageCode,PackageNameTH,PackageNameEN,TierCode,BillingCycle,Price,CurrencyCode,TrialDays,SortOrder,IsActive)
VALUES(@ProjectID,N'STANDARD',N'มาตรฐาน',N'Standard',N'STANDARD',N'MONTHLY',0,N'THB',0,10,1);
DECLARE @PackageID bigint=SCOPE_IDENTITY();
INSERT dbo.TDADProjectPackageFeature(PackageID,FeatureCode,IsEnabled) VALUES(@PackageID,N'PAPERLESS',1);
INSERT dbo.TDADMenuGroup(AudienceType,MenuGroupCode,MenuGroupName,IconName,SortOrder,IsExpandedDefault,IsActive)
VALUES(N'C',N'82',N'ระบบเอกสาร Paperless',N'description',820,0,1);
INSERT dbo.TDADProjectMenuGroup(ProjectID,MenuGroupCode,SortOrder,IsActive) VALUES(@ProjectID,N'82',1,1);
INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,FeatureCode,RunData,AllowPrint,AllowExport,AllowListDisplaySettings,AllowDataAccessSettings,RequiresApproval,AllowResponsibleOrgUnit,SendToNotificationSystem,AllowDivisionWorkView,AllowDepartmentWorkView)
SELECT MenuCode,N'82',Caption,ScreenType,RouteName,RoutePath,N'description',SortOrder,1,1,1,N'PAPERLESS',0,0,0,0,0,0,0,0,0,0 FROM @Menus;
INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive)
SELECT @ProjectID,MenuCode,N'82',SortOrder,0 FROM @Menus;
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive)
SELECT @ProjectID,m.MenuCode,m.Caption,m.English,a.Code,a.Caption,a.English,1
FROM @Menus m CROSS JOIN (VALUES (N'VIEW',N'ดูข้อมูล',N'View'),(N'CREATE',N'เพิ่ม',N'Create'),(N'EDIT',N'แก้ไข',N'Edit'),(N'DELETE',N'ลบ',N'Delete')) a(Code,Caption,English)
WHERE m.ScreenType IN (1,4) OR a.Code=N'VIEW';
