IF COL_LENGTH(N'dbo.TDTMWorkScheduleGroupAssignmentHistory', N'OldIsActive') IS NULL
    ALTER TABLE dbo.TDTMWorkScheduleGroupAssignmentHistory
    ADD OldIsActive bit NOT NULL CONSTRAINT DF_TDTMGroupAssignmentHistory_OldIsActive DEFAULT (1);
