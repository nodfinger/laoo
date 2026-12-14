IF OBJECT_ID(N'dbo.TDPLDocument',N'U') IS NULL
CREATE TABLE dbo.TDPLDocument (
 DocumentID bigint IDENTITY PRIMARY KEY,
 CompanyID bigint NOT NULL, FormID bigint NOT NULL, VersionNo int NOT NULL,
 OwnerUserID bigint NOT NULL, AnswersJson nvarchar(max) NOT NULL CHECK(ISJSON(AnswersJson)=1),
 StatusCode varchar(12) NOT NULL DEFAULT 'DRAFT',
 CreatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 UNIQUE(CompanyID,DocumentID),
 FOREIGN KEY(CompanyID,FormID,VersionNo) REFERENCES dbo.TDPLFormVersion(CompanyID,FormID,VersionNo)
);
IF OBJECT_ID(N'dbo.TDPLDocumentApproval',N'U') IS NULL
CREATE TABLE dbo.TDPLDocumentApproval (
 CompanyID bigint NOT NULL, DocumentID bigint NOT NULL, RoundNo int NOT NULL,
 PatternCode nvarchar(100) NULL, StagesJson nvarchar(max) NOT NULL CHECK(ISJSON(StagesJson)=1),
 SubmittedBy bigint NOT NULL, SubmittedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 PRIMARY KEY(CompanyID,DocumentID,RoundNo),
 FOREIGN KEY(CompanyID,DocumentID) REFERENCES dbo.TDPLDocument(CompanyID,DocumentID)
);

UPDATE PM SET IsActive=1,UpdateDate=SYSUTCDATETIME()
FROM dbo.TDADProjectMenu PM JOIN dbo.TDADProject P ON P.ProjectID=PM.ProjectID
WHERE P.ProjectCode=N'LAOO_PAPERLESS' AND PM.MenuCode IN ('82002','82003') AND PM.IsActive=0;
