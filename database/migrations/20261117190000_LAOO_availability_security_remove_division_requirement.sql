SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF OBJECT_ID(N'dbo.TDSTAvailabilitySecurityType',N'U') IS NULL THROW 54410,N'Availability security type table not found',1;
ALTER TABLE dbo.TDSTAvailabilitySecurityType ALTER COLUMN ResponsibleDivisionID bigint NULL;
UPDATE dbo.TDADMainMenu SET AllowResponsibleOrgUnit=0 WHERE MenuCode=N'65003';
COMMIT;
