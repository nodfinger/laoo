IF COL_LENGTH('dbo.TDSTNotificationEvent','AvailableFree') IS NULL
 ALTER TABLE dbo.TDSTNotificationEvent ADD AvailableFree bit NOT NULL
  CONSTRAINT DF_NotificationEvent_AvailableFree DEFAULT 0;
