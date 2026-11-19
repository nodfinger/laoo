IF EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'66002' AND RouteName<>N'mySystemPurchase')
    THROW 54001, N'Menu 66002 does not match the purchase placeholder.', 1;

UPDATE dbo.TDADMainMenu
SET IsVisible=0, IsActive=0
WHERE MenuCode=N'66002' AND RouteName=N'mySystemPurchase'
  AND (IsVisible<>0 OR IsActive<>0);
