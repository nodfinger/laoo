SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF OBJECT_ID(N'dbo.TDSTAvailabilitySecurityRecord',N'U') IS NULL THROW 54450,N'Availability record table not found',1;
IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.TDSTAvailabilitySecurityRecord') AND name=N'StartAt' AND is_nullable=0)
BEGIN
 IF OBJECT_ID(N'dbo.CK_AvailabilityRecord_End',N'C') IS NOT NULL ALTER TABLE dbo.TDSTAvailabilitySecurityRecord DROP CONSTRAINT CK_AvailabilityRecord_End;
 ALTER TABLE dbo.TDSTAvailabilitySecurityRecord ALTER COLUMN StartAt datetime2 NULL;
END;
IF OBJECT_ID(N'dbo.CK_AvailabilityRecord_End',N'C') IS NULL
 ALTER TABLE dbo.TDSTAvailabilitySecurityRecord ADD CONSTRAINT CK_AvailabilityRecord_End CHECK(EndAt IS NULL OR (StartAt IS NOT NULL AND EndAt>=StartAt));
IF OBJECT_ID(N'dbo.CK_AvailabilityRecord_Start',N'C') IS NULL
 ALTER TABLE dbo.TDSTAvailabilitySecurityRecord ADD CONSTRAINT CK_AvailabilityRecord_Start CHECK(Status NOT IN (1,2) OR StartAt IS NOT NULL);
COMMIT;
