IF COL_LENGTH('dbo.TDSTCompanySetupSystemMeeting','LightImage') IS NULL
    ALTER TABLE dbo.TDSTCompanySetupSystemMeeting ADD LightImage varbinary(max) NULL, NavyImage varbinary(max) NULL, ImageRevision uniqueidentifier NULL;
