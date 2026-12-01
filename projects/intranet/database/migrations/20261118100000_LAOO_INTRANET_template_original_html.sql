IF COL_LENGTH(N'dbo.TDINPublicTemplateRevision', N'OriginalHtml') IS NULL
    ALTER TABLE dbo.TDINPublicTemplateRevision ADD OriginalHtml nvarchar(max) NULL;
