SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode='28007' AND ScreenType=1)
    THROW 52353, N'ไม่พบเมนูปฏิทินวันหยุดที่ต้องการเปลี่ยนชื่อ', 1;

UPDATE dbo.TDADMainMenu
SET MenuName=N'ปฏิทินวันหยุด', UpdateDate=SYSDATETIME()
WHERE MenuCode='28007' AND MenuName<>N'ปฏิทินวันหยุด';
