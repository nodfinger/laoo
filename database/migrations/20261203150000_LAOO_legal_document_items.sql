IF OBJECT_ID(N'dbo.TDSTLegalDocumentItem', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTLegalDocumentItem (
        ItemID bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_TDSTLegalDocumentItem PRIMARY KEY,
        CompanyID bigint NOT NULL,
        GroupCode nvarchar(10) NOT NULL,
        Name nvarchar(250) NOT NULL,
        Seq int NOT NULL,
        CONSTRAINT CK_TDSTLegalDocumentItem_Seq CHECK (Seq > 0),
        CONSTRAINT UQ_TDSTLegalDocumentItem_Name UNIQUE (CompanyID, GroupCode, Name)
    );
END;
