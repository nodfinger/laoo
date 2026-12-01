IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'43007' AND RouteName=N'intranetBirthdayCards')
    THROW 51000, 'Birthday card menu not found', 1;
UPDATE dbo.TDADMainMenu SET ScreenType=2 WHERE MenuCode=N'43007' AND RouteName=N'intranetBirthdayCards' AND ScreenType<>2;
