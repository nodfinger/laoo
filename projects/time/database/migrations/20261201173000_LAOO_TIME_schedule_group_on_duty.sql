IF COL_LENGTH(N'dbo.TDTMWorkScheduleGroup', N'IsOnDuty') IS NULL
    ALTER TABLE dbo.TDTMWorkScheduleGroup ADD IsOnDuty bit NOT NULL CONSTRAINT DF_TDTMWorkScheduleGroup_IsOnDuty DEFAULT (0) WITH VALUES;
