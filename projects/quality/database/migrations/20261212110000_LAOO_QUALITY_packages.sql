SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @Project bigint = (SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_QUALITY');
IF @Project IS NULL THROW 58806,N'LAOO_QUALITY not found',1;

DECLARE @Packages TABLE(Code nvarchar(50), Name nvarchar(150), Tier nvarchar(50), Cycle nvarchar(50), SortOrder int);
INSERT @Packages VALUES
(N'FREE',N'ฟรี',N'FREE',N'NONE',10),
(N'STANDARD',N'มาตรฐาน',N'STANDARD',N'MONTHLY',20),
(N'ENTERPRISE',N'องค์กร',N'ENTERPRISE',N'YEARLY',30);

INSERT dbo.TDADProjectPackage(ProjectID,PackageCode,PackageNameTH,TierCode,BillingCycle,SortOrder,IsActive)
SELECT @Project,P.Code,P.Name,P.Tier,P.Cycle,P.SortOrder,1
FROM @Packages P
WHERE NOT EXISTS (SELECT 1 FROM dbo.TDADProjectPackage E WHERE E.ProjectID=@Project AND E.PackageCode=P.Code);

UPDATE PK SET SortOrder=P.SortOrder
FROM dbo.TDADProjectPackage PK JOIN @Packages P ON P.Code=PK.PackageCode
WHERE PK.ProjectID=@Project;

INSERT dbo.TDADProjectPackageFeature(PackageID,FeatureCode,IsEnabled)
SELECT PK.PackageID, F.FeatureCode, F.IsEnabled
FROM dbo.TDADProjectPackage PK
JOIN dbo.TDADProjectPackage Standard ON Standard.ProjectID=PK.ProjectID AND Standard.PackageCode=N'STANDARD'
JOIN dbo.TDADProjectPackageFeature F ON F.PackageID=Standard.PackageID
WHERE PK.ProjectID=@Project AND NOT EXISTS
  (SELECT 1 FROM dbo.TDADProjectPackageFeature Existing WHERE Existing.PackageID=PK.PackageID AND Existing.FeatureCode=F.FeatureCode);
