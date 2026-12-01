using System.Text.Json;
using LaooApi.Services;
using Microsoft.Data.SqlClient;

var root = Directory.GetCurrentDirectory();
using var config = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(root,"laoo_api","local.json")));
var connection = Environment.GetEnvironmentVariable("LAOO_CONNECTION_STRING") ?? config.RootElement.GetProperty("ConnectionStrings").GetProperty("LaooDatabase").GetString();
await using var db = new SqlConnection(connection);
await db.OpenAsync();
await using var tx = (SqlTransaction)await db.BeginTransactionAsync(System.Data.IsolationLevel.Serializable);
try
{
    var migration=await File.ReadAllTextAsync(Path.Combine(root,"database","migrations","20261122220000_LAOO_travel_approval_stages.sql"));
    await using(var setup=new SqlCommand(migration,db,tx)) await setup.ExecuteNonQueryAsync();
    var view = await File.ReadAllTextAsync(Path.Combine(root,"database","migrations","20261122223000_LAOO_travel_current_approver.sql"));
    await using(var setupView=new SqlCommand(view,db,tx)) await setupView.ExecuteNonQueryAsync();
    await TravelApprovalNotification.EnqueueAsync(db,tx,-99002,-99001,-1,CancellationToken.None);
    long company, employee, actor;
    await using(var lookup=new SqlCommand("""
SELECT TOP(1) UE.CompanyID,UE.EmployeeID,UE.UserID
FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1
JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
WHERE UE.IsActive=1 ORDER BY UE.CompanyID,UE.UserID;
""",db,tx))
    await using(var reader=await lookup.ExecuteReaderAsync())
    {
        if(!await reader.ReadAsync()) throw new Exception("An active employee/user is required for the rollback-only test.");
        company=reader.GetInt64(0);employee=reader.GetInt64(1);actor=reader.GetInt64(2);
    }
    var stages=new List<ApprovalPositionResolver.Stage>
    {
        new(1,"ANY",[new("A","ANY",[employee]),new("B","ANY",[employee])]),
        new(2,"ALL",[new("C","ANY",[employee]),new("D","ANY",[employee])])
    };
    await TravelApprovalStageStore.ReplaceAsync(db,tx,company,-99001,stages,CancellationToken.None);
    long submission;
    await using(var insert=new SqlCommand("""
INSERT dbo.TDSTTravelApprovalSubmission(CompanyID,ClaimID,OwnerUserID)
OUTPUT INSERTED.SubmissionID VALUES(@company,-99001,@owner);
""",db,tx))
    {
        insert.Parameters.AddWithValue("@company",company);
        insert.Parameters.AddWithValue("@owner",actor);
        submission=Convert.ToInt64(await insert.ExecuteScalarAsync());
    }
    await TravelApprovalStageStore.ArchiveAsync(db,tx,company,-99001,submission,CancellationToken.None);
    long resolvedSubmission;
    await using(var insert=new SqlCommand("""
INSERT dbo.TDSTTravelApprovalSubmission(CompanyID,ClaimID,OwnerUserID)
OUTPUT INSERTED.SubmissionID VALUES(@company,-99001,@owner);
""",db,tx))
    {
        insert.Parameters.AddWithValue("@company",company);
        insert.Parameters.AddWithValue("@owner",actor);
        resolvedSubmission=Convert.ToInt64(await insert.ExecuteScalarAsync());
    }
    await TravelApprovalStageStore.ArchiveResolvedAsync(db,tx,company,-99001,resolvedSubmission,stages,CancellationToken.None);
    await using(var checkResolved=new SqlCommand("""
SELECT COUNT(*) FROM dbo.TDSTTravelApprovalSubmissionStagePosition WHERE SubmissionID=@submission;
""",db,tx))
    {
        checkResolved.Parameters.AddWithValue("@submission",resolvedSubmission);
        if(Convert.ToInt32(await checkResolved.ExecuteScalarAsync())!=4)
            throw new Exception("Resolved submission history was not saved.");
    }
    // Replacing a draft's current stages must never change the saved history.
    await TravelApprovalStageStore.ReplaceAsync(db,tx,company,-99001,stages,CancellationToken.None);
    await using(var archiveCheck=new SqlCommand("""
SELECT COUNT(*) FROM dbo.TDSTTravelApprovalSubmissionStageCandidate WHERE SubmissionID=@submission;
""",db,tx))
    {
        archiveCheck.Parameters.AddWithValue("@submission",submission);
        if(Convert.ToInt32(await archiveCheck.ExecuteScalarAsync())!=4)
            throw new Exception("Submission history did not preserve its candidates.");
    }
    // Expected authorization failures must not abort this test transaction.
    await using(var settings=new SqlCommand("SET XACT_ABORT OFF;",db,tx)) await settings.ExecuteNonQueryAsync();
    try
    {
        await TravelApprovalStageStore.DecideAsync(db,tx,company,-99001,2,"C",employee,actor,true,CancellationToken.None);
        throw new Exception("A future stage was accepted.");
    }
    catch(SqlException ex) when(ex.Number==54971) { }
    try
    {
        await TravelApprovalStageStore.DecideAsync(db,tx,company,-99001,1,"A",employee,-1,true,CancellationToken.None);
        throw new Exception("An unlisted employee was accepted.");
    }
    catch(SqlException ex) when(ex.Number==54972) { }
    var first=await TravelApprovalStageStore.DecideAsync(db,tx,company,-99001,1,"A",employee,actor,true,CancellationToken.None);
    if(!first.StageComplete || first.AllComplete) throw new Exception("ANY stage transition failed.");
    try
    {
        await TravelApprovalStageStore.DecideAsync(db,tx,company,-99001,1,"B",employee,actor,true,CancellationToken.None);
        throw new Exception("A completed ANY stage accepted another decision.");
    }
    catch(SqlException ex) when(ex.Number==54971) { }
    try
    {
        await TravelApprovalStageStore.DecideAsync(db,tx,-99002,-99001,2,"C",employee,actor,true,CancellationToken.None);
        throw new Exception("Another company could access the stage.");
    }
    catch(SqlException ex) when(ex.Number==54971) { }
    var next=await TravelApprovalStageStore.DecideAsync(db,tx,company,-99001,2,"C",employee,actor,true,CancellationToken.None);
    if(next.StageComplete || next.AllComplete) throw new Exception("ALL completed before every position approved.");
    var last=await TravelApprovalStageStore.DecideAsync(db,tx,company,-99001,2,"D",employee,actor,true,CancellationToken.None);
    if(!last.StageComplete || !last.AllComplete) throw new Exception("ALL did not complete.");
    Console.WriteLine("Stage snapshots and ANY/ALL decisions passed in a rolled-back transaction.");
}
finally { await tx.RollbackAsync(); }
