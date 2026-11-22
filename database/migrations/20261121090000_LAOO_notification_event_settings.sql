IF OBJECT_ID(N'dbo.TDSTNotificationEvent', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTNotificationEvent (
   MenuCode nvarchar(50) NOT NULL,
   EventCode nvarchar(80) NOT NULL,
   EventName nvarchar(200) NOT NULL,
   SupportsRealtime bit NOT NULL,
   SupportsScheduled bit NOT NULL,
   IsActive bit NOT NULL CONSTRAINT DF_NotificationEvent_Active DEFAULT 1,
   CONSTRAINT PK_NotificationEvent PRIMARY KEY (MenuCode, EventCode)
 );
END;
IF OBJECT_ID(N'dbo.TDSTCompanyNotificationEvent', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTCompanyNotificationEvent (
   CompanyID bigint NOT NULL,
   MenuCode nvarchar(50) NOT NULL,
   EventCode nvarchar(80) NOT NULL,
   IsEnabled bit NOT NULL CONSTRAINT DF_CompanyNotificationEvent_Enabled DEFAULT 0,
   RealtimeEnabled bit NOT NULL CONSTRAINT DF_CompanyNotificationEvent_Realtime DEFAULT 0,
   ScheduledEnabled bit NOT NULL CONSTRAINT DF_CompanyNotificationEvent_Scheduled DEFAULT 0,
   ReminderDays int NOT NULL CONSTRAINT DF_CompanyNotificationEvent_Days DEFAULT 1,
   ReminderTime time(0) NOT NULL CONSTRAINT DF_CompanyNotificationEvent_Time DEFAULT '09:00',
   UpdatedBy bigint NOT NULL,
   UpdatedAt datetime2 NOT NULL CONSTRAINT DF_CompanyNotificationEvent_UpdatedAt DEFAULT SYSUTCDATETIME(),
   CONSTRAINT PK_CompanyNotificationEvent PRIMARY KEY (CompanyID, MenuCode, EventCode),
   CONSTRAINT FK_CompanyNotificationEvent_Event FOREIGN KEY (MenuCode, EventCode)
     REFERENCES dbo.TDSTNotificationEvent(MenuCode, EventCode),
   CONSTRAINT CK_CompanyNotificationEvent_Days CHECK (ReminderDays BETWEEN 0 AND 365)
 );
END;
