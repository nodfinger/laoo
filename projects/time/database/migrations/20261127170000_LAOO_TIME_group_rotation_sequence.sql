IF COL_LENGTH('dbo.TDTMGroupShiftRotation','ShiftSequence') IS NULL
    ALTER TABLE dbo.TDTMGroupShiftRotation ADD ShiftSequence nvarchar(200) NULL;
IF COL_LENGTH('dbo.TDTMRotationPatternVersion','ShiftSequence') IS NULL
    ALTER TABLE dbo.TDTMRotationPatternVersion ADD ShiftSequence nvarchar(200) NULL;
