SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF OBJECT_ID(N'dbo.TDINPublicGreeting',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDINPublicGreeting (
  Id bigint IDENTITY PRIMARY KEY, CompanyID bigint NOT NULL, EmployeeID bigint NOT NULL,
  EventType nvarchar(20) NOT NULL, EventDate date NOT NULL, MessageText nvarchar(1000) NULL,
  ImageData varbinary(max) NULL, ImageContentType nvarchar(30) NULL,
  CreatedAt datetime2 NOT NULL CONSTRAINT DF_TDINPublicGreeting_Created DEFAULT SYSUTCDATETIME(),
  CONSTRAINT CK_TDINPublicGreeting_Type CHECK(EventType IN (N'BIRTHDAY',N'WELCOME')),
  CONSTRAINT CK_TDINPublicGreeting_Image CHECK(ImageData IS NULL OR DATALENGTH(ImageData)<=1048576)
 );
 CREATE INDEX IX_TDINPublicGreeting_Event ON dbo.TDINPublicGreeting(CompanyID,EmployeeID,EventType,EventDate);
END;
IF OBJECT_ID(N'dbo.TDINPublicGreetingLike',N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDINPublicGreetingLike (
  CompanyID bigint NOT NULL, EmployeeID bigint NOT NULL, EventType nvarchar(20) NOT NULL,
  EventDate date NOT NULL, BrowserKey uniqueidentifier NOT NULL,
  CONSTRAINT PK_TDINPublicGreetingLike PRIMARY KEY(CompanyID,EmployeeID,EventType,EventDate,BrowserKey),
  CONSTRAINT CK_TDINPublicGreetingLike_Type CHECK(EventType IN (N'BIRTHDAY',N'WELCOME'))
 );
END;
COMMIT;
