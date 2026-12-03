using Microsoft.Data.SqlClient;
using System.Data;

namespace LaooApi.Services;

public static class PurchaseSpecialApprovalResolver
{
    public static async Task<IReadOnlyList<ApprovalPositionResolver.Stage>> ResolveAsync(SqlConnection db, SqlTransaction tx,
        long companyId, long claimId, long ownerUserId, SpecialApprovalInstanceStore.Instance instance,
        int firstStep, CancellationToken token, bool legalRequest = false)
    {
        long ownerEmployeeId;
        await using (var owner = new SqlCommand("""
SELECT E.EmployeeID FROM dbo.TDADUserEmployee UE
JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1
WHERE UE.CompanyID=@company AND UE.UserID=@user AND UE.IsActive=1;
""", db, tx))
        {
            owner.Parameters.AddWithValue("@company", companyId); owner.Parameters.AddWithValue("@user", ownerUserId);
            await using var reader = await owner.ExecuteReaderAsync(token);
            if (!await reader.ReadAsync(token)) throw new InvalidOperationException("ไม่พบพนักงานเจ้าของเอกสาร");
            ownerEmployeeId = reader.GetInt64(0);
            if (await reader.ReadAsync(token)) throw new InvalidOperationException("บัญชีผู้จัดทำเชื่อมกับพนักงานหลายคน");
        }
        var earlier = new HashSet<long>();
        await using (var previous = new SqlCommand(legalRequest ? """
SELECT DISTINCT s.EmployeeID FROM dbo.TDSTLegalRequestStep s JOIN dbo.TDSTLegalRequest r ON r.Id=s.RequestID
WHERE r.CompanyID=@company AND r.Id=@claim AND s.StepNo<@first;
""" : """
SELECT DISTINCT EmployeeID FROM dbo.TDSTPurchaseApprovalCandidate
WHERE CompanyID=@company AND RequestID=@claim AND StepNo<@first;
""", db, tx))
        {
            previous.Parameters.AddWithValue("@company", companyId); previous.Parameters.AddWithValue("@claim", claimId);
            previous.Parameters.AddWithValue("@first", firstStep);
            await using var reader = await previous.ExecuteReaderAsync(token);
            while (await reader.ReadAsync(token)) earlier.Add(reader.GetInt64(0));
        }
        async Task<bool> Available(long employee, CancellationToken ct)
        {
            await using var command = new SqlCommand("""
SELECT COUNT_BIG(*) FROM dbo.TDADEmployee E
WHERE E.CompanyID=@company AND E.EmployeeID=@employee AND E.IsActive=1
 AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U
  ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
  WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1);
""", db, tx);
            command.Parameters.AddWithValue("@company", companyId); command.Parameters.AddWithValue("@employee", employee);
            return Convert.ToInt64(await command.ExecuteScalarAsync(ct)) == 1;
        }
        async Task<IReadOnlyList<long>> Levels(long employee, int count, CancellationToken ct)
        {
            await using var command = new SqlCommand("""
SELECT DISTINCT UE.UserID FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U
 ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
WHERE UE.CompanyID=@company AND UE.EmployeeID=@employee AND UE.IsActive=1;
""", db, tx);
            command.Parameters.AddWithValue("@company", companyId); command.Parameters.AddWithValue("@employee", employee);
            long anchorUser;
            await using (var reader = await command.ExecuteReaderAsync(ct))
            {
                if (!await reader.ReadAsync(ct)) throw new InvalidOperationException("ผู้อนุมัติก่อนหน้าไม่มีบัญชีที่ใช้งานได้");
                anchorUser = reader.GetInt64(0);
                if (await reader.ReadAsync(ct)) throw new InvalidOperationException("ผู้อนุมัติก่อนหน้ามีหลายบัญชี กรุณาตรวจสอบข้อมูลพนักงาน");
            }
            return await ApprovalLevelResolver.ResolveAsync(db, tx, companyId, anchorUser, count, instance.Definition.LevelOrderMethod, ct);
        }
        async Task<IReadOnlyList<long>> Position(string position, CancellationToken ct)
        {
            await using var command = new SqlCommand("""
SELECT E.EmployeeID FROM dbo.TDADEmployee E
WHERE E.CompanyID=@company AND E.PositionCode=@position AND E.IsActive=1 AND E.EmployeeID<>@owner
 AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U
  ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
  WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1)
ORDER BY E.EmployeeID;
""", db, tx);
            command.Parameters.AddWithValue("@company", companyId); command.Parameters.AddWithValue("@owner", ownerEmployeeId);
            command.Parameters.Add("@position", SqlDbType.NVarChar, 20).Value = position;
            var ids = new List<long>(); await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct)) ids.Add(reader.GetInt64(0));
            return ids;
        }
        var resolved = await SpecialApprovalPlan.ResolveNextAsync(instance.Definition.Segments,
            instance.SegmentIndex, ownerEmployeeId, instance.FinalApproverEmployeeId, earlier,
            Levels, Position, Available, token);
        return SpecialTravelApprovalStages.Convert(firstStep, resolved);
    }
}
