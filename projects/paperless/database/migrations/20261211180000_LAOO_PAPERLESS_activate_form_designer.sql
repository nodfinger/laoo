SET XACT_ABORT ON;

IF NOT EXISTS (
    SELECT 1 FROM dbo.TDADProjectMenu pm
    JOIN dbo.TDADProject p ON p.ProjectID = pm.ProjectID
    JOIN dbo.TDADMainMenu m ON m.MenuCode = pm.MenuCode
    WHERE p.ProjectCode = N'LAOO_PAPERLESS' AND pm.MenuCode = N'82001'
      AND m.RouteName = N'paperlessFormDesigner' AND m.ScreenType = 1
)
    THROW 54821, 'Paperless form designer menu registration is missing.', 1;

UPDATE pm SET IsActive = 1, UpdateDate = SYSUTCDATETIME()
FROM dbo.TDADProjectMenu pm
JOIN dbo.TDADProject p ON p.ProjectID = pm.ProjectID
WHERE p.ProjectCode = N'LAOO_PAPERLESS' AND pm.MenuCode = N'82001' AND pm.IsActive = 0;
