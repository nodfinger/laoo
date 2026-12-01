IF COL_LENGTH(N'dbo.TDTMRotationPattern', N'RuleCode') IS NULL
    ALTER TABLE dbo.TDTMRotationPattern ADD RuleCode varchar(12) NULL;
IF COL_LENGTH(N'dbo.TDTMRotationPattern', N'RuleAnchorDate') IS NULL
    ALTER TABLE dbo.TDTMRotationPattern ADD RuleAnchorDate date NULL;
IF COL_LENGTH(N'dbo.TDTMRotationPattern', N'RuleIntervalDays') IS NULL
    ALTER TABLE dbo.TDTMRotationPattern ADD RuleIntervalDays int NULL;
IF COL_LENGTH(N'dbo.TDTMRotationPattern', N'RuleBoundaries') IS NULL
    ALTER TABLE dbo.TDTMRotationPattern ADD RuleBoundaries nvarchar(100) NULL;
