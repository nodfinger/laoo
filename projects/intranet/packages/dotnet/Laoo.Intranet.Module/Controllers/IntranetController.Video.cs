using System.Data;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.Extensions.DependencyInjection;
using System.Security.Claims;
using System.Text.Json;

namespace LaooIntranetModule.Controllers;

public sealed partial class IntranetController
{
    public sealed record VideoGrant(long ContentId, DateTimeOffset Expires, Dictionary<string, string[]> Claims);

    [HttpPost("approvals/{id:long}/video-playback")]
    public async Task<IActionResult> ApprovalVideoPlayback(long id, CancellationToken token)
    {
        var access = await ViewApprovalVideo(id, token);
        if (access is not PhysicalFileResult) return access;
        var expires = DateTimeOffset.UtcNow.AddMinutes(30);
        if (long.TryParse(User.FindFirst("exp")?.Value, out var exp))
            expires = expires < DateTimeOffset.FromUnixTimeSeconds(exp) ? expires : DateTimeOffset.FromUnixTimeSeconds(exp);
        var grant = new VideoGrant(id, expires, User.Claims.GroupBy(x => x.Type).ToDictionary(x => x.Key, x => x.Select(c => c.Value).ToArray()));
        var protector = HttpContext.RequestServices.GetRequiredService<IDataProtectionProvider>().CreateProtector("Intranet.ApprovalVideo.Playback.v1");
        var ticket = protector.Protect(JsonSerializer.Serialize(grant));
        return Ok(new { url = $"{Request.Scheme}://{Request.Host}{Request.PathBase}/api/company/intranet/approvals/{id}/video-stream?ticket={Uri.EscapeDataString(ticket)}" });
    }

    [AllowAnonymous, HttpGet("approvals/{id:long}/video-stream")]
    public async Task<IActionResult> ApprovalVideoStream(long id, [FromQuery] string? ticket, CancellationToken token)
    {
        if (string.IsNullOrEmpty(ticket) || ticket.Length > 16000) return Unauthorized();
        VideoGrant? grant;
        try {
            var protector = HttpContext.RequestServices.GetRequiredService<IDataProtectionProvider>().CreateProtector("Intranet.ApprovalVideo.Playback.v1");
            grant = JsonSerializer.Deserialize<VideoGrant>(protector.Unprotect(ticket));
        } catch { return Unauthorized(); }
        if (grant is null || grant.ContentId != id || grant.Expires <= DateTimeOffset.UtcNow) return Unauthorized();
        HttpContext.User = new ClaimsPrincipal(new ClaimsIdentity(grant.Claims.SelectMany(x => x.Value.Select(value => new Claim(x.Key, value))), "ApprovalVideoPlayback"));
        Response.Headers.CacheControl = "private, no-store";
        Response.Headers["Referrer-Policy"] = "no-referrer";
        return await ViewApprovalVideo(id, token);
    }

    async Task<IActionResult> ViewApprovalVideo(long id, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43003", "VIEW", token)) return Forbid();
        var employee = await CurrentEmployee(c, company, user, token);
        var admin = await IsCompanyAdmin(c, company, user, token);
        if (!admin && !await ApproverPermission(c, company, employee, token)) return Forbid();
        await using var q = new SqlCommand("SELECT COUNT(*) FROM dbo.TDINContent c WHERE c.CompanyID=@co AND c.ContentID=@id AND c.IsActive=1 AND c.ContentTypeCode=N'VIDEO' AND c.StatusCode IN(N'PENDING_APPROVAL',N'RETURNED',N'PUBLISHED') AND (@admin=1 OR c.ApproverEmployeeID=@employee OR (c.ApproverEmployeeID IS NULL AND (c.StatusCode=N'PENDING_APPROVAL' OR EXISTS (SELECT 1 FROM dbo.TDINContentApprovalHistory h WHERE h.CompanyID=c.CompanyID AND h.ContentID=c.ContentID AND h.ActionBy=@user))))", c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@admin",SqlDbType.Bit,admin); P(q,"@employee",SqlDbType.BigInt,employee); P(q,"@user",SqlDbType.BigInt,user);
        if (Convert.ToInt32(await q.ExecuteScalarAsync(token)) == 0) return NotFound();
        var path = Path.Combine(AppContext.BaseDirectory, "intranet-video", company.ToString(), id + ".mp4");
        return System.IO.File.Exists(path) ? PhysicalFile(path, "video/mp4", enableRangeProcessing: true) : NotFound();
    }

    [HttpPost("contents/{id:long}/editor-video-playback")]
    public async Task<IActionResult> EditorVideoPlayback(long id, CancellationToken token)
    {
        var access = await ViewEditorVideo(id, token);
        if (access is not PhysicalFileResult) return access;
        var expires = DateTimeOffset.UtcNow.AddMinutes(30);
        if (long.TryParse(User.FindFirst("exp")?.Value, out var exp))
            expires = expires < DateTimeOffset.FromUnixTimeSeconds(exp) ? expires : DateTimeOffset.FromUnixTimeSeconds(exp);
        var grant = new VideoGrant(id, expires, User.Claims.GroupBy(x => x.Type).ToDictionary(x => x.Key, x => x.Select(c => c.Value).ToArray()));
        var protector = HttpContext.RequestServices.GetRequiredService<IDataProtectionProvider>().CreateProtector("Intranet.EditorVideo.Playback.v1");
        var ticket = protector.Protect(JsonSerializer.Serialize(grant));
        return Ok(new { url = $"{Request.Scheme}://{Request.Host}{Request.PathBase}/api/company/intranet/contents/{id}/editor-video-stream?ticket={Uri.EscapeDataString(ticket)}" });
    }

    [AllowAnonymous, HttpGet("contents/{id:long}/editor-video-stream")]
    public async Task<IActionResult> EditorVideoStream(long id, [FromQuery] string? ticket, CancellationToken token)
    {
        if (string.IsNullOrEmpty(ticket) || ticket.Length > 16000) return Unauthorized();
        VideoGrant? grant;
        try {
            var protector = HttpContext.RequestServices.GetRequiredService<IDataProtectionProvider>().CreateProtector("Intranet.EditorVideo.Playback.v1");
            grant = JsonSerializer.Deserialize<VideoGrant>(protector.Unprotect(ticket));
        } catch { return Unauthorized(); }
        if (grant is null || grant.ContentId != id || grant.Expires <= DateTimeOffset.UtcNow) return Unauthorized();
        HttpContext.User = new ClaimsPrincipal(new ClaimsIdentity(grant.Claims.SelectMany(x => x.Value.Select(value => new Claim(x.Key, value))), "EditorVideoPlayback"));
        Response.Headers.CacheControl = "private, no-store";
        Response.Headers["Referrer-Policy"] = "no-referrer";
        return await ViewEditorVideo(id, token);
    }

    async Task<IActionResult> ViewEditorVideo(long id, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43002", "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("SELECT COUNT(*) FROM dbo.TDINContent WHERE CompanyID=@co AND ContentID=@id AND IsActive=1 AND ContentTypeCode=N'VIDEO'", c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id);
        if (Convert.ToInt32(await q.ExecuteScalarAsync(token)) == 0) return NotFound();
        var path = Path.Combine(AppContext.BaseDirectory, "intranet-video", company.ToString(), id + ".mp4");
        return System.IO.File.Exists(path) ? PhysicalFile(path, "video/mp4", enableRangeProcessing: true) : NotFound();
    }

    [HttpPost("contents/{id:long}/video-playback")]
    public async Task<IActionResult> VideoPlayback(long id, CancellationToken token)
    {
        var access = await ViewVideo(id, token);
        if (access is not PhysicalFileResult) return access;
        var expires = DateTimeOffset.UtcNow.AddMinutes(30);
        if (long.TryParse(User.FindFirst("exp")?.Value, out var exp))
            expires = expires < DateTimeOffset.FromUnixTimeSeconds(exp) ? expires : DateTimeOffset.FromUnixTimeSeconds(exp);
        var grant = new VideoGrant(id, expires, User.Claims.GroupBy(x => x.Type).ToDictionary(x => x.Key, x => x.Select(c => c.Value).ToArray()));
        var protector = HttpContext.RequestServices.GetRequiredService<IDataProtectionProvider>().CreateProtector("Intranet.Video.Playback.v1");
        var ticket = protector.Protect(JsonSerializer.Serialize(grant));
        return Ok(new { url = $"{Request.Scheme}://{Request.Host}{Request.PathBase}/api/company/intranet/contents/{id}/video-stream?ticket={Uri.EscapeDataString(ticket)}" });
    }

    [AllowAnonymous, HttpGet("contents/{id:long}/video-stream")]
    public async Task<IActionResult> VideoStream(long id, [FromQuery] string? ticket, CancellationToken token)
    {
        if (string.IsNullOrEmpty(ticket) || ticket.Length > 16000) return Unauthorized();
        VideoGrant? grant;
        try {
            var protector = HttpContext.RequestServices.GetRequiredService<IDataProtectionProvider>().CreateProtector("Intranet.Video.Playback.v1");
            grant = JsonSerializer.Deserialize<VideoGrant>(protector.Unprotect(ticket));
        } catch { return Unauthorized(); }
        if (grant is null || grant.ContentId != id || grant.Expires <= DateTimeOffset.UtcNow) return Unauthorized();
        HttpContext.User = new ClaimsPrincipal(new ClaimsIdentity(grant.Claims.SelectMany(x => x.Value.Select(value => new Claim(x.Key, value))), "VideoPlayback"));
        Response.Headers.CacheControl = "private, no-store";
        Response.Headers["Referrer-Policy"] = "no-referrer";
        return await ViewVideo(id, token);
    }
    [HttpGet("contents/{id:long}/video")]
    public async Task<IActionResult> ViewVideo(long id, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43004", "VIEW", token)) return Forbid();
        var employee = await CurrentEmployee(c, company, user, token);
        var department = await CurrentDepartment(c, company, employee, token);
        await using var q = new SqlCommand("""
SELECT COUNT(*) FROM dbo.TDINContent x
JOIN dbo.TDSTCompanySetupSystemIntranet s ON s.CompanyID=x.CompanyID
WHERE x.CompanyID=@co AND x.ContentID=@id AND x.ContentTypeCode=N'VIDEO' AND x.IsActive=1 AND x.IsDisplayed=1 AND x.StatusCode=N'PUBLISHED'
AND x.PublishAt<=SYSUTCDATETIME() AND (x.ExpireAt IS NULL OR x.ExpireAt>SYSUTCDATETIME())
AND (x.TargetMode=N'ALL' OR (x.TargetMode=N'EMPLOYEE' AND EXISTS(SELECT 1 FROM dbo.TDINContentTargetEmployee t WHERE t.CompanyID=x.CompanyID AND t.ContentID=x.ContentID AND t.EmployeeID=@employee)) OR (x.TargetMode=N'DEPARTMENT' AND EXISTS(SELECT 1 FROM dbo.TDINContentTargetDepartment t WHERE t.CompanyID=x.CompanyID AND t.ContentID=x.ContentID AND t.DepartmentOrgUnitID=@department)))
""", c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@employee",SqlDbType.BigInt,employee); P(q,"@department",SqlDbType.BigInt,department);
        if (Convert.ToInt32(await q.ExecuteScalarAsync(token)) == 0) return NotFound();
        var path = Path.Combine(AppContext.BaseDirectory, "intranet-video", company.ToString(), id + ".mp4");
        return System.IO.File.Exists(path) ? PhysicalFile(path, "video/mp4", enableRangeProcessing: true) : NotFound();
    }

    [HttpPost("contents/{id:long}/video")]
    [RequestSizeLimit(1049000000)]
    [RequestFormLimits(MultipartBodyLengthLimit = 1049000000)]
    public async Task<IActionResult> UploadVideo(long id, IFormFile? file, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43002", "EDIT", token)) return Forbid();
        await using var q = new SqlCommand("SELECT s.VideoMaxMb FROM dbo.TDINContent x JOIN dbo.TDSTCompanySetupSystemIntranet s ON s.CompanyID=x.CompanyID WHERE x.CompanyID=@co AND x.ContentID=@id AND x.CreateBy=@user AND x.IsActive=1 AND x.ContentTypeCode=N'VIDEO' AND x.StatusCode IN(N'DRAFT',N'RETURNED',N'PUBLISHED')", c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@user",SqlDbType.BigInt,user);
        var limit = await q.ExecuteScalarAsync(token);
        if (limit is null) return NotFound();
        if (file is null || file.Length < 12 || file.Length > Convert.ToInt64(limit) * 1048576 || !string.Equals(Path.GetExtension(file.FileName), ".mp4", StringComparison.OrdinalIgnoreCase))
            return Bad("ไฟล์วิดีโอไม่ถูกต้อง", "เลือกไฟล์ MP4 ที่มีขนาดไม่เกินค่าที่ตั้งไว้");
        await using var stream = file.OpenReadStream();
        var header = new byte[12];
        if (await stream.ReadAsync(header.AsMemory(0, 12), token) != 12 || System.Text.Encoding.ASCII.GetString(header, 4, 4) != "ftyp") return Bad("ไฟล์วิดีโอไม่ถูกต้อง", "กรุณาเลือกไฟล์ MP4");
        var directory = Path.Combine(AppContext.BaseDirectory, "intranet-video", company.ToString());
        Directory.CreateDirectory(directory);
        var temporary = Path.Combine(directory, Guid.NewGuid().ToString("N") + ".tmp");
        try {
            await using (var output = System.IO.File.Create(temporary)) { await output.WriteAsync(header, token); await stream.CopyToAsync(output, token); }
            System.IO.File.Move(temporary, Path.Combine(directory, id + ".mp4"), true);
        } finally { if (System.IO.File.Exists(temporary)) System.IO.File.Delete(temporary); }
        await using var publish = new SqlCommand("UPDATE x SET StatusCode=N'PUBLISHED',PublishedAt=SYSUTCDATETIME() FROM dbo.TDINContent x JOIN dbo.TDSTCompanySetupSystemIntranet s ON s.CompanyID=x.CompanyID WHERE x.CompanyID=@co AND x.ContentID=@id AND x.CreateBy=@user AND x.StatusCode=N'DRAFT' AND s.RequireApprovalVideo=0", c);
        P(publish,"@co",SqlDbType.BigInt,company); P(publish,"@id",SqlDbType.BigInt,id); P(publish,"@user",SqlDbType.BigInt,user);
        await publish.ExecuteNonQueryAsync(token);
        return NoContent();
    }
}
