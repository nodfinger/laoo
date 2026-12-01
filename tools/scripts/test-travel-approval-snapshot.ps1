$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$config = Get-Content (Join-Path $root 'laoo_api/local.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$db = New-Object System.Data.SqlClient.SqlConnection($config.ConnectionStrings.LaooDatabase)
$db.Open()
$tx = $db.BeginTransaction()
try {
    $q = $db.CreateCommand()
    $q.Transaction = $tx
    $q.CommandText = [IO.File]::ReadAllText((Join-Path $root 'database/migrations/20261122210000_LAOO_travel_approval_snapshot.sql'))
    [void]$q.ExecuteNonQuery()
    [void]$q.ExecuteNonQuery()
    $q.CommandText = @'
INSERT dbo.TDSTTravelApprovalSubmission(CompanyID,ClaimID,OwnerUserID) VALUES(-99001,-99001,-99001);
DECLARE @id bigint=SCOPE_IDENTITY();
INSERT dbo.TDSTTravelApprovalSubmissionStep(SubmissionID,StepNo,EmployeeID) VALUES(@id,1,-99011),(@id,2,-99012);
IF (SELECT COUNT(*) FROM dbo.TDSTTravelApprovalSubmissionStep WHERE SubmissionID=@id)<>2
 THROW 54991,'Snapshot steps were not saved.',1;
IF EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalSubmission WHERE SubmissionID=@id AND (CompanyID<>-99001 OR OwnerUserID<>-99001))
 THROW 54992,'Snapshot owner or company mismatch.',1;
IF EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalSubmission WHERE SubmissionID=@id AND CompanyID=-99002)
 THROW 54993,'Snapshot company isolation failed.',1;
'@
    [void]$q.ExecuteNonQuery()
    Write-Output 'Snapshot schema and company isolation verified in rolled-back transaction.'
} finally {
    $tx.Rollback()
    $db.Close()
}
