using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class EmployeeSchedulesController
{
    [HttpGet("employees/{employeeId:long}/group-history")]
    public async Task<IActionResult> GroupHistory(long employeeId, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var connection = await Open(token);
        if (!await Can(connection, "VIEW", token)) return Forbid();
        await using var command = new SqlCommand("""
            SELECT G.GroupName, A.EffectiveFrom, A.EffectiveTo, A.Reason
            FROM dbo.TDTMWorkScheduleGroupAssignment A
            JOIN dbo.TDTMWorkScheduleGroup G ON G.CompanyID=A.CompanyID AND G.WorkScheduleGroupID=A.WorkScheduleGroupID
            WHERE A.CompanyID=@C AND A.EmployeeID=@E AND A.IsActive=1
            ORDER BY A.EffectiveFrom DESC, A.WorkScheduleGroupAssignmentID DESC
            """, connection);
        Add(command, "@C", SqlDbType.BigInt, company);
        Add(command, "@E", SqlDbType.BigInt, employeeId);
        await using var reader = await command.ExecuteReaderAsync(token);
        var rows = new List<object>();
        while (await reader.ReadAsync(token))
            rows.Add(new { groupName = reader.GetString(0), effectiveFrom = DateOnly.FromDateTime(reader.GetDateTime(1)), effectiveTo = reader.IsDBNull(2) ? (DateOnly?)null : DateOnly.FromDateTime(reader.GetDateTime(2)), reason = reader.IsDBNull(3) ? null : reader.GetString(3) });
        return Ok(rows);
    }
}
