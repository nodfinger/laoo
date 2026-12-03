IF COL_LENGTH('dbo.TDTMWorkScheduleGroup', 'IsFixedWeekly') IS NULL
    ALTER TABLE dbo.TDTMWorkScheduleGroup ADD IsFixedWeekly bit NOT NULL
        CONSTRAINT DF_TDTMWorkScheduleGroup_IsFixedWeekly DEFAULT (0);
