SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_MY' AND IsActive=1);
IF @project IS NULL OR NOT EXISTS(SELECT 1 FROM dbo.TDADMenuGroup WHERE MenuGroupCode=N'65' AND IsActive=1) THROW 54430,N'IT menu group unavailable',1;
IF OBJECT_ID(N'dbo.TDSTAvailabilitySecurityType',N'U') IS NULL THROW 54431,N'Availability type table unavailable',1;
IF EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'65004' AND (ISNULL(RouteName,N'')<>N'availabilitySecurity' OR ScreenType<>1)) THROW 54432,N'Menu 65004 already in use',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'65004')
 INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,FeatureCode,RunData,AllowPrint,AllowExport,AllowListDisplaySettings,AllowDataAccessSettings,RequiresApproval,AllowResponsibleOrgUnit,SendToNotificationSystem,AllowDivisionWorkView,AllowDepartmentWorkView,CreateDate)
 VALUES(N'65004',N'65',N'Availability & Security',1,N'availabilitySecurity',N'/company/my-system/availability-security',N'assignment',40,1,1,1,N'MY_SYSTEM',0,0,0,1,0,0,0,0,0,0,SYSUTCDATETIME());
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode=N'65004')
 INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive) VALUES(@project,N'65004',N'65',40,1);
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive)
SELECT @project,N'65004',N'Availability & Security',N'Availability & Security',a.Code,a.NameTH,a.NameEN,1
FROM (VALUES(N'VIEW',N'ดูข้อมูล',N'View'),(N'CREATE',N'เพิ่ม',N'Create'),(N'EDIT',N'แก้ไข',N'Edit'),(N'DELETE',N'ลบ',N'Delete')) a(Code,NameTH,NameEN)
WHERE NOT EXISTS(SELECT 1 FROM dbo.TDADPermission p WHERE p.ProjectID=@project AND p.ScreenCode=N'65004' AND p.ActionCode=a.Code);
IF OBJECT_ID(N'dbo.TDSTAvailabilitySecurityRecord',N'U') IS NULL
 CREATE TABLE dbo.TDSTAvailabilitySecurityRecord(
  Id bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,CompanyID bigint NOT NULL,TypeID bigint NOT NULL,
  Status tinyint NOT NULL DEFAULT 0 CHECK(Status BETWEEN 0 AND 3),StartAt datetime2 NOT NULL,EndAt datetime2 NULL,
  ReporterEmployeeID bigint NOT NULL,Details nvarchar(2000) NOT NULL,Note nvarchar(2000) NULL,CloseNote nvarchar(2000) NULL,
  CreateBy bigint NOT NULL,CreateDate datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),UpdateBy bigint NULL,UpdateDate datetime2 NULL,
  CONSTRAINT FK_AvailabilityRecord_Type FOREIGN KEY(TypeID) REFERENCES dbo.TDSTAvailabilitySecurityType(Id),
  CONSTRAINT CK_AvailabilityRecord_End CHECK(EndAt IS NULL OR EndAt>=StartAt),
  CONSTRAINT CK_AvailabilityRecord_Completed CHECK(Status<>2 OR EndAt IS NOT NULL)
 );
COMMIT;
