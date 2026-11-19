using System.Data;
using System.Security.Claims;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooIntranetModule.Controllers;

public sealed partial class IntranetController
{
    internal static string ResolveSavedContentStatus(string? previousStatus, string? previousType, string type, bool requiresApproval, bool videoUploadPending, bool submitForApproval)
    {
        if (!requiresApproval && !videoUploadPending) return "PUBLISHED";
        if (submitForApproval) return "PENDING_APPROVAL";
        if (previousStatus == "PENDING_APPROVAL" || (previousStatus == "PUBLISHED" && previousType == type)) return previousStatus;
        return "DRAFT";
    }
    async Task<IActionResult> SaveContent(long? id, IntranetContentInput input, CancellationToken token)
    {
        var error = ValidateContent(input);
        if (error is not null) return Bad("ข้อมูลเนื้อหาไม่ถูกต้อง", error);
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43002", id is null ? "CREATE" : "EDIT", token)) return Forbid();
        if (input.SubmitForApproval && !await SubmitPermission(c, company, user, token)) return Forbid();
        if (!await TargetsValid(c, company, input, token))
            return Bad("กลุ่มเป้าหมายไม่ถูกต้อง", "เลือกแผนกหรือพนักงานที่เปิดใช้งานในบริษัทเดียวกัน");
        await EnsureSettings(c, company, user, token);
        byte[]? image = null;
        if (!string.IsNullOrEmpty(input.ImageData))
        {
            if (input.Type is not ("NEWS" or "ACTIVITY" or "VIDEO") || input.ImageData.Length > 13981016) return Bad("รูปภาพไม่ถูกต้อง", "แนบรูปได้เฉพาะข่าว กิจกรรม หรือคลิป ขนาดไม่เกินค่าที่กำหนด");
            try { image = Convert.FromBase64String(input.ImageData); } catch (FormatException) { return Bad("รูปภาพไม่ถูกต้อง", "กรุณาเลือกไฟล์รูปภาพใหม่"); }
            await using var limit = new SqlCommand("SELECT CASE WHEN @type=N'NEWS' THEN NewsImageMaxMb ELSE ActivityImageMaxMb END FROM dbo.TDSTCompanySetupSystemIntranet WHERE CompanyID=@co", c);
            P(limit,"@type",SqlDbType.NVarChar,input.Type,20); P(limit,"@co",SqlDbType.BigInt,company);
            var max = Convert.ToInt32(await limit.ExecuteScalarAsync(token));
            if (input.Type == "ACTIVITY") max = Math.Min(max, 3);
            if (input.Type == "VIDEO") max = 3;
            if (image.Length == 0 || image.Length > max * 1024 * 1024 || !(image.Length >= 3 && image[0] == 255 && image[1] == 216 && image[2] == 255 || image.Length >= 8 && image.AsSpan(0,8).SequenceEqual(new byte[]{137,80,78,71,13,10,26,10}))) return Bad("รูปภาพไม่ถูกต้อง", $"เลือกไฟล์ JPG หรือ PNG ขนาดไม่เกิน {max} MB");
        }
        await using var tx = (SqlTransaction)await c.BeginTransactionAsync(token);
        long? resolvedApprover;
        int albumLimit;
        bool requiresApproval;
        await using (var policy = new SqlCommand("SELECT ActivityImageMaxMb, CASE @type WHEN N'ANNOUNCEMENT' THEN RequireApprovalAnnouncement WHEN N'DOCUMENT' THEN RequireApprovalDocument WHEN N'NEWS' THEN RequireApprovalNews WHEN N'ACTIVITY' THEN RequireApprovalActivity WHEN N'VIDEO' THEN RequireApprovalVideo ELSE RequireApproval END FROM dbo.TDSTCompanySetupSystemIntranet WITH (HOLDLOCK) WHERE CompanyID=@co", c, tx))
        {
            P(policy, "@co", SqlDbType.BigInt, company);
            P(policy, "@type", SqlDbType.NVarChar, input.Type, 20);
            await using var reader = await policy.ExecuteReaderAsync(token);
            if (!await reader.ReadAsync(token)) throw new InvalidOperationException("Intranet settings unavailable");
            resolvedApprover = input.ApproverEmployeeID;
            albumLimit = reader.GetInt32(0);
            requiresApproval = reader.GetBoolean(1);
        }
        if (requiresApproval && resolvedApprover is null)
        {
            await tx.RollbackAsync(token);
            return Bad("กรุณาเลือกผู้อนุมัติ", "ประเภทเนื้อหานี้ต้องระบุผู้อนุมัติก่อนบันทึก");
        }
        if (!requiresApproval) resolvedApprover = null;
        if (resolvedApprover is long selectedApprover)
        {
            await using var employeeCheck = new SqlCommand("""
SELECT COUNT(*) FROM dbo.TDADEmployee E
WHERE E.CompanyID=@co AND E.EmployeeID=@id AND E.IsActive=1
  AND EXISTS (SELECT 1 FROM dbo.TDADUserPermissionPoint P WHERE P.CompanyID=E.CompanyID AND P.ProjectID=@permissionProject AND P.EmployeeID=E.EmployeeID AND P.MenuCode=N'43002' AND P.PermissionPointCode=N'APPROVE' AND P.IsActive=1 AND P.IsAllowed=1)
""", c, tx);
            P(employeeCheck, "@co", SqlDbType.BigInt, company); P(employeeCheck, "@id", SqlDbType.BigInt, selectedApprover);
            P(employeeCheck, "@permissionProject", SqlDbType.BigInt, long.TryParse(User.FindFirstValue("project_id"), out var permissionProject) ? permissionProject : 0);
            if (Convert.ToInt32(await employeeCheck.ExecuteScalarAsync(token)) != 1)
                return Bad("ผู้อนุมัติไม่ถูกต้อง", "เลือกพนักงานที่ได้รับสิทธิ์อนุมัติเนื้อหา Intranet");
        }
        input = input with { ApproverEmployeeID = resolvedApprover };
        var albumImages = new List<byte[]>();
        if ((input.AlbumImages?.Count > 0 || input.RemovedAlbumIDs?.Count > 0) && input.Type != "ACTIVITY")
            return Bad("อัลบั้มไม่ถูกต้อง", "แนบอัลบั้มได้เฉพาะกิจกรรม");
        foreach (var encoded in input.AlbumImages ?? [])
        {
            if (string.IsNullOrEmpty(encoded) || encoded.Length > 13981016) return Bad("รูปอัลบั้มไม่ถูกต้อง", "เลือกรูปตามขนาดที่กำหนด");
            byte[] bytes;
            try { bytes = Convert.FromBase64String(encoded); }
            catch (FormatException) { return Bad("รูปอัลบั้มไม่ถูกต้อง", "กรุณาเลือกรูปใหม่"); }
            if (bytes.Length > albumLimit * 1048576 || !(bytes.Length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255 || bytes.Length >= 8 && bytes.AsSpan(0,8).SequenceEqual(new byte[]{137,80,78,71,13,10,26,10})))
                return Bad("รูปอัลบั้มไม่ถูกต้อง", "เลือกรูป JPG หรือ PNG ตามขนาดที่กำหนด");
            albumImages.Add(bytes);
        }
        long contentId;
        string? previousStatus = null, previousType = null;
        var code = string.IsNullOrWhiteSpace(input.Code) ? $"IN{DateTime.UtcNow:yyyyMMddHHmmssfff}" : input.Code.Trim().ToUpperInvariant();
        if (id is null)
        {
            const string sql = """
INSERT dbo.TDINContent(CompanyID,ProjectID,ContentCode,ContentTypeCode,Title,SummaryText,BodyText,SourceUrl,
 TargetMode,IsPinned,RequiresAcknowledgement,IsDisplayed,PublishAt,ExpireAt,ApproverEmployeeID,CreateBy)
OUTPUT INSERTED.ContentID
SELECT @co,ProjectID,@code,@type,@title,@summary,@body,@url,@target,@pinned,@ack,@displayed,@publish,@expire,@approver,@user
FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_INTRANET' AND IsActive=1;
""";
            await using var q = new SqlCommand(sql, c, tx);
            BindContent(q, company, user, code, input);
            contentId = Convert.ToInt64(await q.ExecuteScalarAsync(token));
        }
        else
        {
            await using (var existing = new SqlCommand("SELECT StatusCode,ContentTypeCode FROM dbo.TDINContent WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@co AND ContentID=@id AND CreateBy=@user AND IsActive=1", c, tx))
            {
                P(existing, "@co", SqlDbType.BigInt, company); P(existing, "@id", SqlDbType.BigInt, id); P(existing, "@user", SqlDbType.BigInt, user);
                await using var reader = await existing.ExecuteReaderAsync(token);
                if (!await reader.ReadAsync(token)) return Conflict(new { message = "แก้ไขเนื้อหาไม่ได้", description = "ไม่พบรายการที่เปิดใช้งานของผู้สร้าง" });
                previousStatus = reader.GetString(0); previousType = reader.GetString(1);
            }
            if (input.SubmitForApproval && previousStatus is not ("DRAFT" or "RETURNED"))
                return Conflict(new { message = "ส่งอนุมัติไม่ได้", description = "ส่งได้เฉพาะรายการแบบร่างหรือรายการที่ส่งกลับ" });
            const string sql = """
UPDATE dbo.TDINContent SET ContentCode=@code,ContentTypeCode=@type,Title=@title,SummaryText=@summary,
 BodyText=@body,SourceUrl=@url,TargetMode=@target,IsPinned=@pinned,RequiresAcknowledgement=@ack,IsDisplayed=@displayed,
 PublishAt=@publish,ExpireAt=@expire,ApproverEmployeeID=@approver,ReturnReason=NULL,
 UpdateBy=@user,UpdateDate=SYSUTCDATETIME()
WHERE CompanyID=@co AND ContentID=@id AND CreateBy=@user AND IsActive=1;
SELECT @@ROWCOUNT;
""";
            await using var q = new SqlCommand(sql, c, tx);
            BindContent(q, company, user, code, input); P(q, "@id", SqlDbType.BigInt, id);
            if (Convert.ToInt32(await q.ExecuteScalarAsync(token)) != 1)
            {
                await tx.RollbackAsync(token);
                return Conflict(new { message = "แก้ไขเนื้อหาไม่ได้", description = "ไม่พบรายการที่เปิดใช้งานของผู้สร้าง" });
            }
            contentId = id.Value;
            await Execute(c, tx, "DELETE dbo.TDINContentTargetDepartment WHERE CompanyID=@co AND ContentID=@id;DELETE dbo.TDINContentTargetEmployee WHERE CompanyID=@co AND ContentID=@id;", token, ("@co", company), ("@id", contentId));
        }
        await using (var imageCommand = new SqlCommand("UPDATE dbo.TDINContent SET ImageData=@image WHERE CompanyID=@co AND ContentID=@id", c, tx))
        {
            P(imageCommand,"@image",SqlDbType.VarBinary,image,-1); P(imageCommand,"@co",SqlDbType.BigInt,company); P(imageCommand,"@id",SqlDbType.BigInt,contentId);
            await imageCommand.ExecuteNonQueryAsync(token);
        }
        foreach (var department in input.DepartmentIDs.Distinct())
            await Execute(c, tx, "INSERT dbo.TDINContentTargetDepartment(CompanyID,ContentID,DepartmentOrgUnitID,CreateBy) VALUES(@co,@id,@target,@user)", token, ("@co", company), ("@id", contentId), ("@target", department), ("@user", user));
        foreach (var employee in input.EmployeeIDs.Distinct())
            await Execute(c, tx, "INSERT dbo.TDINContentTargetEmployee(CompanyID,ContentID,EmployeeID,CreateBy) VALUES(@co,@id,@target,@user)", token, ("@co", company), ("@id", contentId), ("@target", employee), ("@user", user));
        foreach (var imageId in input.RemovedAlbumIDs?.Distinct() ?? Enumerable.Empty<long>())
            await Execute(c, tx, "DELETE dbo.TDINActivityAlbumImage WHERE CompanyID=@co AND ContentID=@id AND ActivityAlbumImageID=@image", token, ("@co", company), ("@id", contentId), ("@image", imageId));
        foreach (var albumImage in albumImages)
        {
            await using var albumCommand = new SqlCommand("INSERT dbo.TDINActivityAlbumImage(CompanyID,ContentID,ImageData,CreateBy) VALUES(@co,@id,@image,@user)", c, tx);
            P(albumCommand, "@co", SqlDbType.BigInt, company); P(albumCommand, "@id", SqlDbType.BigInt, contentId);
            P(albumCommand, "@image", SqlDbType.VarBinary, albumImage, -1); P(albumCommand, "@user", SqlDbType.BigInt, user);
            await albumCommand.ExecuteNonQueryAsync(token);
        }
        var savedStatus = ResolveSavedContentStatus(previousStatus, previousType, input.Type, requiresApproval, input.VideoUploadPending, input.SubmitForApproval);
        await Execute(c, tx, "UPDATE dbo.TDINContent SET StatusCode=@status,SubmittedAt=CASE WHEN @submit=1 THEN SYSUTCDATETIME() ELSE SubmittedAt END WHERE CompanyID=@co AND ContentID=@id", token, ("@co", company), ("@id", contentId), ("@status", savedStatus), ("@submit", input.SubmitForApproval));
        await tx.CommitAsync(token);
        return Ok(new { id = contentId, code, status = savedStatus });
    }

    static string? ValidateContent(IntranetContentInput input)
    {
        if (input.VideoUploadPending && input.Type != "VIDEO") return "แนบคลิป MP4 ได้เฉพาะประเภท Video/คลิปเท่านั้น";
        if (string.IsNullOrWhiteSpace(input.Title)) return "ระบุชื่อเนื้อหา";
        if (!new[] { "NEWS", "ANNOUNCEMENT", "ACTIVITY", "DOCUMENT", "HOLIDAY", "VIDEO" }.Contains(input.Type.Trim().ToUpperInvariant())) return "ประเภทเนื้อหาไม่ถูกต้อง";
        if (!new[] { "ALL", "DEPARTMENT", "EMPLOYEE" }.Contains(input.TargetMode.Trim().ToUpperInvariant())) return "รูปแบบกลุ่มเป้าหมายไม่ถูกต้อง";
        if (!new[] { "ANNOUNCEMENT", "DOCUMENT" }.Contains(input.Type.Trim().ToUpperInvariant()) && (!input.TargetMode.Equals("ALL", StringComparison.OrdinalIgnoreCase) || input.RequiresAcknowledgement)) return "ประเภทเนื้อหานี้ต้องแสดงแก่พนักงานทุกคนและไม่บังคับรับทราบ";
        if (input.ExpireAt is not null && input.PublishAt >= input.ExpireAt) return "วันเวลาสิ้นสุดต้องมากกว่าวันเวลาเผยแพร่";
        if (input.TargetMode.Equals("DEPARTMENT", StringComparison.OrdinalIgnoreCase) && input.DepartmentIDs.Count == 0) return "เลือกแผนกอย่างน้อย 1 รายการ";
        if (input.TargetMode.Equals("EMPLOYEE", StringComparison.OrdinalIgnoreCase) && input.EmployeeIDs.Count == 0) return "เลือกพนักงานอย่างน้อย 1 รายการ";
        return null;
    }

    static void BindContent(SqlCommand q, long company, long user, string code, IntranetContentInput input)
    {
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@user", SqlDbType.BigInt, user);
        P(q, "@code", SqlDbType.NVarChar, code, 40); P(q, "@type", SqlDbType.NVarChar, input.Type.Trim().ToUpperInvariant(), 20);
        P(q, "@title", SqlDbType.NVarChar, input.Title.Trim(), 250); P(q, "@summary", SqlDbType.NVarChar, Clean(input.Summary), 1000);
        P(q, "@body", SqlDbType.NVarChar, Clean(input.Body)); P(q, "@url", SqlDbType.NVarChar, Clean(input.SourceUrl), 1000);
        P(q, "@target", SqlDbType.NVarChar, input.TargetMode.Trim().ToUpperInvariant(), 20);
        P(q, "@pinned", SqlDbType.Bit, input.IsPinned); P(q, "@ack", SqlDbType.Bit, input.RequiresAcknowledgement); P(q, "@displayed", SqlDbType.Bit, input.IsDisplayed ?? true);
        P(q, "@publish", SqlDbType.DateTime2, input.PublishAt); P(q, "@expire", SqlDbType.DateTime2, input.ExpireAt);
        P(q, "@approver", SqlDbType.BigInt, input.ApproverEmployeeID);
    }

    async Task<bool> TargetsValid(SqlConnection c, long company, IntranetContentInput input, CancellationToken token)
    {
        foreach (var id in input.EmployeeIDs.Distinct())
            if (!await EmployeeExists(c, company, id, token)) return false;
        foreach (var id in input.DepartmentIDs.Distinct())
        {
            await using var q = new SqlCommand("SELECT COUNT(*) FROM dbo.TDADOrganizationUnit WHERE CompanyID=@co AND OrgUnitID=@id AND UnitType=N'DEP' AND IsActive=1", c);
            P(q, "@co", SqlDbType.BigInt, company); P(q, "@id", SqlDbType.BigInt, id);
            if (Convert.ToInt32(await q.ExecuteScalarAsync(token)) != 1) return false;
        }
        return true;
    }

    async Task EnsureSettings(SqlConnection c, long company, long user, CancellationToken token)
    {
        await using var q = new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTCompanySetupSystemIntranet WHERE CompanyID=@co)
 INSERT dbo.TDSTCompanySetupSystemIntranet(CompanyID,ProjectID,CreateBy)
 SELECT @co,ProjectID,@user FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_INTRANET' AND IsActive=1;
""", c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@user", SqlDbType.BigInt, user);
        await q.ExecuteNonQueryAsync(token);
    }

    async Task<bool> EmployeeExists(SqlConnection c, long company, long id, CancellationToken token)
    {
        await using var q = new SqlCommand("SELECT COUNT(*) FROM dbo.TDADEmployee WHERE CompanyID=@co AND EmployeeID=@id AND IsActive=1", c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@id", SqlDbType.BigInt, id);
        return Convert.ToInt32(await q.ExecuteScalarAsync(token)) == 1;
    }

    async Task<long?> CurrentEmployee(SqlConnection c, long company, long user, CancellationToken token)
    {
        await using var q = new SqlCommand("SELECT TOP(1) EmployeeID FROM dbo.TDADUserEmployee WHERE CompanyID=@co AND UserID=@user AND IsActive=1 ORDER BY UserEmployeeID", c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@user", SqlDbType.BigInt, user);
        var value = await q.ExecuteScalarAsync(token);
        return value is null or DBNull ? null : Convert.ToInt64(value);
    }

    async Task<long?> CurrentDepartment(SqlConnection c, long company, long? employee, CancellationToken token)
    {
        if (employee is null) return null;
        await using var q = new SqlCommand("""
SELECT TOP(1) COALESCE(a.DepartmentOrgUnitID,e.DepartmentOrgUnitID)
FROM dbo.TDADEmployee e
OUTER APPLY(SELECT TOP(1) x.DepartmentOrgUnitID FROM dbo.TDADEmployeeOrganizationAssignment x
 WHERE x.CompanyID=e.CompanyID AND x.EmployeeID=e.EmployeeID AND x.IsActive=1
  AND x.EffectiveFrom<=CONVERT(date,SYSUTCDATETIME()) AND(x.EffectiveTo IS NULL OR x.EffectiveTo>=CONVERT(date,SYSUTCDATETIME()))
 ORDER BY x.EffectiveFrom DESC,x.EmployeeOrganizationAssignmentID DESC)a
WHERE e.CompanyID=@co AND e.EmployeeID=@employee AND e.IsActive=1;
""", c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@employee", SqlDbType.BigInt, employee);
        var value = await q.ExecuteScalarAsync(token);
        return value is null or DBNull ? null : Convert.ToInt64(value);
    }

    async Task<bool> IsCompanyAdmin(SqlConnection c, long company, long user, CancellationToken token)
    {
        await using var q = new SqlCommand("SELECT CASE WHEN EXISTS(SELECT 1 FROM dbo.TDADUser WHERE CompanyID=@co AND UserID=@user AND IsCompanyAdmin=1 AND IsActive=1) THEN 1 ELSE 0 END", c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@user", SqlDbType.BigInt, user);
        return Convert.ToBoolean(await q.ExecuteScalarAsync(token));
    }

    Task<bool> Can(SqlConnection c, string menu, string action, CancellationToken token) => CompanyMenuAccess.IsAllowedAsync(c, User, menu, action, token);
    async Task<bool> HasAnyView(SqlConnection c, CancellationToken token) { foreach (var menu in Menus) if (await Can(c, menu, "VIEW", token)) return true; return false; }
    bool Scope(out long company, out long user)
    {
        company = 0; user = 0;
        return string.Equals(User.FindFirstValue("user_type"), "COMPANY_USER", StringComparison.OrdinalIgnoreCase)
            && long.TryParse(User.FindFirstValue("company_id"), out company)
            && long.TryParse(User.FindFirstValue("user_id"), out user)
            && company > 0 && user > 0;
    }
    async Task<SqlConnection> Open(CancellationToken token) { var c = new SqlConnection(configuration.GetConnectionString("LaooDatabase")); await c.OpenAsync(token); return c; }
    static IActionResult Bad(string message, string description) => new BadRequestObjectResult(new { message, description });
    static string? Clean(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();
    static bool ValidServiceLink(string value)
    {
        if (value.StartsWith('/') && !value.StartsWith("//") && !value.Any(char.IsControl)) return true;
        return Uri.TryCreate(value, UriKind.Absolute, out var uri)
            && (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps)
            && string.IsNullOrEmpty(uri.UserInfo)
            && !value.Any(char.IsControl);
    }
    static void P(SqlCommand q, string name, SqlDbType type, object? value, int size = 0) { var p = size > 0 ? q.Parameters.Add(name, type, size) : q.Parameters.Add(name, type); p.Value = value ?? DBNull.Value; }
    static async Task<int> Execute(SqlConnection c, SqlTransaction tx, string sql, CancellationToken token, params (string, object?)[] values)
    { await using var q = new SqlCommand(sql, c, tx); foreach (var value in values) q.Parameters.AddWithValue(value.Item1, value.Item2 ?? DBNull.Value); return await q.ExecuteNonQueryAsync(token); }
    static async Task<object?> Scalar(SqlConnection c, string sql, long company, CancellationToken token)
    { await using var q = new SqlCommand(sql, c); P(q, "@co", SqlDbType.BigInt, company); return await q.ExecuteScalarAsync(token); }
    static async Task<List<Dictionary<string, object?>>> Rows(SqlCommand q, CancellationToken token)
    { var list = new List<Dictionary<string, object?>>(); await using var r = await q.ExecuteReaderAsync(token); while (await r.ReadAsync(token)) { var row = new Dictionary<string, object?>(StringComparer.OrdinalIgnoreCase); for (var i = 0; i < r.FieldCount; i++) row[r.GetName(i)] = r.IsDBNull(i) ? null : r.GetValue(i); list.Add(row); } return list; }
    static async Task<Dictionary<string, object>> Multi(SqlCommand q, CancellationToken token, string[] names)
    { var result = new Dictionary<string, object>(); await using var r = await q.ExecuteReaderAsync(token); var index = 0; do { var list = new List<Dictionary<string, object?>>(); while (await r.ReadAsync(token)) { var row = new Dictionary<string, object?>(StringComparer.OrdinalIgnoreCase); for (var i = 0; i < r.FieldCount; i++) row[r.GetName(i)] = r.IsDBNull(i) ? null : r.GetValue(i); list.Add(row); } result[names[index++]] = list; } while (index < names.Length && await r.NextResultAsync(token)); return result; }
}

public sealed record IntranetSettingsInput(
    bool IsEnabled,
    bool RequireApproval,
    long? DefaultApproverEmployeeID,
    int DefaultPublishDays,
    bool BirthdayEnabled,
    bool BirthdayAllowLike,
    bool BirthdayAllowMessage,
    bool BirthdayAllowImage,
    bool NewEmployeeWelcomeEnabled,
    bool NewEmployeeWelcomeAllowLike,
    bool NewEmployeeWelcomeAllowMessage,
    bool NewEmployeeWelcomeAllowImage,
    bool AnnualHolidayEnabled,
    bool OtherServicesEnabled,
    bool NewsEnabled,
    bool VideoEnabled,
    bool ActivityPhotosEnabled,
    int BirthdayDisplayDaysAfterBirthday,
    int NewEmployeeWelcomeDaysAfterStart,
    List<IntranetOtherServiceInput>? OtherServices,
    string? BirthdayDisplayMode = null,
    int? BirthdayDaysBefore = null,
    int? BirthdayDaysAfter = null,
    int? NewsImageMaxMb = null,
    int? ActivityImageMaxMb = null,
    string? NewsDisplayMode = null,
    bool? RequireApprovalAnnouncement = null,
    bool? RequireApprovalDocument = null,
    bool? RequireApprovalNews = null,
    bool? RequireApprovalActivity = null,
    bool? RequireApprovalVideo = null,
    int? VideoMaxMb = null,
    long? DefaultApproverAnnouncementID = null,
    long? DefaultApproverDocumentID = null,
    long? DefaultApproverNewsID = null,
    long? DefaultApproverActivityID = null,
    long? DefaultApproverVideoID = null,
    bool? ShowCentralMenus = null,
    string? ContentTypeSettingsJson = null,
    string? BirthdayCardDisplayMode = null,
    string? WelcomeCardDisplayMode = null);
public sealed record IntranetOtherServiceInput(bool IsEnabled, string ServiceName, string ServiceLink);
public sealed record IntranetGreetingInput(
    string Type,
    long TargetEmployeeID,
    string? Message,
    string? ImageDataBase64,
    string? ImageContentType);
public sealed record IntranetContentInput(string? Code, string Type, string Title, string? Summary, string? Body, string? SourceUrl, string TargetMode, bool IsPinned, bool RequiresAcknowledgement, DateTime PublishAt, DateTime? ExpireAt, long? ApproverEmployeeID, List<long> DepartmentIDs, List<long> EmployeeIDs, bool? IsDisplayed = null, string? ImageData = null, List<string>? AlbumImages = null, List<long>? RemovedAlbumIDs = null, bool SubmitForApproval = false, bool VideoUploadPending = false);
public sealed record IntranetDecisionInput(string Action, string? Reason);
public sealed record IntranetReceiptInput(bool Acknowledge);
