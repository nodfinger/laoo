namespace Laoo.Shared.Contracts;

public static class ImmediateApprovalPolicy
{
    public static bool ShouldApprove(bool approvalEnabled, bool requesterSelected, long ownerUserId, long actingUserId) =>
        approvalEnabled && requesterSelected && ownerUserId > 0 && ownerUserId == actingUserId;

    public static async Task<bool> IsSelectedAsync(System.Data.Common.DbConnection db, System.Data.Common.DbTransaction? tx, long companyId, string menuCode, long userId, CancellationToken token)
    {
        if (companyId <= 0 || userId <= 0 ||
            !await CompanyApprovalAvailability.IsEnabledAsync(db, tx, companyId, menuCode, token)) return false;
        await using var q = db.CreateCommand();
        q.Transaction = tx;
        q.CommandText = """
SELECT CASE WHEN EXISTS (SELECT 1 FROM dbo.TDSTMenuImmediateApprovalEmployee I
JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=I.CompanyID AND UE.EmployeeID=I.EmployeeID AND UE.IsActive=1
JOIN dbo.TDADEmployee E ON E.CompanyID=I.CompanyID AND E.EmployeeID=I.EmployeeID AND E.IsActive=1
LEFT JOIN dbo.TDSTMenuApprovalSwitch S ON S.CompanyID=I.CompanyID AND S.MenuCode=I.MenuCode
WHERE I.CompanyID=@company AND I.MenuCode=@menu AND UE.UserID=@user AND COALESCE(S.IsEnabled,1)=1) THEN 1 ELSE 0 END
""";
        foreach (var (name, value) in new (string, object)[] { ("@company", companyId), ("@menu", menuCode), ("@user", userId) }) {
            var p = q.CreateParameter(); p.ParameterName = name; p.Value = value; q.Parameters.Add(p);
        }
        return Convert.ToInt32(await q.ExecuteScalarAsync(token)) == 1;
    }
}
