IF COL_LENGTH(N'dbo.TDADMainMenu', N'AllowResponsibleOrgUnit') IS NULL
BEGIN
    ALTER TABLE dbo.TDADMainMenu
        ADD AllowResponsibleOrgUnit bit NOT NULL
            CONSTRAINT DF_TDADMainMenu_AllowResponsibleOrgUnit DEFAULT (0);
END;
