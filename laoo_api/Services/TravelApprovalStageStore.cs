using System.Data;
using Microsoft.Data.SqlClient;

namespace LaooApi.Services;

/// <summary>
/// Writes and evaluates position-based approval snapshots inside the caller's
/// transaction. The caller owns document status, history and notification.
/// </summary>
public static class TravelApprovalStageStore
{
    public sealed record StageResult(int Step, bool StageComplete, bool AllComplete);

    public static async Task<IReadOnlyList<ApprovalPositionResolver.Stage>> ReadRemainingAsync(
        SqlConnection db, SqlTransaction tx, long companyId, long claimId, int resumeStep, CancellationToken token)
    {
        await using var command = new SqlCommand("""
SELECT S.StepNo,S.ApprovalCondition,P.PositionCode,C.EmployeeID
FROM dbo.TDSTTravelApprovalStage S
JOIN dbo.TDSTTravelApprovalStagePosition P ON P.CompanyID=S.CompanyID AND P.ClaimID=S.ClaimID AND P.StepNo=S.StepNo
LEFT JOIN dbo.TDSTTravelApprovalStageCandidate C ON C.CompanyID=P.CompanyID AND C.ClaimID=P.ClaimID AND C.StepNo=P.StepNo AND C.PositionCode=P.PositionCode
 AND EXISTS(SELECT 1 FROM dbo.TDADEmployee E
 JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1
 JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
 WHERE E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID AND E.IsActive=1)
WHERE S.CompanyID=@company AND S.ClaimID=@claim AND S.StepNo>=@step AND P.Decision IS NULL
ORDER BY S.StepNo,P.PositionCode,C.EmployeeID;
""", db, tx);
        command.Parameters.AddWithValue("@company", companyId);
        command.Parameters.AddWithValue("@claim", claimId);
        command.Parameters.AddWithValue("@step", resumeStep);
        var rows = new List<(int Step, string Condition, string Position, long Employee)>();
        await using var reader = await command.ExecuteReaderAsync(token);
        while (await reader.ReadAsync(token))
        {
            if (reader.IsDBNull(3))
                throw new InvalidOperationException("ไม่พบผู้อนุมัติที่ใช้งานได้ในตำแหน่ง " + reader.GetString(2));
            rows.Add((reader.GetInt32(0), reader.GetString(1), reader.GetString(2), reader.GetInt64(3)));
        }
        return rows.GroupBy(row => (row.Step, row.Condition)).Select(stage =>
            new ApprovalPositionResolver.Stage(stage.Key.Step, stage.Key.Condition,
                stage.GroupBy(row => row.Position).Select(position => new ApprovalPositionResolver.Position(
                    position.Key, "", position.Select(row => row.Employee).ToArray())).ToArray())).ToArray();
    }

    /// <summary>Archives resolved positions without changing a live workflow.</summary>
    public static async Task ArchiveResolvedAsync(SqlConnection db, SqlTransaction tx,
        long companyId, long claimId, long submissionId,
        IReadOnlyList<ApprovalPositionResolver.Stage> stages, CancellationToken token)
    {
        await using (var check = new SqlCommand("""
SELECT COUNT_BIG(*) FROM dbo.TDSTTravelApprovalSubmission
WHERE SubmissionID=@submission AND CompanyID=@company AND ClaimID=@claim;
""",db,tx))
        {
            check.Parameters.AddWithValue("@submission",submissionId);
            check.Parameters.AddWithValue("@company",companyId);
            check.Parameters.AddWithValue("@claim",claimId);
            if (Convert.ToInt64(await check.ExecuteScalarAsync(token)) != 1)
                throw new InvalidOperationException("Approval submission does not match document.");
        }
        foreach (var stage in stages)
        foreach (var position in stage.Positions)
        {
            await using (var insert = new SqlCommand("""
INSERT dbo.TDSTTravelApprovalSubmissionStagePosition(SubmissionID,StepNo,PositionCode,ApprovalCondition)
VALUES(@submission,@step,@position,@condition);
""",db,tx))
            {
                insert.Parameters.AddWithValue("@submission",submissionId);
                insert.Parameters.AddWithValue("@step",stage.Number);
                insert.Parameters.Add("@position",SqlDbType.NVarChar,20).Value=position.Code;
                insert.Parameters.AddWithValue("@condition",stage.Condition);
                await insert.ExecuteNonQueryAsync(token);
            }
            foreach (var employee in position.Employees)
            {
                await using var candidate = new SqlCommand("""
INSERT dbo.TDSTTravelApprovalSubmissionStageCandidate(SubmissionID,StepNo,PositionCode,EmployeeID)
VALUES(@submission,@step,@position,@employee);
""",db,tx);
                candidate.Parameters.AddWithValue("@submission",submissionId);
                candidate.Parameters.AddWithValue("@step",stage.Number);
                candidate.Parameters.Add("@position",SqlDbType.NVarChar,20).Value=position.Code;
                candidate.Parameters.AddWithValue("@employee",employee);
                await candidate.ExecuteNonQueryAsync(token);
            }
        }
    }

    /// <summary>Copies the current stages into an immutable submission record.</summary>
    public static async Task ArchiveAsync(SqlConnection db, SqlTransaction tx,
        long companyId, long claimId, long submissionId, CancellationToken token)
    {
        await using var command = new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalSubmission
 WHERE SubmissionID=@submission AND CompanyID=@company AND ClaimID=@claim)
 THROW 54973,N'Approval submission does not match document.',1;
IF EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalSubmissionStagePosition WHERE SubmissionID=@submission)
 THROW 54974,N'Approval submission already archived.',1;
INSERT dbo.TDSTTravelApprovalSubmissionStagePosition(SubmissionID,StepNo,PositionCode,ApprovalCondition)
SELECT @submission,P.StepNo,P.PositionCode,S.ApprovalCondition
FROM dbo.TDSTTravelApprovalStagePosition P JOIN dbo.TDSTTravelApprovalStage S
 ON S.CompanyID=P.CompanyID AND S.ClaimID=P.ClaimID AND S.StepNo=P.StepNo
WHERE P.CompanyID=@company AND P.ClaimID=@claim;
IF @@ROWCOUNT=0 THROW 54975,N'No approval stages to archive.',1;
INSERT dbo.TDSTTravelApprovalSubmissionStageCandidate(SubmissionID,StepNo,PositionCode,EmployeeID)
SELECT @submission,StepNo,PositionCode,EmployeeID FROM dbo.TDSTTravelApprovalStageCandidate
WHERE CompanyID=@company AND ClaimID=@claim;
""", db, tx);
        command.Parameters.AddWithValue("@company",companyId);
        command.Parameters.AddWithValue("@claim",claimId);
        command.Parameters.AddWithValue("@submission",submissionId);
        await command.ExecuteNonQueryAsync(token);
    }

    public static async Task ReplaceAsync(SqlConnection db, SqlTransaction tx,
        long companyId, long claimId, IReadOnlyList<ApprovalPositionResolver.Stage> stages,
        CancellationToken token)
    {
        if (stages.Count == 0) throw new ArgumentException("Approval stages are required.", nameof(stages));
        await using (var clear = new SqlCommand("""
DELETE dbo.TDSTTravelApprovalStageCandidate WHERE CompanyID=@company AND ClaimID=@claim;
DELETE dbo.TDSTTravelApprovalStagePosition WHERE CompanyID=@company AND ClaimID=@claim;
DELETE dbo.TDSTTravelApprovalStage WHERE CompanyID=@company AND ClaimID=@claim;
""",db,tx))
        {
            clear.Parameters.AddWithValue("@company",companyId);
            clear.Parameters.AddWithValue("@claim",claimId);
            await clear.ExecuteNonQueryAsync(token);
        }
        await AppendAsync(db, tx, companyId, claimId, stages, token);
    }

    /// <summary>Add resolved future steps without changing earlier decisions.</summary>
    public static async Task AppendAsync(SqlConnection db, SqlTransaction tx,
        long companyId, long claimId, IReadOnlyList<ApprovalPositionResolver.Stage> stages,
        CancellationToken token)
    {
        if (stages.Count == 0) throw new ArgumentException("Approval stages are required.", nameof(stages));
        foreach (var stage in stages)
        {
            if (stage.Number < 1 || stage.Condition is not ("ANY" or "ALL") || stage.Positions.Count == 0)
                throw new InvalidOperationException("Invalid approval stage.");
            await using var stageCommand=new SqlCommand("""
INSERT dbo.TDSTTravelApprovalStage(CompanyID,ClaimID,StepNo,ApprovalCondition)
VALUES(@company,@claim,@step,@condition);
""",db,tx);
            stageCommand.Parameters.AddWithValue("@company",companyId);
            stageCommand.Parameters.AddWithValue("@claim",claimId);
            stageCommand.Parameters.AddWithValue("@step",stage.Number);
            stageCommand.Parameters.AddWithValue("@condition",stage.Condition);
            await stageCommand.ExecuteNonQueryAsync(token);
            foreach (var position in stage.Positions)
            {
                if (position.Employees.Count == 0) throw new InvalidOperationException("Approval position has no candidates.");
                await using var insertPosition = new SqlCommand("""
INSERT dbo.TDSTTravelApprovalStagePosition(CompanyID,ClaimID,StepNo,PositionCode)
VALUES(@company,@claim,@step,@position);
""",db,tx);
                insertPosition.Parameters.AddWithValue("@company",companyId);
                insertPosition.Parameters.AddWithValue("@claim",claimId);
                insertPosition.Parameters.AddWithValue("@step",stage.Number);
                insertPosition.Parameters.Add("@position",SqlDbType.NVarChar,20).Value=position.Code;
                await insertPosition.ExecuteNonQueryAsync(token);
                foreach (var employee in position.Employees)
                {
                    await using var insertCandidate = new SqlCommand("""
INSERT dbo.TDSTTravelApprovalStageCandidate(CompanyID,ClaimID,StepNo,PositionCode,EmployeeID)
VALUES(@company,@claim,@step,@position,@employee);
""",db,tx);
                    insertCandidate.Parameters.AddWithValue("@company",companyId);
                    insertCandidate.Parameters.AddWithValue("@claim",claimId);
                    insertCandidate.Parameters.AddWithValue("@step",stage.Number);
                    insertCandidate.Parameters.Add("@position",SqlDbType.NVarChar,20).Value=position.Code;
                    insertCandidate.Parameters.AddWithValue("@employee",employee);
                    await insertCandidate.ExecuteNonQueryAsync(token);
                }
            }
        }
    }

    /// <summary>
    /// Checks the current stage and candidate membership while locked. An
    /// individual decision applies to one explicitly identified position.
    /// </summary>
    public static async Task<StageResult> DecideAsync(SqlConnection db, SqlTransaction tx,
        long companyId, long claimId, int step, string positionCode,
        long employeeId, long actorUserId, bool approve, CancellationToken token)
    {
        await using var command = new SqlCommand("""
DECLARE @current int;
SELECT TOP(1) @current=S.StepNo
FROM dbo.TDSTTravelApprovalStage S WITH(UPDLOCK,HOLDLOCK)
WHERE S.CompanyID=@company AND S.ClaimID=@claim
 AND ((S.ApprovalCondition='ANY' AND NOT EXISTS(
     SELECT 1 FROM dbo.TDSTTravelApprovalStagePosition P
     WHERE P.CompanyID=S.CompanyID AND P.ClaimID=S.ClaimID AND P.StepNo=S.StepNo AND P.Decision='APPROVED'))
   OR (S.ApprovalCondition='ALL' AND EXISTS(
     SELECT 1 FROM dbo.TDSTTravelApprovalStagePosition P
     WHERE P.CompanyID=S.CompanyID AND P.ClaimID=S.ClaimID AND P.StepNo=S.StepNo AND P.Decision IS NULL)))
ORDER BY S.StepNo;
IF @current IS NULL OR @current<>@step THROW 54971,N'Approval stage changed.',1;
UPDATE P SET Decision=@decision,DecidedAt=SYSUTCDATETIME(),DecidedBy=@actor
FROM dbo.TDSTTravelApprovalStagePosition P
WHERE P.CompanyID=@company AND P.ClaimID=@claim AND P.StepNo=@step AND P.PositionCode=@position AND P.Decision IS NULL
 AND EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalStageCandidate C
  JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID AND E.IsActive=1
  JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.UserID=@actor AND UE.IsActive=1
  JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
  WHERE C.CompanyID=P.CompanyID AND C.ClaimID=P.ClaimID AND C.StepNo=P.StepNo AND C.PositionCode=P.PositionCode AND C.EmployeeID=@employee);
IF @@ROWCOUNT<>1 THROW 54972,N'Approval position is unavailable.',1;
SELECT CASE WHEN S.ApprovalCondition='ANY'
 THEN CASE WHEN EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalStagePosition P WHERE P.CompanyID=S.CompanyID AND P.ClaimID=S.ClaimID AND P.StepNo=S.StepNo AND P.Decision='APPROVED') THEN 1 ELSE 0 END
 ELSE CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalStagePosition P WHERE P.CompanyID=S.CompanyID AND P.ClaimID=S.ClaimID AND P.StepNo=S.StepNo AND (P.Decision IS NULL OR P.Decision<>'APPROVED')) THEN 1 ELSE 0 END END,
 CASE WHEN EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalStage N WHERE N.CompanyID=S.CompanyID AND N.ClaimID=S.ClaimID AND N.StepNo>S.StepNo) THEN 0 ELSE 1 END
FROM dbo.TDSTTravelApprovalStage S WHERE S.CompanyID=@company AND S.ClaimID=@claim AND S.StepNo=@step;
""",db,tx);
        command.Parameters.AddWithValue("@company",companyId);command.Parameters.AddWithValue("@claim",claimId);
        command.Parameters.AddWithValue("@step",step);command.Parameters.Add("@position",SqlDbType.NVarChar,20).Value=positionCode;
        command.Parameters.AddWithValue("@employee",employeeId);command.Parameters.AddWithValue("@actor",actorUserId);
        command.Parameters.AddWithValue("@decision",approve?"APPROVED":"REJECTED");
        await using var reader=await command.ExecuteReaderAsync(token);
        if(!await reader.ReadAsync(token)) throw new InvalidOperationException("Approval stage was not found.");
        var done=reader.GetInt32(0)==1;
        return new StageResult(step,done,done && reader.GetInt32(1)==1);
    }
}
