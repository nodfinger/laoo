SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'43004' AND IsActive=1)
 THROW 54412,N'Intranet source menu unavailable',1;
UPDATE dbo.TDADMainMenu SET SendToNotificationSystem=1 WHERE MenuCode=N'43004';
IF NOT EXISTS (SELECT 1 FROM dbo.TDSTNotificationEvent WHERE MenuCode=N'43004' AND EventCode=N'ANNOUNCEMENT_PUBLISHED')
 INSERT dbo.TDSTNotificationEvent(MenuCode,EventCode,EventName,SupportsRealtime,SupportsScheduled,IsActive,AvailableFree)
 VALUES(N'43004',N'ANNOUNCEMENT_PUBLISHED',N'ประกาศ Intranet',1,0,1,1);
COMMIT;
