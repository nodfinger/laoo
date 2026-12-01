SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (
    SELECT 1
    FROM dbo.TDADMainMenu
    WHERE MenuCode = N'69002'
      AND ScreenType = 4
      AND IsActive = 1
      AND IsVisible = 1
)
    THROW 54520, N'Purchase request menu is missing or has changed.', 1;

UPDATE dbo.TDADMainMenu
SET RequiresApproval = 1,
    UpdateDate = SYSUTCDATETIME()
WHERE MenuCode = N'69002';
