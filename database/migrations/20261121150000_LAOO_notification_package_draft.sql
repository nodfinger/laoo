SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_NOTIFICATION' AND IsActive=1);
IF @project IS NULL THROW 54420,N'Notification project unavailable',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectPackage WHERE ProjectID=@project AND PackageCode=N'STANDARD')
 INSERT dbo.TDADProjectPackage(ProjectID,PackageCode,PackageNameTH,PackageNameEN,TierCode,BillingCycle,Price,CurrencyCode,TrialDays,SortOrder,IsActive)
 VALUES(@project,N'STANDARD',N'มาตรฐาน (รอกำหนดราคา)',N'Standard (pricing pending)',N'STANDARD',N'MONTHLY',0,N'THB',0,10,0);
DECLARE @package bigint=(SELECT PackageID FROM dbo.TDADProjectPackage WHERE ProjectID=@project AND PackageCode=N'STANDARD');
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature WHERE PackageID=@package AND FeatureCode=N'NOTIFICATION_SYSTEM')
 INSERT dbo.TDADProjectPackageFeature(PackageID,FeatureCode,IsEnabled) VALUES(@package,N'NOTIFICATION_SYSTEM',1);
COMMIT;
