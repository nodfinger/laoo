IF COL_LENGTH('dbo.TDSTMenuApprovalSwitch','ImmediateApprovalEnabled') IS NULL
 ALTER TABLE dbo.TDSTMenuApprovalSwitch ADD ImmediateApprovalEnabled bit NOT NULL CONSTRAINT DF_MenuApprovalSwitch_ImmediateApprovalEnabled DEFAULT 0;
