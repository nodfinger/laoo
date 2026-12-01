SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO' AND IsActive=1);
IF @project IS NULL THROW 54601,N'Active core project is required.',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMenuGroup WHERE MenuGroupCode=N'10' AND IsActive=1) THROW 54602,N'Menu group unavailable.',1;
IF EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'10013' AND ISNULL(RouteName,N'')<>N'companyExternalServices') THROW 54603,N'Menu code already in use.',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'10013')
 INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,CreateDate)
 VALUES(N'10013',N'10',N'บริการภายนอก',1,N'companyExternalServices',N'/company/external-services',N'link',130,1,1,1,SYSUTCDATETIME());
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode=N'10013')
 INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive) VALUES(@project,N'10013',N'10',130,1);
INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive)
SELECT @project,N'10013',N'บริการภายนอก',N'External services',A.Code,A.NameTH,A.NameEN,1
FROM (VALUES(N'VIEW',N'แสดง',N'View'),(N'CREATE',N'เพิ่ม',N'Create'),(N'EDIT',N'แก้ไข',N'Edit'),(N'DELETE',N'ลบ',N'Delete')) A(Code,NameTH,NameEN)
WHERE NOT EXISTS(SELECT 1 FROM dbo.TDADPermission P WHERE P.ProjectID=@project AND P.ScreenCode=N'10013' AND P.ActionCode=A.Code);
IF OBJECT_ID(N'dbo.TDSTCompanyExternalService',N'U') IS NULL
 CREATE TABLE dbo.TDSTCompanyExternalService(Id bigint IDENTITY PRIMARY KEY,CompanyID bigint NOT NULL,MenuName nvarchar(150) NOT NULL,LinkUrl nvarchar(2048) NOT NULL,UpdatedBy bigint NOT NULL,UpdatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME());
COMMIT;
