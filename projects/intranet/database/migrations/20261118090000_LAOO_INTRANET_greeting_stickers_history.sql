SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF COL_LENGTH(N'dbo.TDINPublicGreeting',N'StickerCode') IS NULL
 ALTER TABLE dbo.TDINPublicGreeting ADD StickerCode nvarchar(20) NULL;
IF COL_LENGTH(N'dbo.TDINPublicGreetingLike',N'CreatedAt') IS NULL
 ALTER TABLE dbo.TDINPublicGreetingLike ADD CreatedAt datetime2 NOT NULL CONSTRAINT DF_TDINPublicGreetingLike_Created DEFAULT SYSUTCDATETIME();
IF OBJECT_ID(N'dbo.TDINPublicGreetingLikeHistory',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDINPublicGreetingLikeHistory(
  Id bigint IDENTITY PRIMARY KEY, CompanyID bigint NOT NULL, EmployeeID bigint NOT NULL,
  EventType nvarchar(20) NOT NULL, EventDate date NOT NULL,
  CreatedAt datetime2 NOT NULL CONSTRAINT DF_TDINPublicGreetingLikeHistory_Created DEFAULT SYSUTCDATETIME()
 );
 EXEC sp_executesql N'INSERT dbo.TDINPublicGreetingLikeHistory(CompanyID,EmployeeID,EventType,EventDate,CreatedAt)
 SELECT CompanyID,EmployeeID,EventType,EventDate,CreatedAt FROM dbo.TDINPublicGreetingLike';
 CREATE INDEX IX_TDINPublicGreetingLikeHistory_Employee ON dbo.TDINPublicGreetingLikeHistory(CompanyID,EmployeeID,CreatedAt);
END;
COMMIT;
