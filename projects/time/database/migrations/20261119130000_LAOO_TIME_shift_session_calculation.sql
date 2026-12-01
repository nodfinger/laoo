IF COL_LENGTH(N'dbo.TDTMShiftTemplateVersion', N'UseSessionCalculation') IS NULL
    ALTER TABLE dbo.TDTMShiftTemplateVersion ADD UseSessionCalculation bit NOT NULL
        CONSTRAINT DF_TDTMShiftTemplateVersion_UseSessionCalculation DEFAULT (0);
IF COL_LENGTH(N'dbo.TDTMAttendanceResult', N'ActualOvertimeMinutes') IS NULL
    ALTER TABLE dbo.TDTMAttendanceResult ADD ActualOvertimeMinutes int NOT NULL
        CONSTRAINT DF_TDTMAttendanceResult_ActualOvertimeMinutes DEFAULT (0);
