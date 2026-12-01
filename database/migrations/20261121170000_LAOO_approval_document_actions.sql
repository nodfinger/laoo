SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF COL_LENGTH('dbo.TDSTMenuApprovalSwitch','AllowReturn') IS NULL
 ALTER TABLE dbo.TDSTMenuApprovalSwitch ADD AllowReturn bit NOT NULL CONSTRAINT DF_MenuApprovalSwitch_AllowReturn DEFAULT 0;
IF COL_LENGTH('dbo.TDSTMenuApprovalSwitch','AllowCancel') IS NULL
 ALTER TABLE dbo.TDSTMenuApprovalSwitch ADD AllowCancel bit NOT NULL CONSTRAINT DF_MenuApprovalSwitch_AllowCancel DEFAULT 0;
IF COL_LENGTH('dbo.TDSTMenuApprovalSwitch','AllowHold') IS NULL
 ALTER TABLE dbo.TDSTMenuApprovalSwitch ADD AllowHold bit NOT NULL CONSTRAINT DF_MenuApprovalSwitch_AllowHold DEFAULT 0;
IF COL_LENGTH('dbo.TDSTTravelClaim','HoldPreviousStatus') IS NULL
 ALTER TABLE dbo.TDSTTravelClaim ADD HoldPreviousStatus varchar(32) NULL;
COMMIT;
