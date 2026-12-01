SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @skills TABLE(code nvarchar(100), name nvarchar(100), description nvarchar(400), examples nvarchar(max));
INSERT @skills VALUES
(N'meeting.book',N'จองห้องประชุม',N'สร้างรายการจองห้องใหม่และตรวจทานก่อนบันทึก',N'["จองห้องประชุม","ขอใช้ห้องสำหรับประชุมทีม","ล็อกห้องให้หน่อย","!มีห้องว่างไหม"]'),
(N'meeting.reschedule',N'เปลี่ยนเวลาการจอง',N'เลื่อนวันหรือเวลาของรายการจองห้องเดิม',N'["เปลี่ยนเวลาประชุม","เลื่อนนัดห้องที่จองไว้","ขยับเวลาจองเดิม","!จองห้องใหม่"]'),
(N'meeting.cancel',N'ยกเลิกการจอง',N'ยกเลิกรายการจองห้องประชุมที่มีอยู่',N'["ยกเลิกการจองห้อง","ถอนการจองห้องประชุม","คืนห้องที่จองไว้ล่วงหน้า","!อย่ายกเลิกห้อง"]');
INSERT dbo.TDADAiCapability(CapabilityCode,NameTH,DescriptionTH,ProjectCode)
SELECT code,name,description,N'LAOO_MEETING' FROM @skills S WHERE NOT EXISTS(SELECT 1 FROM dbo.TDADAiCapability X WITH(UPDLOCK,HOLDLOCK) WHERE X.CapabilityCode=S.code);
INSERT dbo.TDADAiCapabilityCompany(CompanyID,CapabilityCode,IsEnabled,ExamplesJson)
SELECT C.CompanyID,S.code,0,S.examples FROM dbo.TDSTCompanySetUp C CROSS JOIN @skills S
WHERE C.OwnerType=N'C' AND C.IsActive=1 AND NOT EXISTS(SELECT 1 FROM dbo.TDADAiCapabilityCompany X WITH(UPDLOCK,HOLDLOCK) WHERE X.CompanyID=C.CompanyID AND X.CapabilityCode=S.code);
IF OBJECT_ID(N'dbo.TDADAiIntentAudit',N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDADAiIntentAudit(
        AuditID bigint IDENTITY PRIMARY KEY, CompanyID bigint NOT NULL, UserID bigint NOT NULL,
        OccurredAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(), Phase varchar(24) NOT NULL,
        Skills nvarchar(1000) NOT NULL, Method nvarchar(64) NOT NULL, Model nvarchar(160) NULL,
        EmbeddingModel nvarchar(160) NULL, Outcome nvarchar(64) NOT NULL);
    CREATE INDEX IX_AiIntentAudit_CompanyTime ON dbo.TDADAiIntentAudit(CompanyID,OccurredAt);
END;
COMMIT;
