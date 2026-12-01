using System.Data.Common;

namespace Laoo.Shared.Contracts;

/// <summary>Checks the configured purchasing organization using the user's active employee record.</summary>
public static class PurchasingOrganizationScope
{
    public static async Task<bool> IsMemberAsync(DbConnection db, DbTransaction? transaction,
        long companyId, long userId, CancellationToken cancellationToken)
    {
        await using var command = db.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = """
SELECT CASE WHEN EXISTS (
 SELECT 1 FROM dbo.TDAPPurchasePrimaryOrganization div
 JOIN dbo.TDADUser U ON U.CompanyID=div.CompanyID AND U.UserID=@user AND U.IsActive=1
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=U.CompanyID AND UE.UserID=U.UserID AND UE.IsActive=1
 JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1
 WHERE div.CompanyID=@company AND div.UnitType='DIV' AND E.DivisionOrgUnitID=div.OrgUnitID
 AND (NOT EXISTS (SELECT 1 FROM dbo.TDAPPurchasePrimaryOrganization d WHERE d.CompanyID=div.CompanyID AND d.UnitType='DEP')
      OR EXISTS (SELECT 1 FROM dbo.TDAPPurchasePrimaryOrganization d WHERE d.CompanyID=div.CompanyID AND d.UnitType='DEP' AND d.OrgUnitID=E.DepartmentOrgUnitID))
) THEN 1 ELSE 0 END
""";
        foreach (var (name, value) in new[] { ("@company", companyId), ("@user", userId) })
        {
            var parameter = command.CreateParameter(); parameter.ParameterName = name; parameter.Value = value;
            command.Parameters.Add(parameter);
        }
        return Convert.ToInt32(await command.ExecuteScalarAsync(cancellationToken)) == 1;
    }
}
