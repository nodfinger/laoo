IF COL_LENGTH(N'dbo.TDTMRotationPattern', N'AnnualBatchID') IS NULL
    ALTER TABLE dbo.TDTMRotationPattern ADD AnnualBatchID uniqueidentifier NULL;
