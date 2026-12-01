SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode='27001' AND ScreenType=1)
    THROW 52354, N'ไม่พบเมนูกะทำงานที่ต้องการเปลี่ยนชื่อ', 1;

UPDATE dbo.TDADMainMenu
SET MenuName=N'กะทำงาน', UpdateDate=SYSDATETIME()
WHERE MenuCode='27001' AND MenuName<>N'กะทำงาน';
