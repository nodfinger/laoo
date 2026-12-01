SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;

IF OBJECT_ID(N'dbo.TDTMBranchHoliday',N'U') IS NULL
    THROW 52350, N'ต้องติดตั้งระบบวันหยุดสาขาก่อนลบเมนูเดิม', 1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode='28007' AND IsActive=1 AND IsVisible=1 AND ScreenType=1)
    THROW 52351, N'ไม่พบเมนูปฏิทินวันหยุดสาขาที่ใช้งานได้', 1;

IF EXISTS (SELECT 1 FROM dbo.TDSTMenuApprovalAssignment WHERE MenuCode IN ('28005','28006','28008'))
 OR EXISTS (SELECT 1 FROM dbo.TDSTPersonalApprovalStep WHERE MenuCode IN ('28005','28006','28008'))
    THROW 52352, N'เมนูวันหยุดเดิมมีการกำหนดอนุมัติ ต้องตรวจสอบก่อนลบ', 1;

DELETE FROM dbo.TDADRoleGroupPermission WHERE MenuCode IN ('28005','28006','28008');
DELETE FROM dbo.TDADProjectMenu WHERE MenuCode IN ('28005','28006','28008');
DELETE FROM dbo.TDADMainMenu WHERE MenuCode IN ('28005','28006','28008');

COMMIT;
