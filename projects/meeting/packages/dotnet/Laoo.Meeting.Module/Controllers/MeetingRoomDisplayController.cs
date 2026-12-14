using System.Data;
using System.Security.Claims;
using LaooMeetingApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooMeetingApi.Controllers;

[ApiController, Authorize, Route("api/company/meeting-room-display")]
[RequireCompanyProject("LAOO_MEETING")]
public sealed class MeetingRoomDisplayController(IConfiguration configuration, IWebHostEnvironment environment) : ControllerBase
{
    private async Task<(SqlConnection? Connection, long Company)> Open(CancellationToken token)
    {
        if (User.FindFirstValue("user_type") != "COMPANY_USER" ||
            !long.TryParse(User.FindFirstValue("company_id"), out var company) || company <= 0)
            return (null, 0);
        var db = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await db.OpenAsync(token);
        if (!await MeetingFoodPlanAccess.Allowed(db, User, "VIEW", token, "22007"))
        {
            await db.DisposeAsync();
            return (null, 0);
        }
        return (db, company);
    }

    [HttpGet]
    public async Task<IActionResult> Rooms(CancellationToken token)
    {
        var (connection, company) = await Open(token);
        if (connection is null) return Forbid();
        await using var db = connection;
        await using var cmd = new SqlCommand("SELECT RoomID,RoomNameTH,RoomImageUrl FROM dbo.TDADMeetingRoom WHERE CompanyID=@company AND IsActive=1 ORDER BY RoomCode,RoomID", db);
        cmd.Parameters.AddWithValue("@company", company);
        await using var reader = await cmd.ExecuteReaderAsync(token);
        var rooms = new List<object>();
        while (await reader.ReadAsync(token))
            rooms.Add(new { id=reader.GetInt64(0), name=reader.GetString(1), hasImage=!reader.IsDBNull(2) && !string.IsNullOrWhiteSpace(reader.GetString(2)) });
        return Ok(rooms);
    }

    [HttpGet("{id:long}")]
    public async Task<IActionResult> Room(long id, CancellationToken token)
    {
        var (connection, company) = await Open(token);
        if (connection is null) return Forbid();
        await using var db = connection;
        const string sql = """
SELECT R.RoomNameTH, R.RoomImageUrl,
       ISNULL(C.DisplayShowSubject,0),ISNULL(C.DisplayShowRequester,0),D.Layout,GETDATE(),ISNULL(Setup.YearFormat,'AD'),
       CASE WHEN (D.Layout='navy' AND C.NavyImage IS NOT NULL) OR (D.Layout='light' AND C.LightImage IS NOT NULL) THEN C.ImageRevision END
FROM dbo.TDADMeetingRoom R
JOIN dbo.TDSTCompanySetUp Setup ON Setup.CompanyID=R.CompanyID
LEFT JOIN dbo.TDSTCompanySetupSystemMeeting C ON C.CompanyID=R.CompanyID AND C.ProjectID=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_MEETING')
CROSS APPLY (VALUES (COALESCE(R.DisplayLayoutOverride,C.DisplayLayout,'light'))) D(Layout)
WHERE R.CompanyID=@company AND R.RoomID=@id AND R.IsActive=1;
SELECT S.StartDateTime,S.EndDateTime,
       CASE WHEN ISNULL(C.DisplayShowSubject,0)=1 THEN B.Subject ELSE NULL END,
       CASE WHEN ISNULL(C.DisplayShowRequester,0)=1 THEN COALESCE(NULLIF(E.FullName,N''),NULLIF(U.DisplayName,N''),U.Username) ELSE NULL END
FROM dbo.TDADMeetingRoomBooking B
JOIN dbo.TDADMeetingRoomBookingSlot S ON S.BookingID=B.BookingID AND S.CompanyID=B.CompanyID
LEFT JOIN dbo.TDSTCompanySetupSystemMeeting C ON C.CompanyID=B.CompanyID AND C.ProjectID=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_MEETING')
LEFT JOIN dbo.TDADUser U ON U.CompanyID=B.CompanyID AND U.UserID=B.RequesterUserID
OUTER APPLY (SELECT TOP(1) e.FullName FROM dbo.TDADUserEmployee ue JOIN dbo.TDADEmployee e ON e.EmployeeID=ue.EmployeeID AND e.CompanyID=ue.CompanyID WHERE ue.CompanyID=B.CompanyID AND ue.UserID=B.RequesterUserID AND ue.IsActive=1 ORDER BY ue.UserEmployeeID) E
WHERE B.CompanyID=@company AND B.RoomID=@id AND B.BookingStatus='APPROVED'
 AND S.StartDateTime < DATEADD(day,1,CONVERT(date,GETDATE())) AND S.EndDateTime > CONVERT(date,GETDATE())
ORDER BY S.StartDateTime,S.BookingSlotID;
""";
        await using var cmd = new SqlCommand(sql, db);
        cmd.Parameters.AddWithValue("@company", company); cmd.Parameters.AddWithValue("@id", id);
        await using var reader = await cmd.ExecuteReaderAsync(token);
        if (!await reader.ReadAsync(token)) return NotFound();
        var name=reader.GetString(0); var hasImage=!reader.IsDBNull(1) && !string.IsNullOrWhiteSpace(reader.GetString(1));
        var subject=reader.GetBoolean(2); var requester=reader.GetBoolean(3); var layout=reader.GetString(4); var now=reader.GetDateTime(5); var yearFormat=reader.GetString(6);
        var revision=reader.IsDBNull(7)?null:reader.GetGuid(7).ToString("N");
        await reader.NextResultAsync(token);
        var bookings = new List<object>();
        while (await reader.ReadAsync(token))
            bookings.Add(new { start=reader.GetDateTime(0), end=reader.GetDateTime(1), subject=reader.IsDBNull(2)?null:reader.GetString(2), requester=reader.IsDBNull(3)?null:reader.GetString(3) });
        return Ok(new { id, name, hasImage, showSubject=subject, showRequester=requester, layout, backgroundRevision=revision, serverTime=now, yearFormat, bookings });
    }

    [HttpGet("background/{layout}")]
    public async Task<IActionResult> Background(string layout, CancellationToken token)
    {
        if (layout is not ("light" or "navy")) return NotFound();
        var (connection, company) = await Open(token);
        if (connection is null) return Forbid();
        await using var db = connection;
        await using var cmd = new SqlCommand("SELECT CASE WHEN @layout='navy' THEN NavyImage ELSE LightImage END FROM dbo.TDSTCompanySetupSystemMeeting WHERE CompanyID=@company AND ProjectID=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_MEETING')", db);
        cmd.Parameters.AddWithValue("@company", company);
        cmd.Parameters.AddWithValue("@layout", layout);
        if (await cmd.ExecuteScalarAsync(token) is not byte[] bytes) return NotFound();
        Response.Headers["Cache-Control"]="private, no-store";
        return File(bytes, bytes[0]==137?"image/png":"image/jpeg");
    }

    [HttpGet("{id:long}/image")]
    public async Task<IActionResult> Image(long id, CancellationToken token)
    {
        var (connection, company) = await Open(token);
        if (connection is null) return Forbid();
        await using var db = connection;
        await using var cmd = new SqlCommand("SELECT RoomImageUrl FROM dbo.TDADMeetingRoom WHERE CompanyID=@company AND RoomID=@id AND IsActive=1", db);
        cmd.Parameters.AddWithValue("@company", company); cmd.Parameters.AddWithValue("@id", id);
        var stored = Convert.ToString(await cmd.ExecuteScalarAsync(token));
        if (string.IsNullOrWhiteSpace(stored) || !stored.StartsWith("/uploads/meeting-rooms/", StringComparison.OrdinalIgnoreCase)) return NotFound();
        var name=Path.GetFileName(stored);
        var path=Path.Combine(environment.WebRootPath ?? Path.Combine(environment.ContentRootPath,"wwwroot"),"uploads","meeting-rooms",name);
        if (!System.IO.File.Exists(path)) return NotFound();
        var type=Path.GetExtension(name).ToLowerInvariant() switch { ".png"=>"image/png", ".webp"=>"image/webp", ".gif"=>"image/gif", _=>"image/jpeg" };
        return PhysicalFile(path,type);
    }
}
