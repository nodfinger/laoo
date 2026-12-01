SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (
    SELECT 1 FROM dbo.TDADMainMenu
    WHERE MenuCode=N'69002' AND ScreenType=4 AND IsActive=1
)
    THROW 54513,N'Purchase request menu 69002 is missing or inactive.',1;

UPDATE dbo.TDADMainMenu
SET MenuName=N'ใบแจ้งความต้องการสินค้า',
    IsVisible=1,
    RunData=1,
    AllowListDisplaySettings=1,
    UpdateDate=SYSUTCDATETIME()
WHERE MenuCode=N'69002' AND ScreenType=4;
