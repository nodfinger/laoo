SET XACT_ABORT ON;
IF OBJECT_ID(N'dbo.TDPLForm',N'U') IS NULL
CREATE TABLE dbo.TDPLForm (
 FormID bigint IDENTITY PRIMARY KEY,
 CompanyID bigint NOT NULL,
 OwnerUserID bigint NOT NULL,
 Title nvarchar(200) NOT NULL,
 LayoutJson nvarchar(max) NOT NULL CHECK(ISJSON(LayoutJson)=1),
 DocumentID bigint NULL,
 DocumentNo nvarchar(80) NULL,
 RevisionNo nvarchar(30) NULL,
 ChangeNo int NOT NULL DEFAULT 1,
 VersionNo int NOT NULL DEFAULT 0,
 IsDeleted bit NOT NULL DEFAULT 0,
 UpdatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 UNIQUE (CompanyID,FormID)
);
IF OBJECT_ID(N'dbo.TDPLFormVersion',N'U') IS NULL
CREATE TABLE dbo.TDPLFormVersion (
 CompanyID bigint NOT NULL,
 FormID bigint NOT NULL,
 VersionNo int NOT NULL,
 Title nvarchar(200) NOT NULL,
 LayoutJson nvarchar(max) NOT NULL CHECK(ISJSON(LayoutJson)=1),
 DocumentID bigint NULL,
 DocumentNo nvarchar(80) NULL,
 RevisionNo nvarchar(30) NULL,
 DocumentTitle nvarchar(500) NULL,
 PublishedBy bigint NOT NULL,
 PublishedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 PRIMARY KEY(CompanyID,FormID,VersionNo),
 FOREIGN KEY(CompanyID,FormID) REFERENCES dbo.TDPLForm(CompanyID,FormID)
);
