IF COL_LENGTH(N'dbo.TDADMainMenu', N'AllowDivisionWorkView') IS NULL
BEGIN
    ALTER TABLE dbo.TDADMainMenu
        ADD AllowDivisionWorkView bit NOT NULL
            CONSTRAINT DF_TDADMainMenu_AllowDivisionWorkView DEFAULT (0);
END;

IF COL_LENGTH(N'dbo.TDADMainMenu', N'AllowDepartmentWorkView') IS NULL
BEGIN
    ALTER TABLE dbo.TDADMainMenu
        ADD AllowDepartmentWorkView bit NOT NULL
            CONSTRAINT DF_TDADMainMenu_AllowDepartmentWorkView DEFAULT (0);
END;
