IF OBJECT_ID(N'dbo.TDINPublicLayout', N'U') IS NULL
BEGIN
  CREATE TABLE dbo.TDINPublicLayout (
    LayoutID tinyint NOT NULL CONSTRAINT PK_TDINPublicLayout PRIMARY KEY,
    DraftJson nvarchar(max) NULL,
    PublishedJson nvarchar(max) NULL,
    UpdatedAt datetime2(3) NOT NULL CONSTRAINT DF_TDINPublicLayout_UpdatedAt DEFAULT SYSUTCDATETIME(),
    UpdatedBy bigint NULL,
    UpdatedCompanyID bigint NULL,
    CONSTRAINT CK_TDINPublicLayout_Singleton CHECK (LayoutID=1),
    CONSTRAINT CK_TDINPublicLayout_DraftJson CHECK (DraftJson IS NULL OR ISJSON(DraftJson)=1),
    CONSTRAINT CK_TDINPublicLayout_PublishedJson CHECK (PublishedJson IS NULL OR ISJSON(PublishedJson)=1)
  );
END;
IF COL_LENGTH(N'dbo.TDINContent',N'AllowPublicIntranet') IS NULL
  ALTER TABLE dbo.TDINContent ADD AllowPublicIntranet bit NOT NULL CONSTRAINT DF_TDINContent_AllowPublicIntranet DEFAULT(0);
IF COL_LENGTH(N'dbo.TDINAnnualHoliday',N'AllowPublicIntranet') IS NULL
  ALTER TABLE dbo.TDINAnnualHoliday ADD AllowPublicIntranet bit NOT NULL CONSTRAINT DF_TDINAnnualHoliday_AllowPublicIntranet DEFAULT(0);
