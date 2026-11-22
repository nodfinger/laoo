IF COL_LENGTH('dbo.TDSTMenuApprovalSwitch','DelegateScope') IS NULL
 ALTER TABLE dbo.TDSTMenuApprovalSwitch ADD DelegateScope varchar(12) NOT NULL CONSTRAINT DF_MenuApprovalSwitch_DelegateScope DEFAULT 'NONE';
IF COL_LENGTH('dbo.TDSTTravelClaim','SubmittedBy') IS NULL
 ALTER TABLE dbo.TDSTTravelClaim ADD SubmittedBy bigint NULL;
