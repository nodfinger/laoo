using Laoo.Shared.Contracts;
using Microsoft.Data.SqlClient;

namespace LaooApi.Services;

public static class ApprovalLevelResolver
{
    public static async Task<IReadOnlyList<long>> ResolveAsync(
        SqlConnection db, SqlTransaction tx, long companyId, long requesterUserId, int count, string order, CancellationToken token)
    {
        if (count <= 0) throw new InvalidOperationException("กรุณากำหนดจำนวนระดับอนุมัติ");
        await using var cmd = new SqlCommand("""
SELECT M.MasterCode,M.Name,M.ShortCode,M.Seq
FROM dbo.TDSTMaster M WHERE M.OwnerType='C' AND ISNULL(M.OwnerPartnerID,0)=0
 AND M.OwnerCompanyID=@company AND M.MasterGroupCode='016';
SELECT E.EmployeeID,P.PositionLevelCode,E.DepartmentOrgUnitID,E.DivisionOrgUnitID
FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1
JOIN dbo.TDSTTravelPositionLevel P ON P.CompanyID=E.CompanyID AND P.PositionCode=E.PositionCode
WHERE UE.CompanyID=@company AND UE.UserID=@user AND UE.IsActive=1;
SELECT DISTINCT S.EmployeeID,P.PositionLevelCode
FROM dbo.TDADUserEmployee UE
JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID AND E.IsActive=1
JOIN dbo.TDADOrganizationSupervisor S ON S.CompanyID=E.CompanyID AND S.IsActive=1
 AND ((S.OrgUnitID=E.DepartmentOrgUnitID AND S.SupervisorType='DEPARTMENT_HEAD')
 OR (S.OrgUnitID=E.DivisionOrgUnitID AND S.SupervisorType='DIVISION_MANAGER'))
JOIN dbo.TDADEmployee A ON A.CompanyID=S.CompanyID AND A.EmployeeID=S.EmployeeID AND A.IsActive=1
JOIN dbo.TDSTTravelPositionLevel P ON P.CompanyID=A.CompanyID AND P.PositionCode=A.PositionCode
WHERE UE.CompanyID=@company AND UE.UserID=@user AND UE.IsActive=1 AND S.EmployeeID<>E.EmployeeID
 AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee AU JOIN dbo.TDADUser U ON U.CompanyID=AU.CompanyID AND U.UserID=AU.UserID AND U.IsActive=1
 WHERE AU.CompanyID=S.CompanyID AND AU.EmployeeID=S.EmployeeID AND AU.IsActive=1);
""", db, tx);
        cmd.Parameters.AddWithValue("@company", companyId);
        cmd.Parameters.AddWithValue("@user", requesterUserId);
        var levels = new List<ApprovalLevel>();
        await using var r = await cmd.ExecuteReaderAsync(token);
        while (await r.ReadAsync(token)) levels.Add(new(r.GetString(0), r.GetString(1), r.IsDBNull(2) ? null : r.GetString(2), Convert.ToInt32(r.GetValue(3))));
        await r.NextResultAsync(token);
        if (!await r.ReadAsync(token)) throw new InvalidOperationException("ไม่พบระดับตำแหน่งของผู้ขอ");
        var rEmployeeId = r.GetInt64(0);
        var current = r.GetString(1);
        if (await r.ReadAsync(token)) throw new InvalidOperationException("บัญชีผู้ใช้เชื่อมกับพนักงานหลายคน");
        await r.NextResultAsync(token);
        var supervisors = new List<(long Id,string Level)>();
        while (await r.ReadAsync(token)) supervisors.Add((r.GetInt64(0),r.GetString(1)));
        await r.CloseAsync();
        var seniorTree = new Dictionary<long,SeniorSupervisorChain.Supervisor>();
        await using (var tree = new SqlCommand("""
SELECT T.EmployeeID,T.SupervisorEmployeeID,P.PositionLevelCode,
 CASE WHEN E.IsActive=1 AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1 WHERE UE.CompanyID=T.CompanyID AND UE.EmployeeID=T.SupervisorEmployeeID AND UE.IsActive=1) THEN 1 ELSE 0 END
FROM dbo.TDADSeniorSupervisorTree T
JOIN dbo.TDADEmployee E ON E.CompanyID=T.CompanyID AND E.EmployeeID=T.SupervisorEmployeeID
JOIN dbo.TDSTTravelPositionLevel P ON P.CompanyID=E.CompanyID AND P.PositionCode=E.PositionCode
WHERE T.CompanyID=@company
""", db, tx))
        {
            tree.Parameters.AddWithValue("@company", companyId);
            await using var tr = await tree.ExecuteReaderAsync(token);
            while (await tr.ReadAsync(token)) seniorTree.Add(tr.GetInt64(0),new(tr.GetInt64(1),tr.GetString(2),tr.GetInt32(3)==1));
        }
        IReadOnlyList<string> sorted;
        try { sorted = ApprovalPatternResolver.OrderLevels(levels, order); }
        catch (ArgumentException) { throw new InvalidOperationException("ลำดับระดับตำแหน่งไม่ครบหรือซ้ำ กรุณาตรวจการตั้งค่า"); }
        return SeniorSupervisorChain.Resolve(rEmployeeId, current, count, sorted, levels, supervisors, seniorTree);
    }

}
