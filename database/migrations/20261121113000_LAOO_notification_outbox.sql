IF OBJECT_ID(N'dbo.TDSTNotificationOutbox',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTNotificationOutbox(
  OutboxID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
  CompanyID bigint NOT NULL,
  RecipientUserID bigint NOT NULL,
  SourceProject nvarchar(50) NOT NULL,
  SourceType nvarchar(80) NOT NULL,
  SourceID bigint NULL,
  Title nvarchar(200) NOT NULL,
  Message nvarchar(2000) NOT NULL,
  IdempotencyKey nvarchar(200) NOT NULL,
  CreatedBy bigint NULL,
  CreatedAt datetime2 NOT NULL CONSTRAINT DF_NotificationOutbox_CreatedAt DEFAULT SYSUTCDATETIME(),
  StatusCode varchar(12) NOT NULL CONSTRAINT DF_NotificationOutbox_Status DEFAULT 'PENDING',
  Attempts int NOT NULL CONSTRAINT DF_NotificationOutbox_Attempts DEFAULT 0,
  LastError nvarchar(1000) NULL,
  NextAttemptAt datetime2 NULL,
  NotificationID bigint NULL,
  CONSTRAINT UQ_NotificationOutbox_Key UNIQUE(CompanyID,SourceProject,IdempotencyKey),
  CONSTRAINT CK_NotificationOutbox_Status CHECK(StatusCode IN ('PENDING','DELIVERED','FAILED','CANCELLED'))
 );
END;
