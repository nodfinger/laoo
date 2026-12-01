SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_TIME');
IF @project IS NULL OR (SELECT COUNT(*) FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode IN ('27004','27005'))<>2 THROW 52510, 'Time menus missing.', 1;
UPDATE dbo.TDADMainMenu SET SortOrder=CASE MenuCode WHEN '27005' THEN 40 WHEN '27004' THEN 50 END, UpdateDate=SYSDATETIME() WHERE MenuCode IN ('27004','27005');
UPDATE dbo.TDADProjectMenu SET SortOrder=CASE MenuCode WHEN '27005' THEN 40 WHEN '27004' THEN 50 END, UpdateDate=SYSDATETIME() WHERE ProjectID=@project AND MenuCode IN ('27004','27005');
