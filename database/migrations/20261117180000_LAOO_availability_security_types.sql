SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_MY' AND IsActive=1);
IF @project IS NULL OR NOT EXISTS(SELECT 1 FROM dbo.TDADMenuGroup WHERE MenuGroupCode=N'65' AND IsActive=1) THROW 54401,N'IT menu group unavailable',1;
IF EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'65003' AND (ISNULL(RouteName,N'')<>N'availabilitySecurityTypes' OR ScreenType<>1)) THROW 54402,N'Menu code 65003 already in use',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'65003')
 INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,FeatureCode,RunData,AllowPrint,AllowExport,AllowListDisplaySettings,AllowDataAccessSettings,RequiresApproval,AllowResponsibleOrgUnit,SendToNotificationSystem,AllowDivisionWorkView,AllowDepartmentWorkView,CreateDate)
 VALUES(N'65003',N'65',N'ประเภท Availability & Security',1,N'availabilitySecurityTypes',N'/company/my-system/availability-security-types',N'category',30,1,1,1,N'MY_SYSTEM',0,0,0,0,0,0,1,0,0,0,SYSUTCDATETIME());
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode=N'65003')
 INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive) VALUES(@project,N'65003',N'65',30,1);
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive)
SELECT @project,N'65003',N'ประเภท Availability & Security',N'Availability & Security types',a.Code,a.NameTH,a.NameEN,1
FROM (VALUES(N'VIEW',N'ดูข้อมูล',N'View'),(N'CREATE',N'เพิ่ม',N'Create'),(N'EDIT',N'แก้ไข',N'Edit'),(N'DELETE',N'ลบ',N'Delete')) a(Code,NameTH,NameEN)
WHERE NOT EXISTS(SELECT 1 FROM dbo.TDADPermission p WHERE p.ProjectID=@project AND p.ScreenCode=N'65003' AND p.ActionCode=a.Code);
IF OBJECT_ID(N'dbo.TDSTAvailabilitySecurityType',N'U') IS NULL
 CREATE TABLE dbo.TDSTAvailabilitySecurityType(
  Id bigint IDENTITY(1,1) NOT NULL PRIMARY KEY, CompanyID bigint NOT NULL,
  GroupCode nvarchar(20) NOT NULL CHECK(GroupCode IN(N'NETWORK',N'SYSTEM',N'SECURITY')),
  Name nvarchar(200) NOT NULL, Severity tinyint NOT NULL CHECK(Severity BETWEEN 0 AND 2),
  StandardMinutes int NOT NULL CHECK(StandardMinutes>=1), ResponsibleDivisionID bigint NOT NULL,
  CreateBy bigint NOT NULL, CreateDate datetime2 NOT NULL DEFAULT SYSUTCDATETIME(), UpdateBy bigint NULL, UpdateDate datetime2 NULL,
  CONSTRAINT UQ_AvailabilitySecurityType UNIQUE(CompanyID,GroupCode,Name)
 );
COMMIT;
