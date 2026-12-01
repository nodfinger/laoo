using System.Text.Json;
using Microsoft.Data.SqlClient;

var root = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../"));
using var config = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(root, "laoo_api", "local.json")));
var connectionString = Environment.GetEnvironmentVariable("LAOO_CONNECTION_STRING") ?? config.RootElement.GetProperty("ConnectionStrings").GetProperty("LaooDatabase").GetString();
await using var db = new SqlConnection(connectionString);
await db.OpenAsync();
if(args.Contains("--menu-policy")) {await MenuPolicyChecks.Run(db);return;}
await using var tx = (SqlTransaction)await db.BeginTransactionAsync();
try
{
    foreach (var file in new[] { "20261122120000_LAOO_external_services.sql", "20261122123000_LAOO_immediate_approval.sql", "20261122130000_LAOO_menu_immediate_approval.sql" })
    {
        var sql = await File.ReadAllTextAsync(Path.Combine(root, "database", "migrations", file));
        await using var command = new SqlCommand(sql, db, tx) { CommandTimeout = 30 };
        await command.ExecuteNonQueryAsync();
        Console.WriteLine($"Validated in rolled-back transaction: {file}");
    }
}
finally
{
    await tx.RollbackAsync();
}
