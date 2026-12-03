using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

public sealed partial class TravelClaimController
{
    [HttpGet("{id:long}/employee-history")]
    public async Task<IActionResult> EmployeeTravelHistory(long id, [FromQuery] DateOnly from, [FromQuery] DateOnly to, CancellationToken token)
    {
        if (CompanyId <= 0 || UserId <= 0 || from == default || to == default || from > to || to.Year > 9998)
            return BadRequest(new { message = "กรุณาระบุช่วงวันที่ให้ถูกต้อง" });
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (!await CanViewApprovalDetail(db, id, token)) return Forbid();
        var owner = await ClaimOwner(db, null, id, false, token);
        if (owner is null) return NotFound();
        if (!await RowAllowed(db, null, owner.Value, "VIEW", token)) return Forbid();
        await using var command = new SqlCommand("""
SELECT Id,ClaimNo,ClaimDate,Origin,Destination,COALESCE(Purpose,N''),COALESCE(WorkPlace,N''),TotalAmount,COALESCE(ApprovalStatus,'DRAFT'),
       COALESCE(FuelAmount,0),COALESCE(LodgingAmount,0),COALESCE(Toll,0),COALESCE(Parking,0),COALESCE(PublicTransport,0)
FROM dbo.TDSTTravelClaim
WHERE CompanyID=@company AND UserID=@owner AND Id<>@current AND ClaimDate>=@from AND ClaimDate<DATEADD(day,1,@to)
ORDER BY ClaimDate DESC,Id DESC;
""", db);
        command.Parameters.Add("@company", SqlDbType.BigInt).Value = CompanyId;
        command.Parameters.Add("@owner", SqlDbType.BigInt).Value = owner.Value;
        command.Parameters.Add("@current", SqlDbType.BigInt).Value = id;
        command.Parameters.Add("@from", SqlDbType.Date).Value = from.ToDateTime(TimeOnly.MinValue);
        command.Parameters.Add("@to", SqlDbType.Date).Value = to.ToDateTime(TimeOnly.MinValue);
        var items = new List<object>();
        await using var reader = await command.ExecuteReaderAsync(token);
        while (await reader.ReadAsync(token))
            items.Add(new { id=reader.GetInt64(0), number=reader.GetString(1), date=reader.GetDateTime(2).ToString("yyyy-MM-dd"), origin=reader.GetString(3), destination=reader.GetString(4), purpose=reader.GetString(5), workPlace=reader.GetString(6), total=reader.GetDecimal(7), status=reader.GetString(8), fuel=reader.GetDecimal(9), lodging=reader.GetDecimal(10), toll=reader.GetDecimal(11), parking=reader.GetDecimal(12), transport=reader.GetDecimal(13) });
        return Ok(new { items });
    }
}
