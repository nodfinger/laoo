using System.Data.Common;
using System.Text.Json;

namespace Laoo.Shared.Contracts;

/// <summary>Call after authorizing the current document action. Pass the document transaction on submission.</summary>
public static class PaperlessFormRules
{
    public sealed record Effective(string Title, MenuDataAccessRule? Access, bool ApprovalEnabled, string? PatternCode);

    public static async Task<Effective?> ReadAsync(DbConnection db, DbTransaction? transaction,
        long companyId, long formId, string action, CancellationToken token)
    {
        const string menu = "82002";
        using var command = db.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = """
            SELECT F.Title, A.PolicyJson, COALESCE(JSON_VALUE(P.PolicyJson,'$.PatternCode'), M.PatternCode)
            FROM dbo.TDPLForm F
            LEFT JOIN dbo.TDSTFormPolicy A ON A.CompanyID=F.CompanyID AND A.FormID=F.FormID
                AND A.MenuCode='82002' AND A.PolicyKind='access'
            LEFT JOIN dbo.TDSTFormPolicy P ON P.CompanyID=F.CompanyID AND P.FormID=F.FormID
                AND P.MenuCode='82002' AND P.PolicyKind='approval'
            LEFT JOIN dbo.TDSTMenuApprovalAssignment M ON M.CompanyID=F.CompanyID AND M.MenuCode='82002'
            WHERE F.CompanyID=@company AND F.FormID=@form AND F.IsDeleted=0
            """;
        foreach (var (name,value) in new[] { ("@company",companyId), ("@form",formId) })
        {
            var parameter = command.CreateParameter();
            parameter.ParameterName = name;
            parameter.Value = value;
            command.Parameters.Add(parameter);
        }
        string title;
        string? accessJson, pattern;
        await using (var reader = await command.ExecuteReaderAsync(token))
        {
            if (!await reader.ReadAsync(token)) return null;
            title = reader.GetString(0);
            accessJson = reader.IsDBNull(1) ? null : reader.GetString(1);
            pattern = reader.IsDBNull(2) ? null : reader.GetString(2);
        }
        var rule = await MenuDataAccessResolver.ReadRuleAsync(db,transaction,companyId,menu,action,token);
        if (rule is not null && accessJson is not null)
        {
            using var document = JsonDocument.Parse(accessJson);
            var access = document.RootElement.GetProperty("Access");
            var prefix = action switch { "VIEW"=>"View", "EDIT"=>"Edit", "DELETE"=>"Delete", _=>throw new ArgumentOutOfRangeException(nameof(action)) };
            var scope = access.GetProperty(prefix+"Scope").GetString();
            if (scope is not ("SELF" or "DEPARTMENT" or "DIVISION" or "ALL"))
                throw new InvalidOperationException("Invalid form access scope.");
            bool Flag(string key,bool fallback=false) =>
                access.TryGetProperty(prefix+key,out var v) && v.ValueKind != JsonValueKind.Null ? v.GetBoolean() : fallback;
            rule = new(scope,scope is not ("SELF" or "DIVISION") && Flag("Head"),
                scope!="SELF" && Flag("Manager"),scope!="SELF" && Flag("Staff",true),Flag("ExcludeSupervisorOwned"));
        }
        var enabled = await CompanyApprovalAvailability.IsEnabledAsync(db,transaction,companyId,menu,token);
        return new(title,rule,enabled,enabled ? pattern : null);
    }
}
