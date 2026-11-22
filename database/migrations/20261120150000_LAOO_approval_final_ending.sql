IF COL_LENGTH('dbo.TDSTMenuApprovalEnding','FinalEnding') IS NULL
 ALTER TABLE dbo.TDSTMenuApprovalEnding ADD FinalEnding nvarchar(200) NOT NULL CONSTRAINT DF_MenuApprovalEnding_FinalEnding DEFAULT N'';
