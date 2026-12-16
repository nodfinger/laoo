using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.Data.SqlClient;

var options = RunnerOptions.Parse(args);
if (options.ValidateOnly && string.IsNullOrWhiteSpace(options.MigrationId))
    throw new ArgumentException("--validate-only requires --migration.");
var root = Path.GetFullPath(options.Root);
var migrationDirectory = ResolveMigrationDirectory(root, options.ProjectCode);
var files = Directory.Exists(migrationDirectory)
    ? Directory.GetFiles(migrationDirectory, "*.sql").Order().ToArray()
    : [];
if (!string.IsNullOrWhiteSpace(options.MigrationId))
{
    files = files.Where(file => string.Equals(
        Path.GetFileNameWithoutExtension(file), options.MigrationId,
        StringComparison.OrdinalIgnoreCase)).ToArray();
    if (files.Length != 1)
        throw new InvalidOperationException($"Migration not found: {options.MigrationId}");
}

ValidateFileNames(files, options.ProjectCode);
if (options.DryRun)
{
    Console.WriteLine($"Project: {options.ProjectCode}");
    Console.WriteLine($"Migration directory: {migrationDirectory}");
    foreach (var file in files) Console.WriteLine(Path.GetFileName(file));
    Console.WriteLine($"Pending candidates: {files.Length}");
    return;
}

var connectionString = Environment.GetEnvironmentVariable("LAOO_CONNECTION_STRING")
    ?? ReadConnectionString(Path.Combine(root, "laoo_api", "local.json"));
if (string.IsNullOrWhiteSpace(connectionString))
    throw new InvalidOperationException(
        "Set LAOO_CONNECTION_STRING or configure ConnectionStrings:LaooDatabase in laoo_api/local.json.");

await using var connection = new SqlConnection(connectionString);
await connection.OpenAsync();
await BootstrapLedger(connection, Path.Combine(root, "database", "MIGRATION_LEDGER_SCHEMA.sql"));

foreach (var file in files)
{
    var migrationId = Path.GetFileNameWithoutExtension(file);
    // Git may materialize SQL files with LF or CRLF on Windows. Normalize
    // line endings so an unchanged migration keeps the same checksum.
    var sql = (await File.ReadAllTextAsync(file, Encoding.UTF8))
        .Replace("\r\n", "\n", StringComparison.Ordinal)
        .Replace('\r', '\n');
    if (options.ValidateOnly && Regex.IsMatch(sql, @"\b(?:COMMIT|ROLLBACK|BEGIN\s+TRAN(?:SACTION)?|CREATE|ALTER|DROP|TRUNCATE|EXEC(?:UTE)?)\b", RegexOptions.IgnoreCase))
        throw new InvalidOperationException("Validate-only supports data-only migrations without DDL, EXEC, or transaction-control statements.");
    var checksum = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(sql)));
    await ApplyMigration(connection, migrationId, options.ProjectCode, checksum, sql, options.AppliedBy, options.ValidateOnly);
}

static string ResolveMigrationDirectory(string root, string projectCode) =>
    projectCode switch
    {
        "LAOO" => Path.Combine(root, "database", "migrations"),
        "LAOO_SERVICE" => Path.Combine(root, "projects", "service", "database", "migrations"),
        "LAOO_MEETING" => Path.Combine(root, "projects", "meeting", "database", "migrations"),
        "LAOO_VISITOR" => Path.Combine(root, "projects", "visitor", "database", "migrations"),
        "LAOO_TIME" => Path.Combine(root, "projects", "time", "database", "migrations"),
        "LAOO_TRAINING" => Path.Combine(root, "projects", "training", "database", "migrations"),
        "LAOO_GATE_PASS" => Path.Combine(root, "projects", "gate_pass", "database", "migrations"),
        "LAOO_5S" => Path.Combine(root, "projects", "five_s", "database", "migrations"),
        "LAOO_SURVEY" => Path.Combine(root, "projects", "survey", "database", "migrations"),
        "LAOO_EXPENSE" => Path.Combine(root, "projects", "expense", "database", "migrations"),
        "LAOO_PROJECT" => Path.Combine(root, "projects", "project", "database", "migrations"),
        "LAOO_DOCUMENT" => Path.Combine(root, "projects", "document_control", "database", "migrations"),
        "LAOO_INTRANET" => Path.Combine(root, "projects", "intranet", "database", "migrations"),
        "LAOO_PURCHASING" => Path.Combine(root, "projects", "purchasing", "database", "migrations"),
        "LAOO_QUALITY" => Path.Combine(root, "projects", "quality", "database", "migrations"),
        "LAOO_PAPERLESS" => Path.Combine(root, "projects", "paperless", "database", "migrations"),
        "LAOO_SAP_PMS" => Path.Combine(root, "projects", "sap_pms", "database", "migrations"),
        "LAOO_VOTE" => Path.Combine(root, "projects", "vote", "database", "migrations"),
        "LAOO_POS" => Path.Combine(root, "projects", "pos", "database", "migrations"),
        "LAOO_SALES" => Path.Combine(root, "projects", "sales", "database", "migrations"),
        "LAOO_EVALUATION" => Path.Combine(root, "projects", "evaluation", "database", "migrations"),
        "LAOO_KNOWLEDGE" => Path.Combine(root, "projects", "knowledge", "database", "migrations"),
        "LAOO_MEMO" => Path.Combine(root, "projects", "memo", "database", "migrations"),
        "LAOO_PROVIDER" => Path.Combine(root, "projects", "provider", "database", "migrations"),
        "LAOO_SCHOOL" => Path.Combine(root, "projects", "school", "database", "migrations"),
        "LAOO_SCHOOL_FOOD" => Path.Combine(root, "projects", "school_food", "database", "migrations"),
        "LAOO_SPORT" => Path.Combine(root, "projects", "sport", "database", "migrations"),
        "LAOO_PATROL" => Path.Combine(root, "projects", "patrol", "database", "migrations"),
        "LAOO_DIGITAL_CHECKLIST" => Path.Combine(root, "projects", "digital_checklist", "database", "migrations"),
        "LAOO_MARKET" => Path.Combine(root, "projects", "market", "database", "migrations"),
        "LAOO_RENTAL" => Path.Combine(root, "projects", "rental", "database", "migrations"),
        "LAOO_BOOKING" => Path.Combine(root, "projects", "booking", "database", "migrations"),
        "LAOO_PET" => Path.Combine(root, "projects", "pet", "database", "migrations"),
        "LAOO_SITE" => Path.Combine(root, "projects", "site", "database", "migrations"),
        _ => throw new ArgumentOutOfRangeException(nameof(projectCode), projectCode, "Unsupported ProjectCode"),
    };

static void ValidateFileNames(IEnumerable<string> files, string projectCode)
{
    var pattern = new Regex(
        $"^[0-9]{{14}}_{Regex.Escape(projectCode)}_[a-z0-9_]+\\.sql$",
        RegexOptions.CultureInvariant);
    foreach (var file in files)
        if (!pattern.IsMatch(Path.GetFileName(file)))
            throw new InvalidOperationException($"Invalid migration file name: {Path.GetFileName(file)}");
}

static string? ReadConnectionString(string path)
{
    if (!File.Exists(path)) return null;
    using var document = JsonDocument.Parse(File.ReadAllText(path));
    return document.RootElement.TryGetProperty("ConnectionStrings", out var section)
        && section.TryGetProperty("LaooDatabase", out var value)
            ? value.GetString()
            : null;
}

static async Task BootstrapLedger(SqlConnection connection, string path)
{
    if (!File.Exists(path))
        throw new FileNotFoundException("Migration ledger schema is missing.", path);
    await using var command = new SqlCommand(await File.ReadAllTextAsync(path), connection)
    {
        CommandTimeout = 120,
    };
    await command.ExecuteNonQueryAsync();
}

static async Task ApplyMigration(
    SqlConnection connection,
    string migrationId,
    string projectCode,
    string checksum,
    string sql,
    string appliedBy,
    bool validateOnly)
{
    await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync();
    try
    {
        await using (var lockCommand = new SqlCommand(
            "DECLARE @result int; " +
            "EXEC @result=sys.sp_getapplock @Resource=N'LAOO_SCHEMA_MIGRATION'," +
            "@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=60000; " +
            "SELECT @result;",
            connection,
            transaction))
        {
            if (Convert.ToInt32(await lockCommand.ExecuteScalarAsync()) < 0)
                throw new InvalidOperationException("Cannot acquire the LAOO schema migration lock.");
        }

        await using (var existing = new SqlCommand(
            "SELECT Checksum FROM dbo.TDSTSchemaMigration WITH (UPDLOCK,HOLDLOCK) WHERE MigrationID=@id;",
            connection,
            transaction))
        {
            existing.Parameters.AddWithValue("@id", migrationId);
            var recorded = Convert.ToString(await existing.ExecuteScalarAsync());
            if (!string.IsNullOrEmpty(recorded))
            {
                if (!string.Equals(recorded, checksum, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException($"Checksum changed for applied migration {migrationId}.");
                await transaction.CommitAsync();
                Console.WriteLine($"SKIP {migrationId}");
                return;
            }
        }

        foreach (var batch in Regex.Split(sql, @"^\s*GO\s*;?\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
        {
            if (string.IsNullOrWhiteSpace(batch)) continue;
            await using var command = new SqlCommand(batch, connection, transaction)
            {
                CommandTimeout = 300,
            };
            await command.ExecuteNonQueryAsync();
        }

        if (validateOnly)
        {
            await transaction.RollbackAsync();
            Console.WriteLine($"VALIDATED {migrationId} (rolled back)");
            return;
        }

        await using (var record = new SqlCommand(
            "INSERT dbo.TDSTSchemaMigration(MigrationID,ProjectCode,Checksum,AppliedUtc,AppliedBy,SourceMachine) " +
            "VALUES(@id,@project,@checksum,SYSUTCDATETIME(),@by,@machine);",
            connection,
            transaction))
        {
            record.Parameters.AddWithValue("@id", migrationId);
            record.Parameters.AddWithValue("@project", projectCode);
            record.Parameters.AddWithValue("@checksum", checksum);
            record.Parameters.AddWithValue("@by", appliedBy);
            record.Parameters.AddWithValue("@machine", Environment.MachineName);
            await record.ExecuteNonQueryAsync();
        }

        await transaction.CommitAsync();
        Console.WriteLine($"APPLY {migrationId}");
    }
    catch
    {
        await transaction.RollbackAsync();
        throw;
    }
}

internal sealed record RunnerOptions(
    string Root,
    string ProjectCode,
    string AppliedBy,
    string? MigrationId,
    bool DryRun,
    bool ValidateOnly)
{
    public static RunnerOptions Parse(string[] args)
    {
        string? Value(string name)
        {
            var index = Array.IndexOf(args, name);
            return index >= 0 && index + 1 < args.Length ? args[index + 1] : null;
        }

        var root = Value("--root") ?? Directory.GetCurrentDirectory();
        var project = (Value("--project") ?? throw new ArgumentException("--project is required"))
            .Trim().ToUpperInvariant();
        var appliedBy = Value("--applied-by")
            ?? Environment.UserName
            ?? "unknown";
        var migrationId = Value("--migration")?.Trim();
        return new RunnerOptions(root, project, appliedBy, migrationId, args.Contains("--dry-run"), args.Contains("--validate-only"));
    }
}
