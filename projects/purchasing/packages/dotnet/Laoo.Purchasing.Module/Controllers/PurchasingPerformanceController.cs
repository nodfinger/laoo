using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooPurchasingModule.Controllers;

[Authorize, ApiController, Route("api/purchasing/performance")]
public sealed class PurchasingPerformanceController(IConfiguration configuration) : ControllerBase
{
    [HttpGet]
    public async Task<IActionResult> Get(CancellationToken token)
    {
        if (!long.TryParse(User.FindFirst("company_id")?.Value, out var company) ||
            !long.TryParse(User.FindFirst("user_id")?.Value, out var user)) return Forbid();
        await using var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_PURCHASING", "69005", "VIEW", token)) return Forbid();
        await using var query = new SqlCommand("""
DECLARE @now datetime2=SYSUTCDATETIME();
SELECT h.RequestNo document,d.ItemText item,a.CreatedAt approved,
 h.RequesterUserID requesterId,COALESCE(req.DisplayName,req.Username) requester,
 rd.NameTH requestDiv,rp.NameTH requestDept,owner.UserID ownerId,
 COALESCE(e.FullName,owner.DisplayName,owner.Username) owner,od.NameTH ownerDiv,op.NameTH ownerDept,
 CAST(CASE WHEN JSON_VALUE(task.state,'$.Status')='COMPLETED' OR EXISTS
 (SELECT 1 FROM OPENJSON(task.state,'$.Done') WHERE value IN ('COMPLETED','REQUESTER_CLOSE','SAVE_WORK')) THEN 1 ELSE 0 END AS bit) closed,
 CASE WHEN JSON_VALUE(a.StateJson,'$.TimingVersion')='1' THEN hist.activeMs END elapsedMs,
 TRY_CONVERT(decimal(18,4),JSON_VALUE(lim.duration,'$.value')) *
 CASE JSON_VALUE(lim.duration,'$.unit') WHEN 'day' THEN 86400000 WHEN 'hour' THEN 3600000 END limitMs,
 CASE WHEN JSON_VALUE(task.state,'$.EvaluationCompleted')='true' THEN rating.Score END score,
 hist.receiveMs,hist.assignMs,hist.startMs,hist.closeMs,JSON_QUERY(a.StateJson,'$.StageStandards') stageLimits
FROM dbo.TDAPPurchaseRequest h
CROSS APPLY dbo.PurchasingQueueItems(@company,@user,h.RequestID) visible
JOIN dbo.TDAPPurchaseRequestDetail d ON d.RequestID=h.RequestID AND d.DetailID=visible.DetailID
LEFT JOIN dbo.TDSTDocumentWork w ON w.CompanyID=h.CompanyID AND w.DocumentID=h.RequestID AND w.MenuCode='69002'
LEFT JOIN dbo.TDSTDocumentWorkHistory a ON a.CompanyID=h.CompanyID AND a.DocumentID=h.RequestID AND a.MenuCode='69002' AND a.Revision=0
OUTER APPLY (SELECT COALESCE((SELECT value FROM OPENJSON(w.StateJson,'$.Tasks') WHERE [key]=CONVERT(nvarchar(30),d.DetailID)),CASE WHEN JSON_QUERY(w.StateJson,'$.Tasks') IS NULL THEN w.StateJson ELSE a.StateJson END) state) task
LEFT JOIN dbo.TDADUser owner ON owner.CompanyID=h.CompanyID AND owner.UserID=COALESCE(TRY_CONVERT(bigint,JSON_VALUE(task.state,'$.ResponsibleUserId')),h.ResponsibleUserID)
LEFT JOIN dbo.TDADUser req ON req.CompanyID=h.CompanyID AND req.UserID=h.RequesterUserID
OUTER APPLY (SELECT TOP(1) emp.* FROM dbo.TDADUserEmployee ue JOIN dbo.TDADEmployee emp ON emp.EmployeeID=ue.EmployeeID AND emp.CompanyID=ue.CompanyID WHERE ue.CompanyID=h.CompanyID AND ue.UserID=owner.UserID ORDER BY ue.IsActive DESC,emp.IsActive DESC,emp.EmployeeID) e
LEFT JOIN dbo.TDADOrganizationUnit od ON od.CompanyID=h.CompanyID AND od.OrgUnitID=e.DivisionOrgUnitID
LEFT JOIN dbo.TDADOrganizationUnit op ON op.CompanyID=h.CompanyID AND op.OrgUnitID=e.DepartmentOrgUnitID
LEFT JOIN dbo.TDADOrganizationUnit rd ON rd.CompanyID=h.CompanyID AND rd.OrgUnitID=h.DivisionID
LEFT JOIN dbo.TDADOrganizationUnit rp ON rp.CompanyID=h.CompanyID AND rp.OrgUnitID=h.DepartmentID
OUTER APPLY (SELECT COALESCE((SELECT JSON_QUERY(value,'$.duration') FROM OPENJSON(a.StateJson,'$.TimeSettings.employees') WHERE TRY_CONVERT(bigint,JSON_VALUE(value,'$.employeeId'))=e.EmployeeID),JSON_QUERY(a.StateJson,'$.TimeSettings.total')) duration) lim
OUTER APPLY (SELECT TOP(1) v.Score FROM dbo.TDSTDocumentWorkHistory v WHERE v.CompanyID=h.CompanyID AND v.DocumentID=h.RequestID AND v.MenuCode='69002' AND v.EventCode='EVALUATE' AND TRY_CONVERT(bigint,JSON_VALUE(v.StateJson,'$.TaskId'))=d.DetailID ORDER BY v.Revision DESC) rating
OUTER APPLY (SELECT SUM(CASE WHEN t.stopped=1 THEN 0 ELSE DATEDIFF_BIG(millisecond,t.CreatedAt,t.untilAt) END) activeMs,
 SUM(CASE WHEN EventCode='RECEIVE_WORK' THEN stage END) receiveMs,
 SUM(CASE WHEN EventCode='ASSIGN_RESPONSIBILITY' THEN stage END) assignMs,
 SUM(CASE WHEN EventCode='START_WORK' THEN stage END) startMs,
 SUM(CASE WHEN EventCode IN ('FINISH_WORK','SAVE_WORK','COMPLETED') THEN stage END) closeMs
 FROM (SELECT v.CreatedAt,LEAD(v.CreatedAt,1,@now) OVER(ORDER BY v.Revision) untilAt,
 v.EventCode,TRY_CONVERT(bigint,JSON_VALUE(v.StateJson,'$.StageElapsedMs')) stage,
 TRY_CONVERT(int,JSON_VALUE(v.StateJson,'$.ClockStopped')) stopped
 FROM dbo.TDSTDocumentWorkHistory v WHERE v.CompanyID=h.CompanyID AND v.DocumentID=h.RequestID AND v.MenuCode='69002'
 AND (v.Revision=0 OR TRY_CONVERT(bigint,JSON_VALUE(v.StateJson,'$.TaskId'))=d.DetailID)) t) hist
WHERE h.CompanyID=@company AND h.StatusCode='APPROVED' ORDER BY a.CreatedAt DESC,h.RequestID DESC,d.DetailID;
""", db);
        query.Parameters.AddWithValue("@company",company);
        query.Parameters.AddWithValue("@user",user);
        await using var reader = await query.ExecuteReaderAsync(token);
        var rows = new List<Dictionary<string,object?>>();
        while (await reader.ReadAsync(token))
        {
            var row = new Dictionary<string,object?>();
            for (var i=0;i<reader.FieldCount;i++)
                row[reader.GetName(i)] = reader.IsDBNull(i) ? null : reader.GetValue(i) is DateTime date ? DateTime.SpecifyKind(date,DateTimeKind.Utc) : reader.GetValue(i);
            rows.Add(row);
        }
        return Ok(new { rows });
    }
}
