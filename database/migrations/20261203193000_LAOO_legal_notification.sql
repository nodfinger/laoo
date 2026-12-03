UPDATE dbo.TDADMainMenu SET SendToNotificationSystem=1 WHERE MenuCode=N'70002';
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationEvent WHERE MenuCode=N'70002' AND EventCode=N'APPROVAL_REQUESTED')
 INSERT dbo.TDSTNotificationEvent(MenuCode,EventCode,EventName,SupportsRealtime,SupportsScheduled,IsActive,AvailableFree)
 VALUES(N'70002',N'APPROVAL_REQUESTED',N'คำขอเอกสารสำคัญรออนุมัติ',1,0,1,0);
