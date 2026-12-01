SET NOCOUNT ON;
UPDATE dbo.TDADMainMenu
SET AllowDataAccessSettings = 1,
    UpdateDate = SYSUTCDATETIME()
WHERE MenuCode = N'69002' AND ISNULL(AllowDataAccessSettings, 0) = 0;
