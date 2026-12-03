SET XACT_ABORT ON;
IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'70002' AND ScreenType=4)
    THROW 54250, N'Legal document request menu is missing or has an unexpected screen type.', 1;
UPDATE dbo.TDADMainMenu
SET RunData=1
WHERE MenuCode=N'70002' AND ISNULL(RunData,0)<>1;
