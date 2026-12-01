IF NOT EXISTS (SELECT 1 FROM dbo.TDSTNotificationEvent WHERE MenuCode=N'HOME_TASKS' AND EventCode=N'TASK_DUE')
 INSERT dbo.TDSTNotificationEvent(MenuCode,EventCode,EventName,SupportsRealtime,SupportsScheduled,IsActive,AvailableFree)
 VALUES(N'HOME_TASKS',N'TASK_DUE',N'งานส่วนตัวใกล้ครบกำหนด',0,1,1,1);
