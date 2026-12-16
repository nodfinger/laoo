SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @Project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_QUALITY');
IF @Project IS NULL THROW 58807,N'LAOO_QUALITY not found',1;
IF (SELECT COUNT(*) FROM dbo.TDADProjectMenu WHERE ProjectID=@Project AND MenuCode IN (N'88001',N'88002',N'88003'))<>3
    THROW 58808,N'Quality menus incomplete',1;
UPDATE dbo.TDADProjectMenu SET IsActive=1
WHERE ProjectID=@Project AND MenuCode IN (N'88001',N'88002',N'88003');
