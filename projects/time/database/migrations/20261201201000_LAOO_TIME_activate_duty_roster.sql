SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @project bigint = (SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_TIME' AND IsActive=1);
IF @project IS NULL OR NOT EXISTS (
    SELECT 1 FROM dbo.TDADMainMenu
    WHERE MenuCode='27005' AND MenuGroupCode='27' AND ScreenType=2 AND FeatureCode=N'TIME_DUTY_ROSTER'
      AND RouteName=N'timeDutyRoster' AND RoutePath=N'/company/time-duty-roster'
) OR NOT EXISTS (
    SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuGroupCode='27' AND MenuCode='27005'
) OR 2 <> (
    SELECT COUNT(DISTINCT ActionCode) FROM dbo.TDADPermission
    WHERE ProjectID=@project AND ScreenCode='27005' AND IsActive=1 AND ActionCode IN ('VIEW','EDIT')
)
    THROW 52503,'The registered Time duty roster menu and permissions are required.',1;

UPDATE dbo.TDADMainMenu SET IsVisible=1, IsActive=1, UpdateDate=SYSDATETIME()
WHERE MenuCode='27005' AND (IsVisible=0 OR IsActive=0);
UPDATE dbo.TDADProjectMenu SET IsActive=1, UpdateDate=SYSDATETIME()
WHERE ProjectID=@project AND MenuCode='27005' AND IsActive=0;
