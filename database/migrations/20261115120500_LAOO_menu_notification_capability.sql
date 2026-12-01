IF COL_LENGTH(N'dbo.TDADMainMenu', N'SendToNotificationSystem') IS NULL
BEGIN
    ALTER TABLE dbo.TDADMainMenu
        ADD SendToNotificationSystem bit NOT NULL
            CONSTRAINT DF_TDADMainMenu_SendToNotificationSystem DEFAULT (0);
END;
