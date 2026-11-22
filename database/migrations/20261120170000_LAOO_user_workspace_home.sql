IF OBJECT_ID(N'dbo.TDSTUserWorkspaceHome', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTUserWorkspaceHome (
  CompanyID bigint NOT NULL, UserID bigint NOT NULL,
  Revision int NOT NULL, Settings nvarchar(max) NOT NULL CHECK (ISJSON(Settings)=1),
  PRIMARY KEY (CompanyID,UserID)
 );
END;
