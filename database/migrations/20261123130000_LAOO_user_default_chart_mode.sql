SET XACT_ABORT ON;
IF COL_LENGTH(N'dbo.TDADUserProfile', N'DefaultChartMode') IS NULL
    ALTER TABLE dbo.TDADUserProfile ADD DefaultChartMode nvarchar(20) NOT NULL
        CONSTRAINT DF_Profile_DefaultChartMode DEFAULT (N'horizontal') WITH VALUES;
