using System.Data;
using System.Data.Common;

namespace Laoo.Shared.Contracts;

public static class CompanyApprovalAvailability
{
    public static async Task<bool> IsEnabledAsync(DbConnection db,DbTransaction? transaction,long companyId,string menuCode,CancellationToken token,bool includeDisabledMenu=false)
    {
        await using var q=db.CreateCommand();q.Transaction=transaction;
        q.CommandText="""
SELECT CAST(CASE WHEN EXISTS (
 SELECT 1 FROM dbo.TDSTCompanySetUp C
 JOIN dbo.TDADProject P ON P.ProjectCode=N'LAOO_APPROVAL' AND P.IsActive=1
 JOIN dbo.TDADCompanyProject CP ON CP.ProjectID=P.ProjectID AND CP.CompanyID=C.CompanyID AND CP.PartnerID=C.PartnerID AND CP.IsEnabled=1 AND (CP.StartDate IS NULL OR CP.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CP.ExpireDate IS NULL OR CP.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
 JOIN dbo.TDADCompanyProjectSubscription S ON S.CompanyID=C.CompanyID AND S.PartnerID=C.PartnerID AND S.ProjectID=P.ProjectID AND S.IsCurrent=1 AND S.StatusCode IN (N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=P.ProjectID AND PK.IsActive=1
 JOIN dbo.TDADProjectPackageFeature PF ON PF.PackageID=PK.PackageID AND PF.FeatureCode=N'APPROVAL_SYSTEM' AND PF.IsEnabled=1
 JOIN dbo.TDADCompanyFeature CF ON CF.CompanyID=C.CompanyID AND CF.PartnerID=C.PartnerID AND CF.ProjectID=P.ProjectID AND CF.FeatureCode=N'APPROVAL_SYSTEM' AND CF.IsEnabled=1 AND (CF.StartDate IS NULL OR CF.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CF.ExpireDate IS NULL OR CF.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
 JOIN dbo.TDADFeature F ON F.FeatureCode=CF.FeatureCode AND F.IsActive=1
 JOIN dbo.TDADMainMenu M ON M.MenuCode=@menu AND M.IsActive=1 AND M.RequiresApproval=1
 LEFT JOIN dbo.TDSTMenuApprovalSwitch SW ON SW.CompanyID=C.CompanyID AND SW.MenuCode=M.MenuCode
 WHERE C.CompanyID=@company AND C.IsActive=1 AND (@includeDisabledMenu=1 OR ISNULL(SW.IsEnabled,1)=1)
) THEN 1 ELSE 0 END AS bit);
""";
        var company=q.CreateParameter();company.ParameterName="@company";company.DbType=DbType.Int64;company.Value=companyId;q.Parameters.Add(company);
        var menu=q.CreateParameter();menu.ParameterName="@menu";menu.DbType=DbType.String;menu.Value=menuCode;q.Parameters.Add(menu);
        var include=q.CreateParameter();include.ParameterName="@includeDisabledMenu";include.DbType=DbType.Boolean;include.Value=includeDisabledMenu;q.Parameters.Add(include);
        return Convert.ToBoolean(await q.ExecuteScalarAsync(token));
    }
}
