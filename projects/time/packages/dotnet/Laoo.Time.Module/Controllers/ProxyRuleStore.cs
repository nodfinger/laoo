using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

internal static class ProxyRuleStore
{
    private static readonly string[] Codes = ["LEAVE_HR","LEAVE_ADMIN","TIME_HR","TIME_REVIEW","TIME_ADMIN"];
    internal static bool Valid(Dictionary<string,int> rules) =>
        rules.Count == Codes.Length && Codes.All(code => rules.TryGetValue(code, out var mode) && mode is >= 0 and <= 2);

    internal static async Task<Dictionary<string,int>> Load(SqlConnection db, SqlTransaction? tx, long company, DateOnly date, CancellationToken token)
    {
        using var cmd = new SqlCommand("""
            SELECT RuleCode,ApprovalMode FROM (
              SELECT RuleCode,ApprovalMode,ROW_NUMBER() OVER(PARTITION BY RuleCode ORDER BY EffectiveFrom DESC) AS seq
              FROM dbo.TDTMProxyRule WHERE CompanyID=@company AND EffectiveFrom<=@date
            ) versions WHERE seq=1
            """, db,tx);
        cmd.Parameters.AddWithValue("@company",company);
        cmd.Parameters.AddWithValue("@date",date.ToDateTime(TimeOnly.MinValue));
        using var reader = await cmd.ExecuteReaderAsync(token);
        var result = new Dictionary<string,int>();
        while (await reader.ReadAsync(token)) result.Add(reader.GetString(0),reader.GetByte(1));
        return result;
    }

    internal static async Task Save(SqlConnection db, SqlTransaction tx, long company, DateOnly date, Dictionary<string,int> rules, CancellationToken token)
    {
        foreach (var code in Codes)
        {
            using var cmd = new SqlCommand("""
                UPDATE dbo.TDTMProxyRule SET ApprovalMode=@mode WHERE CompanyID=@company AND RuleCode=@code AND EffectiveFrom=@date;
                IF @@ROWCOUNT=0 INSERT dbo.TDTMProxyRule(CompanyID,RuleCode,EffectiveFrom,ApprovalMode) VALUES(@company,@code,@date,@mode);
                """, db,tx);
            cmd.Parameters.AddWithValue("@company",company);
            cmd.Parameters.AddWithValue("@date",date.ToDateTime(TimeOnly.MinValue));
            cmd.Parameters.AddWithValue("@code",code);
            cmd.Parameters.AddWithValue("@mode",rules[code]);
            await cmd.ExecuteNonQueryAsync(token);
        }
    }

    internal static string ResponsibleEmployeeSql(string employee, string company, string user) => $"""
EXISTS (
              SELECT 1 FROM dbo.TDADEmployee target
              JOIN dbo.TDTMResponsibility R ON R.CompanyID=target.CompanyID AND R.RequesterDivisionID=target.DivisionOrgUnitID
              JOIN dbo.TDADEmployee actor ON actor.CompanyID=R.CompanyID AND actor.DivisionOrgUnitID=R.ResponsibleDivisionID AND actor.IsActive=1
              JOIN dbo.TDADUserEmployee link ON link.CompanyID=actor.CompanyID AND link.EmployeeID=actor.EmployeeID AND link.IsActive=1
              WHERE target.EmployeeID={employee} AND target.CompanyID={company} AND link.UserID={user}
              AND (NOT EXISTS(SELECT 1 FROM dbo.TDTMResponsibilityDepartment D WHERE D.CompanyID=R.CompanyID AND D.RequesterDivisionID=R.RequesterDivisionID)
                OR EXISTS(SELECT 1 FROM dbo.TDTMResponsibilityDepartment D WHERE D.CompanyID=R.CompanyID AND D.RequesterDivisionID=R.RequesterDivisionID AND D.DepartmentID=actor.DepartmentOrgUnitID))
            )
""";

    internal static async Task<int?> Resolve(SqlConnection db, SqlTransaction? tx, long company, long user, long employee, DateOnly date, string process, CancellationToken token)
    {
        var rules = await Load(db,tx,company,date,token);
        if (rules.Count == 0) return null;
        using var cmd = new SqlCommand($"""
            SELECT CASE WHEN U.IsCompanyAdmin=1 THEN 'ADMIN' WHEN {ResponsibleEmployeeSql("@employee","U.CompanyID","U.UserID")} THEN 'HR' END FROM dbo.TDADUser U WHERE U.CompanyID=@company AND U.UserID=@user AND U.IsActive=1
            """,db,tx);
        cmd.Parameters.AddWithValue("@company",company);
        cmd.Parameters.AddWithValue("@user",user);
        cmd.Parameters.AddWithValue("@employee",employee);
        var role = await cmd.ExecuteScalarAsync(token) as string;
        if (process == "REVIEW") return role switch
        {
            "ADMIN" => rules.GetValueOrDefault("TIME_ADMIN"),
            "HR" => rules.GetValueOrDefault("TIME_REVIEW"),
            _ => 0,
        };
        return rules.GetValueOrDefault(process + "_" + role);
    }
}
