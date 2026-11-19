SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'65003' AND RouteName=N'availabilitySecurityTypes') THROW 54420,N'Availability menu not found',1;
UPDATE dbo.TDADMainMenu SET MenuName=N'ประเภทAvailability',UpdateDate=SYSUTCDATETIME() WHERE MenuCode=N'65003';
UPDATE p SET ScreenNameTH=N'ประเภทAvailability'
FROM dbo.TDADPermission p JOIN dbo.TDADProject project ON project.ProjectID=p.ProjectID
WHERE p.ScreenCode=N'65003' AND project.ProjectCode=N'LAOO_MY';
COMMIT;
