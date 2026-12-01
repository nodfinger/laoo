using System.Data;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

public sealed partial class TravelClaimController
{
    private async Task<object> ManualApprovalOptions(SqlConnection db, SqlTransaction tx, long ownerId, CancellationToken token)
    {
        var employees = new List<object>();
        await using (var q = new SqlCommand("""
SELECT E.EmployeeID,E.FullName,COALESCE(E.NickName,N''),COALESCE(D.NameTH,N''),COALESCE(P.Name,N'')
FROM dbo.TDADEmployee E
LEFT JOIN dbo.TDADOrganizationUnit D ON D.CompanyID=E.CompanyID AND D.OrgUnitID=E.DepartmentOrgUnitID
LEFT JOIN dbo.TDSTMaster P ON P.OwnerType=N'C' AND ISNULL(P.OwnerPartnerID,0)=0 AND P.OwnerCompanyID=E.CompanyID AND P.MasterGroupCode=N'008' AND P.MasterCode=E.PositionCode
WHERE E.CompanyID=@company AND E.IsActive=1 AND EXISTS (
 SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
 WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1 AND UE.UserID<>@owner)
 AND NOT EXISTS (SELECT 1 FROM dbo.TDADUserEmployee OWN WHERE OWN.CompanyID=E.CompanyID AND OWN.EmployeeID=E.EmployeeID AND OWN.UserID=@owner AND OWN.IsActive=1)
ORDER BY E.FullName,E.EmployeeID;
""", db, tx))
        {
            q.Parameters.AddWithValue("@company", CompanyId); q.Parameters.AddWithValue("@owner", ownerId);
            await using var r = await q.ExecuteReaderAsync(token);
            while (await r.ReadAsync(token)) employees.Add(new { employeeId = r.GetInt64(0), name = r.GetString(1), nickname = r.GetString(2), department = r.GetString(3), positionName = r.GetString(4) });
        }
        var history = new List<object>();
        await using (var q = new SqlCommand("""
SELECT TOP(10) S.SubmissionID,C.ClaimNo,C.ClaimDate,C.Origin,C.Destination,S.SubmittedAt,COALESCE(C.Purpose,N'')
FROM dbo.TDSTTravelApprovalSubmission S
JOIN dbo.TDSTTravelClaim C ON C.CompanyID=S.CompanyID AND C.Id=S.ClaimID
WHERE S.CompanyID=@company AND S.OwnerUserID=@owner
ORDER BY S.SubmissionID DESC;
""", db, tx))
        {
            q.Parameters.AddWithValue("@company", CompanyId); q.Parameters.AddWithValue("@owner", ownerId);
            await using var r = await q.ExecuteReaderAsync(token);
            var records = new List<(long Id,string Number,DateTime Date,string Origin,string Destination,DateTime Submitted,string Purpose)>();
            while (await r.ReadAsync(token)) records.Add((r.GetInt64(0),r.GetString(1),r.GetDateTime(2),r.GetString(3),r.GetString(4),r.GetDateTime(5),r.GetString(6)));
            await r.CloseAsync();
            foreach (var record in records)
            {
                await using var steps = new SqlCommand("""
SELECT S.EmployeeID,S.StepNo,COALESCE(E.FullName,N''),COALESCE(E.NickName,N'')
FROM dbo.TDSTTravelApprovalSubmissionStep S
LEFT JOIN dbo.TDADEmployee E ON E.CompanyID=@company AND E.EmployeeID=S.EmployeeID
WHERE S.SubmissionID=@submission
UNION ALL
SELECT C.EmployeeID,C.StepNo,CONCAT(C.PositionCode,N' · ',E.FullName),COALESCE(E.NickName,N'')
FROM dbo.TDSTTravelApprovalSubmissionStageCandidate C LEFT JOIN dbo.TDADEmployee E ON E.CompanyID=@company AND E.EmployeeID=C.EmployeeID
WHERE C.SubmissionID=@submission ORDER BY 2,1
""",db,tx);
                steps.Parameters.AddWithValue("@company",CompanyId);steps.Parameters.AddWithValue("@submission",record.Id);
                var recipients = new List<object>();
                await using var sr = await steps.ExecuteReaderAsync(token);
                var stepNumbers = new HashSet<int>();
                var reusable = true;
                while (await sr.ReadAsync(token)) { reusable &= stepNumbers.Add(sr.GetInt32(1)); recipients.Add(new { employeeId=sr.GetInt64(0),step=sr.GetInt32(1),name=sr.GetString(2),nickname=sr.GetString(3) }); }
                history.Add(new { reusable, submissionId=record.Id,number=record.Number,date=record.Date,origin=record.Origin,destination=record.Destination,purpose=record.Purpose,submittedAt=DateTime.SpecifyKind(record.Submitted,DateTimeKind.Utc),recipients });
            }
        }
        return new { mode="MANUAL", recipients=Array.Empty<object>(), employees, history };
    }

    private async Task<bool> ValidateManualApprovers(SqlConnection db, SqlTransaction tx, long ownerId, IReadOnlyList<long>? ids, CancellationToken token)
    {
        if (ids is null || ids.Count is < 1 or > 50 || ids.Any(id => id <= 0) || ids.Distinct().Count() != ids.Count) return false;
        await using var q = new SqlCommand("""
SELECT COUNT_BIG(*) FROM dbo.TDADEmployee E WHERE E.CompanyID=@company AND E.EmployeeID=@employee AND E.IsActive=1
AND EXISTS (SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
 WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1 AND UE.UserID<>@owner)
AND NOT EXISTS (SELECT 1 FROM dbo.TDADUserEmployee OWN WHERE OWN.CompanyID=E.CompanyID AND OWN.EmployeeID=E.EmployeeID AND OWN.UserID=@owner AND OWN.IsActive=1)
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@owner",ownerId);
        var employee=q.Parameters.Add("@employee",SqlDbType.BigInt);
        foreach(var id in ids) { employee.Value=id; if(Convert.ToInt64(await q.ExecuteScalarAsync(token))!=1) return false; }
        return true;
    }

    private async Task<long> SaveApprovalSnapshot(SqlConnection db, SqlTransaction tx, long claimId, long ownerId, CancellationToken token)
    {
        await using var q = new SqlCommand("""
INSERT dbo.TDSTTravelApprovalSubmission(CompanyID,ClaimID,OwnerUserID) VALUES(@company,@claim,@owner);
DECLARE @submission bigint=SCOPE_IDENTITY();
INSERT dbo.TDSTTravelApprovalSubmissionStep(SubmissionID,StepNo,EmployeeID)
SELECT @submission,StepNo,ApproverEmployeeID FROM dbo.TDSTTravelApprovalStep
WHERE CompanyID=@company AND ClaimID=@claim;
SELECT @submission;
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@claim",claimId);q.Parameters.AddWithValue("@owner",ownerId);
        return Convert.ToInt64(await q.ExecuteScalarAsync(token));
    }
}
