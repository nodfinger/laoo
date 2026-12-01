$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$config = Get-Content (Join-Path $root 'laoo_api/local.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$db = New-Object System.Data.SqlClient.SqlConnection($config.ConnectionStrings.LaooDatabase)
$db.Open()
$tx = $db.BeginTransaction()
try {
    $q = $db.CreateCommand(); $q.Transaction = $tx
    $q.CommandText = [IO.File]::ReadAllText((Join-Path $root 'database/migrations/20261122220000_LAOO_travel_approval_stages.sql'))
    [void]$q.ExecuteNonQuery(); [void]$q.ExecuteNonQuery()
    $q.CommandText = @'
INSERT dbo.TDSTTravelApprovalStage(CompanyID,ClaimID,StepNo,ApprovalCondition) VALUES(-99001,-99001,1,'ALL');
INSERT dbo.TDSTTravelApprovalStagePosition(CompanyID,ClaimID,StepNo,PositionCode) VALUES(-99001,-99001,1,'A'),(-99001,-99001,1,'B');
INSERT dbo.TDSTTravelApprovalStageCandidate(CompanyID,ClaimID,StepNo,PositionCode,EmployeeID) VALUES(-99001,-99001,1,'A',-1),(-99001,-99001,1,'A',-2),(-99001,-99001,1,'B',-3);
IF (SELECT COUNT(*) FROM dbo.TDSTTravelApprovalStageCandidate WHERE CompanyID=-99001 AND ClaimID=-99001 AND StepNo=1)<>3
 THROW 54981,'Candidate snapshot incomplete.',1;
IF EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalStageCandidate WHERE CompanyID=-99002 AND ClaimID=-99001)
 THROW 54982,'Company isolation failed.',1;
'@
    [void]$q.ExecuteNonQuery()
    Write-Output 'Stage schema and candidate isolation verified; transaction rolled back.'
} finally {
    $tx.Rollback(); $db.Close()
}
