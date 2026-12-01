IF COL_LENGTH('dbo.TDSTMenuApprovalSwitch','SubmitAfterSave') IS NULL
 ALTER TABLE dbo.TDSTMenuApprovalSwitch ADD SubmitAfterSave bit NOT NULL CONSTRAINT DF_MenuApprovalSwitch_SubmitAfterSave DEFAULT 0;
