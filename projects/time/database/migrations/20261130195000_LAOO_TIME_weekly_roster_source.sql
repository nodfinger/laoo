IF COL_LENGTH(N'dbo.TDTMScheduleOverride', N'IsWeeklyRoster') IS NULL
    ALTER TABLE dbo.TDTMScheduleOverride ADD IsWeeklyRoster bit NULL;
