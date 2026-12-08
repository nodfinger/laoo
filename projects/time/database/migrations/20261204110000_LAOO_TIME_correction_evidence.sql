IF COL_LENGTH(N'dbo.TDTMTimeCorrectionRequest',N'RequestDate') IS NULL
    ALTER TABLE dbo.TDTMTimeCorrectionRequest ADD RequestDate date NULL;

IF OBJECT_ID(N'dbo.TDTMTimeCorrectionAttachment',N'U') IS NULL
    CREATE TABLE dbo.TDTMTimeCorrectionAttachment (
        AttachmentID bigint IDENTITY PRIMARY KEY,
        RequestID bigint NOT NULL REFERENCES dbo.TDTMTimeCorrectionRequest(RequestID),
        FileName nvarchar(255) NOT NULL,
        FileData varbinary(max) NOT NULL,
        INDEX IX_TDTMTimeCorrectionAttachment_Request (RequestID)
    );
