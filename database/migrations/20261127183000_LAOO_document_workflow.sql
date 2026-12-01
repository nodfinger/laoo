-- Shared work state is separate from the source document's approval status.
IF OBJECT_ID(N'dbo.TDSTDocumentWork', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTDocumentWork (
        CompanyID bigint NOT NULL,
        MenuCode nvarchar(50) NOT NULL,
        DocumentID bigint NOT NULL,
        StateJson nvarchar(max) NOT NULL,
        Revision bigint NOT NULL DEFAULT 0,
        UpdatedBy bigint NOT NULL,
        UpdatedAt datetime2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_TDSTDocumentWork PRIMARY KEY(CompanyID, MenuCode, DocumentID),
        CONSTRAINT CK_TDSTDocumentWork_Json CHECK(ISJSON(StateJson)=1)
    );
END;
IF OBJECT_ID(N'dbo.TDSTDocumentWorkHistory', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTDocumentWorkHistory (
        HistoryID bigint IDENTITY PRIMARY KEY,
        CompanyID bigint NOT NULL,
        MenuCode nvarchar(50) NOT NULL,
        DocumentID bigint NOT NULL,
        Revision bigint NOT NULL,
        EventCode nvarchar(50) NOT NULL,
        ActorUserID bigint NOT NULL,
        StateJson nvarchar(max) NOT NULL,
        PolicyJson nvarchar(max) NOT NULL,
        Score int NULL,
        Remark nvarchar(2000) NULL,
        CreatedAt datetime2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
        CONSTRAINT UQ_TDSTDocumentWorkHistory_Revision UNIQUE(CompanyID,MenuCode,DocumentID,Revision),
        CONSTRAINT FK_TDSTDocumentWorkHistory_Work FOREIGN KEY(CompanyID,MenuCode,DocumentID)
            REFERENCES dbo.TDSTDocumentWork(CompanyID,MenuCode,DocumentID),
        CONSTRAINT CK_TDSTDocumentWorkHistory_Score CHECK(Score BETWEEN 1 AND 5)
    );
END;
