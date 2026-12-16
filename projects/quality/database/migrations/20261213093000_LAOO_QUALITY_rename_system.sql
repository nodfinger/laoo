SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_QUALITY')
    THROW 58809,N'LAOO_QUALITY not found',1;
IF NOT EXISTS (SELECT 1 FROM dbo.TDADMenuGroup WHERE MenuGroupCode=N'88')
    THROW 58810,N'Quality menu group not found',1;

UPDATE dbo.TDADProject SET ProjectNameTH=N'ระบบคุณภาพ'
WHERE ProjectCode=N'LAOO_QUALITY';
UPDATE dbo.TDADMenuGroup SET MenuGroupName=N'ระบบคุณภาพ'
WHERE MenuGroupCode=N'88';
