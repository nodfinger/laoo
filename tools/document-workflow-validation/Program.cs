using Laoo.Shared.Contracts;
using Microsoft.Data.SqlClient;
using System.Text.Json;

if (args.Contains("--purchasing-queue"))
{
    using var config = JsonDocument.Parse(File.ReadAllText("laoo_api/local.json"));
    await using var db = new SqlConnection(config.RootElement.GetProperty("ConnectionStrings").GetProperty("LaooDatabase").GetString());
    await db.OpenAsync();
    var controller = File.ReadAllText("projects/purchasing/packages/dotnet/Laoo.Purchasing.Module/Controllers/PurchasingRequestController.cs");
    var list = controller.IndexOf("Task<IActionResult> List(", StringComparison.Ordinal);
    var start = controller.IndexOf("const string sql = \"\"\"", list, StringComparison.Ordinal) + "const string sql = \"\"\"".Length;
    var end = controller.IndexOf("\"\"\";", start, StringComparison.Ordinal);
    var listSql = controller[start..end];
    var identities = new List<(long Company, long User)>();
    await using (var users = new SqlCommand("""
        SELECT U.CompanyID,U.UserID FROM dbo.TDADUser U WHERE U.IsActive=1
        AND EXISTS (SELECT 1 FROM dbo.TDAPPurchaseRequest R WHERE R.CompanyID=U.CompanyID)
        """, db))
    await using (var reader = await users.ExecuteReaderAsync())
        while (await reader.ReadAsync()) identities.Add((reader.GetInt64(0), reader.GetInt64(1)));
    int checkedLists = 0, visible = 0, hidden = 0;
    foreach (var (company, user) in identities)
    foreach (var queue in new[] { false, true })
    {
        var expected = new Dictionary<long, bool>();
        await using var reference = new SqlCommand("""
            SELECT RequestID, dbo.LaooMenuDataAccessAllowed(@company,@user,RequesterUserID,N'69002',N'VIEW'),
                dbo.LaooMenuDataAccessAllowed(@company,@user,RequesterUserID,N'69002',N'EDIT')
            FROM dbo.TDAPPurchaseRequest WHERE CompanyID=@company AND (@queue=0 OR StatusCode='APPROVED')
            """, db);
        reference.Parameters.AddWithValue("@company", company);
        reference.Parameters.AddWithValue("@user", user);
        reference.Parameters.AddWithValue("@queue", queue);
        await using (var reader = await reference.ExecuteReaderAsync())
            while (await reader.ReadAsync())
                if (reader.GetBoolean(1)) expected.Add(reader.GetInt64(0), reader.GetBoolean(2));
                else hidden++;
        await using var query = new SqlCommand("""
            DECLARE @approvedOnly bit=@queue,@ownOnly bit=0,@skip int=0,@take int=2147483647,
              @division bigint=NULL,@department bigint=NULL,@requester bigint=NULL,@search nvarchar(80)=NULL,@likeSearch nvarchar(80)=NULL;
            """ + listSql, db);
        query.Parameters.AddWithValue("@company", company);
        query.Parameters.AddWithValue("@user", user);
        query.Parameters.AddWithValue("@queue", queue);
        await using var rows = await query.ExecuteReaderAsync();
        var expectedCount = expected.Count;
        while (await rows.ReadAsync())
        {
            if (!expected.Remove(rows.GetInt64(0), out var editable) || editable != rows.GetBoolean(19))
                throw new Exception("Request visibility or delegated edit scope mismatch");
            using var tasks = JsonDocument.Parse(rows.GetString(27));
            foreach (var task in tasks.RootElement.EnumerateArray())
                if (task.GetProperty("id").GetInt64() <= 0) throw new Exception("Invalid task id");
            visible++;
        }
        if (expected.Count != 0 || !await rows.NextResultAsync() || !await rows.ReadAsync() || rows.GetInt64(0) != expectedCount)
            throw new Exception("Missing accessible rows or incorrect total");
        checkedLists++;
    }
    if (visible == 0) throw new Exception("Queue validation needs accessible documents");
    if (await PurchasingOrganizationScope.IsMemberAsync(db,null,0,0,default))
        throw new Exception("Invalid identity was accepted");
    await using var memberships = new SqlCommand("""
SELECT U.CompanyID,U.UserID,E.DivisionOrgUnitID,E.DepartmentOrgUnitID
FROM dbo.TDADUser U JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=U.CompanyID AND UE.UserID=U.UserID AND UE.IsActive=1
JOIN dbo.TDADEmployee E ON E.CompanyID=U.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1
WHERE U.IsActive=1;
SELECT CompanyID,UnitType,OrgUnitID FROM dbo.TDAPPurchasePrimaryOrganization;
""",db);
    await using var members = await memberships.ExecuteReaderAsync();
    var staff = new List<(long company,long user,long? division,long? department)>();
    while (await members.ReadAsync()) staff.Add((members.GetInt64(0),members.GetInt64(1),
        members.IsDBNull(2)?null:members.GetInt64(2),members.IsDBNull(3)?null:members.GetInt64(3)));
    await members.NextResultAsync();
    var units = new List<(long company,string type,long id)>();
    while(await members.ReadAsync()) units.Add((members.GetInt64(0),members.GetString(1),members.GetInt64(2)));
    await members.CloseAsync();
    foreach(var identity in staff.GroupBy(e=>(e.company,e.user)))
    {
        var configured = units.Where(u=>u.company==identity.Key.company).ToList();
        var expected = identity.Any(e=>configured.Any(u=>u.type=="DIV" && u.id==e.division) &&
            (!configured.Any(u=>u.type=="DEP") || configured.Any(u=>u.type=="DEP" && u.id==e.department)));
        if(expected != await PurchasingOrganizationScope.IsMemberAsync(db,null,identity.Key.company,identity.Key.user,default))
            throw new Exception("Organization membership mismatch");
    }
    Console.WriteLine($"Checked organization scope for {staff.GroupBy(e=>(e.company,e.user)).Count()} active employee accounts.");
    Console.WriteLine($"Verified {checkedLists} scoped lists, {visible} visible and {hidden} excluded document cases.");
    return;
}

if (args.Contains("--test-database-capability"))
{
    using var config = JsonDocument.Parse(File.ReadAllText("laoo_api/local.json"));
    await using var db = new SqlConnection(config.RootElement.GetProperty("ConnectionStrings").GetProperty("LaooDatabase").GetString());
    await db.OpenAsync();
    await using var q = new SqlCommand("SELECT HAS_PERMS_BY_NAME(NULL,NULL,'CREATE ANY DATABASE'); SELECT name FROM sys.databases WHERE name LIKE '%test%' ORDER BY name",db);
    await using var r=await q.ExecuteReaderAsync();
    if(await r.ReadAsync()) Console.WriteLine($"create-database-permission: {r.GetValue(0)}");
    await r.NextResultAsync();while(await r.ReadAsync()) Console.WriteLine($"test-database: {r.GetString(0)}");
    return;
}

if (args.Contains("--purchase-schema"))
{
    using var config = JsonDocument.Parse(File.ReadAllText("laoo_api/local.json"));
    await using var db = new SqlConnection(config.RootElement.GetProperty("ConnectionStrings").GetProperty("LaooDatabase").GetString());
    await db.OpenAsync();
    await using var q = new SqlCommand("SELECT name,definition FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.TDAPPurchaseRequest'); SELECT StatusCode,COUNT_BIG(*) FROM dbo.TDAPPurchaseRequest GROUP BY StatusCode", db);
    await using var r = await q.ExecuteReaderAsync();
    do { while (await r.ReadAsync()) Console.WriteLine($"{r.GetValue(0)} | {r.GetValue(1)}"); } while (await r.NextResultAsync());
    return;
}

if (args.Contains("--database"))
{
    using var config = JsonDocument.Parse(File.ReadAllText("laoo_api/local.json"));
    await using var db = new SqlConnection(config.RootElement.GetProperty("ConnectionStrings").GetProperty("LaooDatabase").GetString());
    await db.OpenAsync();
    await using var tx = (SqlTransaction)await db.BeginTransactionAsync(System.Data.IsolationLevel.Serializable);
    try
    {
        const long company = 9223372036854775000;
        const string menu = "WORKFLOW_TEST";
        await PostApprovalWorkflow.BeginAsync(db, tx, company, menu, 1, 1, null, default);
        await PostApprovalWorkflow.BeginAsync(db, tx, company, menu, 1, 1, null, default);
        await using var q = new SqlCommand("SELECT StateJson FROM dbo.TDSTDocumentWork WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=1", db, tx);
        q.Parameters.AddWithValue("@company", company); q.Parameters.AddWithValue("@menu", menu);
        var storedState = JsonSerializer.Deserialize<PostApprovalWorkflow.State>((string)(await q.ExecuteScalarAsync())!);
        if (storedState?.Status != "COMPLETED") throw new Exception("Empty policy must complete at approval");
        q.CommandText = "SELECT COUNT(*) FROM dbo.TDSTDocumentWorkHistory WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=1";
        if (Convert.ToInt32(await q.ExecuteScalarAsync()) != 1) throw new Exception("Approval initialization must be idempotent");
        q.CommandText = "INSERT dbo.TDSTCompanyNotificationPostApprovalEvent(CompanyID,MenuCode,EventCode,SortOrder) VALUES(@company,@menu,'SEND_EVALUATION',1)";
        await q.ExecuteNonQueryAsync();
        if (!(await PostApprovalWorkflow.ReadPolicyAsync(db, tx, company, menu, default)).Contains("SEND_EVALUATION")) throw new Exception("Policy missing");
        if ((await PostApprovalWorkflow.ReadPolicyAsync(db, tx, company - 1, menu, default)).Length != 0) throw new Exception("Cross-company policy leak");
        await PostApprovalWorkflow.BeginAsync(db, tx, company, menu, 2, 1, null, default);
        q.CommandText = "SELECT StateJson FROM dbo.TDSTDocumentWork WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=2";
        if (JsonSerializer.Deserialize<PostApprovalWorkflow.State>((string)(await q.ExecuteScalarAsync())!)?.Status != "NEW") throw new Exception("Configured work must remain open");
        Console.WriteLine("Passed database initialization, idempotency, current policy and company isolation checks; test data rolled back.");
    }
    finally { await tx.RollbackAsync(); }
    return;
}

if (args.Contains("--metadata"))
{
    using var config = JsonDocument.Parse(File.ReadAllText("laoo_api/local.json"));
    await using var db = new SqlConnection(config.RootElement.GetProperty("ConnectionStrings").GetProperty("LaooDatabase").GetString());
    await db.OpenAsync();
    await using var q = new SqlCommand("SELECT MenuCode,MenuName,ScreenType FROM dbo.TDADMainMenu WHERE MenuCode IN ('68002','66001','69002')", db);
    await using var r = await q.ExecuteReaderAsync();
    while (await r.ReadAsync()) Console.WriteLine($"{r.GetValue(0)} | {r.GetValue(1)} | {r.GetValue(2)}");
    return;
}

var checks = 0;
void Equal(string expected, string actual) { checks++; if (expected != actual) throw new Exception($"Expected {expected}; got {actual}"); }
void Reject(Action action) { checks++; try { action(); } catch (InvalidOperationException) { return; } throw new Exception("Expected rejection"); }
string[] policy = ["RECEIVE_WORK", "ASSIGN_RESPONSIBILITY", "START_WORK", "PAUSED", "RETURNED", "SEND_EVALUATION", "COMPLETED", "ACKNOWLEDGED"];
var state = PostApprovalWorkflow.Initial(policy);
Reject(() => PostApprovalWorkflow.Apply(state, policy, "COMPLETED", 1, 2));
state = PostApprovalWorkflow.Apply(state, policy, "RECEIVE_WORK", 1, 2);
state = PostApprovalWorkflow.Apply(state, policy, "ASSIGN_RESPONSIBILITY", 1, 2, 3);
Reject(() => PostApprovalWorkflow.Apply(state, policy, "START_WORK", 1, 2));
Equal("IN_PROGRESS", PostApprovalWorkflow.Apply(state, policy, "START_WORK", 1, 5, workerProxy: true).Status);
state = PostApprovalWorkflow.Apply(state, policy, "START_WORK", 1, 3);
state = PostApprovalWorkflow.Apply(state, policy, "PAUSED", 1, 3);
Reject(() => PostApprovalWorkflow.Apply(state, policy, "COMPLETED", 1, 3));
state = PostApprovalWorkflow.Apply(state, policy, "RESUME", 1, 3);
Equal("IN_PROGRESS", state.Status);
state = PostApprovalWorkflow.Apply(state, policy, "SEND_EVALUATION", 1, 3);
Reject(() => PostApprovalWorkflow.Apply(state, policy, "COMPLETED", 1, 3));
Reject(() => PostApprovalWorkflow.Apply(state, policy, "EVALUATE", 1, 3, score: 5));
Reject(() => PostApprovalWorkflow.Apply(state, policy, "EVALUATE", 1, 1, score: 0));
Equal(PostApprovalWorkflow.Apply(state, policy, "EVALUATE", 1, 1, score: 4).Status, PostApprovalWorkflow.Apply(state, policy, "EVALUATE", 1, 5, score: 4, requesterProxy: true).Status);
state = PostApprovalWorkflow.Apply(state, policy, "EVALUATE", 1, 1, score: 4);
state = PostApprovalWorkflow.Apply(state, policy, "COMPLETED", 1, 3);
Equal("COMPLETED", state.Status);
Reject(() => PostApprovalWorkflow.Apply(state, policy, "START_WORK", 1, 3));
state = PostApprovalWorkflow.Apply(state, policy, "ACKNOWLEDGED", 1, 1);
Reject(() => PostApprovalWorkflow.Apply(state, policy, "ACKNOWLEDGED", 1, 1));
string[] auto = ["CLOSE_ON_ASSIGN_SAVE", "SEND_EVALUATION"];
state = PostApprovalWorkflow.Apply(PostApprovalWorkflow.Initial(auto), auto, "SAVE_WORK", 1, 2);
Equal("WAITING_EVALUATION", state.Status);
state = PostApprovalWorkflow.Apply(state, auto, "EVALUATE", 1, 1, score: 5);
Equal("COMPLETED", state.Status);
Equal("COMPLETED", PostApprovalWorkflow.Initial([]).Status);
Equal("COMPLETED", PostApprovalWorkflow.Apply(PostApprovalWorkflow.Initial(["CLOSE_ON_ASSIGN_SAVE"]), ["CLOSE_ON_ASSIGN_SAVE"], "SAVE_WORK", 1, 2).Status);
Reject(() => PostApprovalWorkflow.Normalize(["CLOSE_ON_ASSIGN_SAVE", "START_WORK"]));
Reject(() => PostApprovalWorkflow.Normalize(["UNKNOWN"]));
Reject(() => PostApprovalWorkflow.Normalize(["START_WORK", "start_work"]));
Equal("SEND_EVALUATION", PostApprovalWorkflow.Normalize(["COMPLETED", "SEND_EVALUATION"])[0]);
var assigned = new PostApprovalWorkflow.State("IN_PROGRESS", ["ASSIGN_RESPONSIBILITY","START_WORK"], 3);
Reject(() => PostApprovalWorkflow.Apply(assigned, policy, "ASSIGN_RESPONSIBILITY", 1, 5, 7));
var transferred = PostApprovalWorkflow.Apply(assigned, policy, "ASSIGN_RESPONSIBILITY", 1, 5, 7, teamAssignment: true);
Equal("IN_PROGRESS", transferred.Status);
Equal("7", transferred.ResponsibleUserId.ToString()!);
Reject(() => PostApprovalWorkflow.Apply(assigned with { Status="COMPLETED" }, policy, "ASSIGN_RESPONSIBILITY", 1, 5, 7, teamAssignment:true));
Console.WriteLine($"Passed {checks} workflow policy checks.");
