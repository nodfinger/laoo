SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF EXISTS(SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.TDSTApprovalPatternCatalog') AND name=N'CK_ApprovalPatternCatalog_Type')
 ALTER TABLE dbo.TDSTApprovalPatternCatalog DROP CONSTRAINT CK_ApprovalPatternCatalog_Type;
ALTER TABLE dbo.TDSTApprovalPatternCatalog WITH CHECK ADD CONSTRAINT CK_ApprovalPatternCatalog_Type
 CHECK (PatternType IN ('MANUAL','LEVEL','POSITION','SPECIFIC','SPECIAL'));
IF OBJECT_ID(N'dbo.TDSTSpecialApprovalSegment', N'U') IS NULL
BEGIN
 CREATE TABLE dbo.TDSTSpecialApprovalSegment (
  CompanyID bigint NOT NULL,
  PatternCode nvarchar(50) NOT NULL,
  SegmentNo int NOT NULL,
  SegmentType varchar(10) NOT NULL,
  LevelsUp int NULL,
  ApprovalCondition varchar(3) NOT NULL DEFAULT 'ANY',
  CONSTRAINT PK_SpecialApprovalSegment PRIMARY KEY (CompanyID, PatternCode, SegmentNo),
  CONSTRAINT FK_SpecialApprovalSegment_Pattern FOREIGN KEY (CompanyID, PatternCode)
   REFERENCES dbo.TDSTApprovalPatternCatalog(CompanyID, PatternCode) ON DELETE CASCADE,
  CONSTRAINT CK_SpecialApprovalSegment_Number CHECK (SegmentNo > 0),
  CONSTRAINT CK_SpecialApprovalSegment_Condition CHECK (ApprovalCondition IN ('ANY','ALL')),
  CONSTRAINT CK_SpecialApprovalSegment_Type CHECK (
   (SegmentType = 'LEVEL' AND LevelsUp IS NOT NULL AND LevelsUp > 0) OR
   (SegmentType IN ('POSITION', 'EMPLOYEE') AND LevelsUp IS NULL))
 );
 CREATE TABLE dbo.TDSTSpecialApprovalPosition (
  CompanyID bigint NOT NULL, PatternCode nvarchar(50) NOT NULL, SegmentNo int NOT NULL,
  PositionCode nvarchar(50) NOT NULL, ItemOrder int NOT NULL,
  CONSTRAINT PK_SpecialApprovalPosition PRIMARY KEY (CompanyID, PatternCode, SegmentNo, PositionCode),
  CONSTRAINT UQ_SpecialApprovalPosition_Order UNIQUE (CompanyID, PatternCode, SegmentNo, ItemOrder),
  CONSTRAINT FK_SpecialApprovalPosition_Segment FOREIGN KEY (CompanyID, PatternCode, SegmentNo)
   REFERENCES dbo.TDSTSpecialApprovalSegment(CompanyID, PatternCode, SegmentNo) ON DELETE CASCADE
 );
 CREATE TABLE dbo.TDSTSpecialApprovalEmployee (
  CompanyID bigint NOT NULL, PatternCode nvarchar(50) NOT NULL, SegmentNo int NOT NULL,
  EmployeeID bigint NOT NULL, ItemOrder int NOT NULL,
  CONSTRAINT PK_SpecialApprovalEmployee PRIMARY KEY (CompanyID, PatternCode, SegmentNo, EmployeeID),
  CONSTRAINT UQ_SpecialApprovalEmployee_Order UNIQUE (CompanyID, PatternCode, SegmentNo, ItemOrder),
  CONSTRAINT FK_SpecialApprovalEmployee_Segment FOREIGN KEY (CompanyID, PatternCode, SegmentNo)
   REFERENCES dbo.TDSTSpecialApprovalSegment(CompanyID, PatternCode, SegmentNo) ON DELETE CASCADE
 );
END;
COMMIT;
