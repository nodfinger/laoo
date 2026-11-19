-- Immutable template revisions let a published layout keep its original files.
IF OBJECT_ID(N'dbo.TDINPublicTemplateRevision', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDINPublicTemplateRevision (
        RevisionID bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_TDINPublicTemplateRevision PRIMARY KEY,
        Slot tinyint NOT NULL,
        OriginalFileName nvarchar(255) NOT NULL,
        HtmlDocument nvarchar(max) NOT NULL,
        CreatedAt datetime2(3) NOT NULL CONSTRAINT DF_TDINPublicTemplateRevision_CreatedAt DEFAULT SYSUTCDATETIME(),
        CreatedBy bigint NOT NULL,
        CreatedCompanyID bigint NOT NULL,
        CONSTRAINT CK_TDINPublicTemplateRevision_Slot CHECK (Slot BETWEEN 1 AND 10)
    );
    CREATE INDEX IX_TDINPublicTemplateRevision_Slot ON dbo.TDINPublicTemplateRevision(Slot, RevisionID DESC);
END;

IF OBJECT_ID(N'dbo.TDINPublicTemplateAsset', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDINPublicTemplateAsset (
        RevisionID bigint NOT NULL,
        AssetKey varchar(64) NOT NULL,
        ContentType varchar(128) NOT NULL,
        Data varbinary(max) NOT NULL,
        CONSTRAINT PK_TDINPublicTemplateAsset PRIMARY KEY (RevisionID, AssetKey),
        CONSTRAINT FK_TDINPublicTemplateAsset_Revision FOREIGN KEY (RevisionID) REFERENCES dbo.TDINPublicTemplateRevision(RevisionID)
    );
END;
