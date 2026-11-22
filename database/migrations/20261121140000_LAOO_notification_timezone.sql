IF OBJECT_ID(N'dbo.TDSTCompanyNotificationSettings',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTCompanyNotificationSettings (
  CompanyID bigint NOT NULL PRIMARY KEY,
  TimeZoneId nvarchar(128) NOT NULL CONSTRAINT DF_NotificationSettings_TimeZone DEFAULT N'SE Asia Standard Time',
  UpdatedBy bigint NOT NULL,
  UpdatedAt datetime2 NOT NULL CONSTRAINT DF_NotificationSettings_UpdatedAt DEFAULT SYSUTCDATETIME()
 );
END;
