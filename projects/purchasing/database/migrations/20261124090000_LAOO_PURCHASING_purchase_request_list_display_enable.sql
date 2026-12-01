SET NOCOUNT ON;
SET XACT_ABORT ON;

/* Keep the purchase-request screen available in the personal list-order dialog.
   This is idempotent so installations that already applied the original
   registration receive the same final state without duplicate data. */
IF NOT EXISTS (
    SELECT 1
    FROM dbo.TDADMainMenu
    WHERE MenuCode = N'69002'
      AND ScreenType = 4
      AND IsActive = 1
)
    THROW 54511, N'Purchase request menu is missing or has changed.', 1;

UPDATE dbo.TDADMainMenu
SET MenuName = N'ใบแจ้งความต้องการสินค้า',
    IsVisible = 1,
    AllowListDisplaySettings = 1,
    UpdateDate = SYSUTCDATETIME()
WHERE MenuCode = N'69002'
  AND ScreenType = 4;
