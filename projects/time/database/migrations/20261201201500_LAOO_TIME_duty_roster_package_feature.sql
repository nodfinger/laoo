SET NOCOUNT ON;
SET XACT_ABORT ON;

INSERT dbo.TDADProjectPackageFeature(PackageID, FeatureCode, IsEnabled)
SELECT pk.PackageID, m.FeatureCode, 1
FROM dbo.TDADProjectPackage pk
JOIN dbo.TDADProject p ON p.ProjectID=pk.ProjectID AND p.ProjectCode=N'LAOO_TIME' AND p.IsActive=1
JOIN dbo.TDADProjectMenu pm ON pm.ProjectID=p.ProjectID AND pm.MenuCode='27005' AND pm.IsActive=1
JOIN dbo.TDADMainMenu m ON m.MenuCode=pm.MenuCode AND m.FeatureCode=N'TIME_DUTY_ROSTER'
WHERE pk.IsActive=1 AND (
    SELECT COUNT(DISTINCT f.FeatureCode)
    FROM dbo.TDADProjectPackageFeature f
    WHERE f.PackageID=pk.PackageID AND f.IsEnabled=1
      AND f.FeatureCode IN (N'TIME_ROTATION_PATTERNS', N'TIME_EMPLOYEE_SCHEDULES')
)=2 AND NOT EXISTS (
    SELECT 1 FROM dbo.TDADProjectPackageFeature existing WITH (UPDLOCK,HOLDLOCK)
    WHERE existing.PackageID=pk.PackageID AND existing.FeatureCode=m.FeatureCode
);
