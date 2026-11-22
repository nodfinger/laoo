IF COL_LENGTH('dbo.TDSTMenuApprovalSwitch','ReturnRestartMode') IS NULL
 ALTER TABLE dbo.TDSTMenuApprovalSwitch ADD ReturnRestartMode varchar(12) NOT NULL CONSTRAINT DF_MenuApprovalSwitch_ReturnRestartMode DEFAULT 'RESTART';
IF COL_LENGTH('dbo.TDSTTravelApprovalHistory','ReturnRestartMode') IS NULL
 ALTER TABLE dbo.TDSTTravelApprovalHistory ADD ReturnRestartMode varchar(12) NULL;
