SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'66001' AND IsActive=1)
 THROW 54413,N'Travel source menu unavailable',1;
UPDATE dbo.TDADMainMenu SET SendToNotificationSystem=1 WHERE MenuCode=N'66001';
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationEvent WHERE MenuCode=N'66001' AND EventCode=N'APPROVAL_REQUESTED')
 INSERT dbo.TDSTNotificationEvent(MenuCode,EventCode,EventName,SupportsRealtime,SupportsScheduled,IsActive,AvailableFree)
 VALUES(N'66001',N'APPROVAL_REQUESTED',N'ใบเบิกค่าเดินทางรออนุมัติ',1,0,1,0);
COMMIT;
