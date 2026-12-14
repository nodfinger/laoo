SET XACT_ABORT ON;

IF NOT EXISTS (
    SELECT 1 FROM dbo.TDADProjectMenuGroup pg
    JOIN dbo.TDADProject p ON p.ProjectID = pg.ProjectID
    WHERE p.ProjectCode = N'LAOO_PAPERLESS' AND pg.MenuGroupCode = N'82'
)
    THROW 54822, 'Paperless menu group is missing.', 1;

UPDATE dbo.TDADProject
SET ProjectNameTH = N'ระบบ Paperless', UpdateDate = SYSUTCDATETIME()
WHERE ProjectCode = N'LAOO_PAPERLESS' AND ProjectNameTH <> N'ระบบ Paperless';

UPDATE dbo.TDADFeature
SET FeatureName = N'ระบบ Paperless'
WHERE FeatureCode = N'PAPERLESS' AND FeatureName <> N'ระบบ Paperless';

UPDATE g
SET MenuGroupName = N'ระบบ Paperless', UpdateDate = SYSUTCDATETIME()
FROM dbo.TDADMenuGroup g
JOIN dbo.TDADProjectMenuGroup pg ON pg.MenuGroupCode = g.MenuGroupCode
JOIN dbo.TDADProject p ON p.ProjectID = pg.ProjectID
WHERE p.ProjectCode = N'LAOO_PAPERLESS' AND g.MenuGroupCode = N'82'
  AND g.MenuGroupName <> N'ระบบ Paperless';
