SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;

-- Generic document identity keeps this independent of a particular document
-- table. A new submission gets a new immutable definition snapshot.
IF OBJECT_ID(N'dbo.TDSTSpecialApprovalInstance', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTSpecialApprovalInstance (
  InstanceID bigint IDENTITY(1,1) NOT NULL,
  CompanyID bigint NOT NULL,
  MenuCode nvarchar(50) NOT NULL,
  DocumentID bigint NOT NULL,
  DefinitionJson nvarchar(max) NOT NULL,
  SegmentIndex int NOT NULL CONSTRAINT DF_SpecialInstance_Index DEFAULT 0,
  SegmentEndStep int NOT NULL CONSTRAINT DF_SpecialInstance_EndStep DEFAULT 0,
  FinalApproverEmployeeID bigint NULL,
  Status varchar(12) NOT NULL CONSTRAINT DF_SpecialInstance_Status DEFAULT 'ACTIVE',
  CreatedAt datetime2 NOT NULL CONSTRAINT DF_SpecialInstance_Created DEFAULT SYSUTCDATETIME(),
  CreatedBy bigint NOT NULL,
  CONSTRAINT PK_SpecialApprovalInstance PRIMARY KEY (InstanceID),
  CONSTRAINT CK_SpecialInstance_Json CHECK (ISJSON(DefinitionJson)=1),
  CONSTRAINT CK_SpecialInstance_Index CHECK (SegmentIndex >= 0),
  CONSTRAINT CK_SpecialInstance_EndStep CHECK (SegmentEndStep >= 0),
  CONSTRAINT CK_SpecialInstance_Status CHECK (Status IN ('ACTIVE','COMPLETED','RETURNED','WITHDRAWN','CANCELLED','REJECTED'))
 );
 CREATE UNIQUE INDEX UX_SpecialInstance_Active ON dbo.TDSTSpecialApprovalInstance(CompanyID,MenuCode,DocumentID)
  WHERE Status='ACTIVE';
 CREATE INDEX IX_SpecialInstance_Document ON dbo.TDSTSpecialApprovalInstance(CompanyID,MenuCode,DocumentID,InstanceID DESC);
END;

COMMIT;
