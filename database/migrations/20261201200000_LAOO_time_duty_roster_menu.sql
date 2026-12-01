SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @projectId bigint = (SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode = N'LAOO_TIME');
DECLARE @code char(5) = '27005', @name nvarchar(150) = N'ลงเวลาแบบเข้าเวร';
IF @projectId IS NULL OR NOT EXISTS (
    SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID = @projectId AND MenuCode = '27004' AND MenuGroupCode = '27'
)
    THROW 52501, 'Time scheduling menu group is missing.', 1;

IF EXISTS (SELECT 1 FROM dbo.TDADMainMenu WITH (UPDLOCK,HOLDLOCK)
           WHERE MenuCode = @code OR RouteName = N'timeDutyRoster' OR RoutePath = N'/company/time-duty-roster'
              OR FeatureCode = N'TIME_DUTY_ROSTER')
   OR EXISTS (SELECT 1 FROM dbo.TDADProjectMenu WHERE MenuCode = @code)
   OR EXISTS (SELECT 1 FROM dbo.TDADPermission WHERE ScreenCode = @code)
    THROW 52502, 'Duty roster menu registration conflicts with existing metadata.', 1;

INSERT dbo.TDADMainMenu
    (MenuCode, MenuGroupCode, MenuName, ScreenType, RouteName, RoutePath, FeatureCode, IconName,
     SortOrder, IsVisible, IsActive, IsFavoriteAllowed, ShowPermissionPoint, RunData,
     AllowListDisplaySettings, AllowPrint, AllowExport, RequiresApproval, CreateDate)
VALUES (@code, '27', @name, 2, N'timeDutyRoster', N'/company/time-duty-roster', N'TIME_DUTY_ROSTER',
        N'calendar_month_outlined', 50, 0, 0, 0, 0, 0, 0, 0, 0, 0, SYSDATETIME());

INSERT dbo.TDADProjectMenu (ProjectID, MenuCode, MenuGroupCode, SortOrder, IsActive, CreateDate)
VALUES (@projectId, @code, '27', 50, 0, SYSDATETIME());

INSERT dbo.TDADPermission
    (ProjectID, ScreenCode, ScreenNameTH, ScreenNameEN, ActionCode, ActionNameTH, ActionNameEN, IsActive, CreatedDate)
SELECT @projectId, @code, @name, N'Duty roster', ActionCode, NameTH, NameEN, 1, SYSDATETIME()
FROM (VALUES (N'VIEW', N'ดูข้อมูล', N'View'), (N'EDIT', N'แก้ไขข้อมูล', N'Edit')) AS a(ActionCode, NameTH, NameEN);
