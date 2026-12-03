using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using LaooApi.Security;

namespace LaooApi.Controllers;

public sealed partial class TravelClaimController
{
    // Dashboard access includes owners in divisions assigned to the viewer's
    // responsible division or selected departments.
    [HttpGet("dashboard")]
    public async Task<IActionResult> Dashboard(CancellationToken token)
    {
        if (CompanyId <= 0 || UserId <= 0) return Forbid();
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (!await CompanyProjectPermission.IsAllowedAsync(db, User, "67003", "VIEW", token)
            || !await Allowed(db, "VIEW", token)) return Forbid();
        var approvalEnabled = await Laoo.Shared.Contracts.CompanyApprovalAvailability.IsEnabledAsync(db, null, CompanyId, "66001", token);

        const string sql = """
SELECT c.Id,c.ClaimNo,c.UserID,c.StartDate,c.EndDate,c.Origin,c.Destination,c.TotalAmount,
       c.RouteID,c.FlatFare,c.VehicleTypeCode,
       COALESCE(e.FullName,N''),COALESCE(e.NickName,N''),
       COALESCE(d.NameTH,N''),COALESCE(v.NameTH,N''),
       COALESCE(m.Name,c.VehicleTypeCode,N''), CASE WHEN c.ApprovalStatus IS NULL AND @approvalEnabled=0 THEN 'APPROVED' ELSE COALESCE(c.ApprovalStatus,'DRAFT') END, c.ClaimDate, COALESCE(c.Purpose,N''),
       COALESCE(c.WorkPlace,N''),c.StartTime,c.EndTime
FROM dbo.TDSTTravelClaim c
OUTER APPLY (
 SELECT TOP(1) emp.FullName,emp.NickName,emp.DepartmentOrgUnitID,emp.DivisionOrgUnitID
 FROM dbo.TDADUserEmployee ue
 JOIN dbo.TDADEmployee emp ON emp.EmployeeID=ue.EmployeeID AND emp.CompanyID=ue.CompanyID
 WHERE ue.CompanyID=c.CompanyID AND ue.UserID=c.UserID AND ue.IsActive=1 AND emp.IsActive=1
 ORDER BY emp.EmployeeID
) e
LEFT JOIN dbo.TDADOrganizationUnit d ON d.CompanyID=c.CompanyID AND d.OrgUnitID=e.DepartmentOrgUnitID
LEFT JOIN dbo.TDADOrganizationUnit v ON v.CompanyID=c.CompanyID AND v.OrgUnitID=e.DivisionOrgUnitID
OUTER APPLY (
 SELECT TOP(1) master.Name FROM dbo.TDSTMaster master
 WHERE master.OwnerType=N'C' AND master.OwnerCompanyID=c.CompanyID
   AND ISNULL(master.OwnerPartnerID,0)=0 AND master.MasterGroupCode=N'009'
   AND master.MasterCode=c.VehicleTypeCode
 ORDER BY master.Seq,master.Name
) m
WHERE c.CompanyID=@company AND (c.ApprovalStatus='APPROVED' OR (@approvalEnabled=0 AND c.ApprovalStatus IS NULL))
ORDER BY c.StartDate DESC,c.Id DESC;
""";
        var candidates = new List<DashboardRow>();
        await using (var cmd = new SqlCommand(sql, db))
        {
            cmd.Parameters.AddWithValue("@company", CompanyId);
            cmd.Parameters.AddWithValue("@approvalEnabled", approvalEnabled);
            await using var r = await cmd.ExecuteReaderAsync(token);
            while (await r.ReadAsync(token))
            {
                candidates.Add(new DashboardRow(
                    r.GetInt64(0), r.GetString(1), r.GetInt64(2),
                    r.GetDateTime(3), r.GetDateTime(4), r.GetString(5), r.GetString(6),
                    r.GetDecimal(7), !r.IsDBNull(9), r.GetString(11), r.GetString(12),
                    r.GetString(13), r.GetString(14), r.GetString(15), r.GetString(16), r.GetDateTime(17), r.GetString(18),
                    r.GetString(19), r.IsDBNull(20) ? null : TimeOnly.FromTimeSpan(r.GetTimeSpan(20)),
                    r.IsDBNull(21) ? null : TimeOnly.FromTimeSpan(r.GetTimeSpan(21))));
            }
        }
        const string responsibleOwnersSql = """
SELECT DISTINCT owner.UserID
FROM dbo.TDSTTravelResponsibility assignment
JOIN dbo.TDADUserEmployee actor ON actor.CompanyID=assignment.CompanyID
 AND actor.UserID=@user AND actor.IsActive=1
JOIN dbo.TDADEmployee actorEmployee ON actorEmployee.CompanyID=actor.CompanyID
 AND actorEmployee.EmployeeID=actor.EmployeeID AND actorEmployee.IsActive=1
 AND actorEmployee.DivisionOrgUnitID=assignment.ResponsibleDivisionID
JOIN dbo.TDADEmployee ownerEmployee ON ownerEmployee.CompanyID=assignment.CompanyID
 AND ownerEmployee.IsActive=1 AND ownerEmployee.DivisionOrgUnitID=assignment.RequesterDivisionID
JOIN dbo.TDADUserEmployee owner ON owner.CompanyID=ownerEmployee.CompanyID
 AND owner.EmployeeID=ownerEmployee.EmployeeID AND owner.IsActive=1
WHERE assignment.CompanyID=@company AND (
 NOT EXISTS (SELECT 1 FROM dbo.TDSTTravelResponsibilityDepartment d
             WHERE d.CompanyID=assignment.CompanyID AND d.RequesterDivisionID=assignment.RequesterDivisionID)
 OR EXISTS (SELECT 1 FROM dbo.TDSTTravelResponsibilityDepartment d
            WHERE d.CompanyID=assignment.CompanyID AND d.RequesterDivisionID=assignment.RequesterDivisionID
              AND d.DepartmentID=actorEmployee.DepartmentOrgUnitID)
);
""";
        var responsibleOwners = new HashSet<long>();
        await using (var cmd = new SqlCommand(responsibleOwnersSql, db))
        {
            cmd.Parameters.AddWithValue("@company", CompanyId);
            cmd.Parameters.AddWithValue("@user", UserId);
            await using var reader = await cmd.ExecuteReaderAsync(token);
            while (await reader.ReadAsync(token)) responsibleOwners.Add(reader.GetInt64(0));
        }

        var access = new Dictionary<long, bool>();
        var result = new List<object>();
        foreach (var row in candidates)
        {
            if (!access.TryGetValue(row.OwnerId, out var visible))
                access[row.OwnerId] = visible = responsibleOwners.Contains(row.OwnerId)
                    || await RowAllowed(db, null, row.OwnerId, "VIEW", token);
            if (!visible) continue;
            result.Add(new {
                id = row.Id, number = row.Number,
                startDate = DateOnly.FromDateTime(row.Start), endDate = DateOnly.FromDateTime(row.End),
                origin = row.Origin, destination = row.Destination, total = row.Total,
                flatFare = row.FlatFare, employee = row.Name, nickname = row.Nickname,
                department = row.Department, division = row.Division, vehicle = row.Vehicle,
                status = row.Status, claimDate = DateOnly.FromDateTime(row.ClaimDate), purpose = row.Purpose,
                workPlace = row.WorkPlace, startTime = row.StartTime, endTime = row.EndTime
            });
        }
        return Ok(new { items = result });
    }

    private sealed record DashboardRow(long Id, string Number, long OwnerId, DateTime Start,
        DateTime End, string Origin, string Destination, decimal Total, bool FlatFare,
        string Name, string Nickname, string Department, string Division, string Vehicle, string Status, DateTime ClaimDate, string Purpose,
        string WorkPlace, TimeOnly? StartTime, TimeOnly? EndTime);
}
