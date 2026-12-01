using System.Security.Claims;
using Microsoft.Data.SqlClient;

namespace LaooApi.Services.Assistant;

public static class IntentAudit
{
    public static async Task Write(IConfiguration config, ClaimsPrincipal user, string phase, string skills, string method, string outcome, CancellationToken token)
    {
        await using var db = new SqlConnection(config.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        await using var command = new SqlCommand("""
            INSERT dbo.TDADAiIntentAudit(CompanyID,UserID,Phase,Skills,Method,Model,EmbeddingModel,Outcome)
            VALUES(@company,@user,@phase,@skills,@method,@model,@embedding,@outcome)
            """,db);
        command.Parameters.AddWithValue("@company", AiChatSettingsStore.CompanyId(user)!.Value);
        command.Parameters.AddWithValue("@user",long.Parse(user.FindFirst("user_id")!.Value));
        command.Parameters.AddWithValue("@phase",phase);
        command.Parameters.AddWithValue("@skills",skills);
        command.Parameters.AddWithValue("@method",method);
        command.Parameters.AddWithValue("@model",(object?)config["Assistant:Model"]??DBNull.Value);
        command.Parameters.AddWithValue("@embedding",(object?)config["Assistant:EmbeddingModel"]??DBNull.Value);
        command.Parameters.AddWithValue("@outcome",outcome);
        await command.ExecuteNonQueryAsync(token);
    }
}
