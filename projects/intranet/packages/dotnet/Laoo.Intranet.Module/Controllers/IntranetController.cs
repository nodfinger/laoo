using System.Data;
using System.Security.Claims;
using System.Text.Json;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooIntranetModule.Controllers;

[ApiController, Authorize, Route("api/company/intranet")]
public sealed partial class IntranetController : ControllerBase
{
    static readonly string[] Menus = ["43001", "43002", "43003", "43004", "43005", "43006", "43007", "43008"];
    readonly IConfiguration configuration;
    public IntranetController(IConfiguration configuration) => this.configuration = configuration;

    [HttpGet("actions/{menu}")]
    public async Task<IActionResult> Actions(string menu, CancellationToken token)
    {
        if (!Menus.Contains(menu) || !Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await CanIntranetMenu(c, menu, "VIEW", token)) return Forbid();
        var canDecide = menu == "43003" && (await IsCompanyAdmin(c, company, user, token) || await ApproverPermission(c, company, await CurrentEmployee(c, company, user, token), token));
        return Ok(new
        {
            create = await CanIntranetMenu(c, menu, "CREATE", token),
            edit = await CanIntranetMenu(c, menu, "EDIT", token),
            delete = await CanIntranetMenu(c, menu, "DELETE", token),
            submit = menu == "43002" && await SubmitPermission(c, company, user, token),
            approve = menu == "43003" ? canDecide : await Can(c, menu, "APPROVE", token),
            @return = menu == "43003" ? canDecide : await Can(c, menu, "RETURN", token),
        });
    }

    async Task<bool> CanIntranetMenu(SqlConnection c, string menu, string action, CancellationToken token)
    {
        if (await Can(c, menu, action, token)) return true;
        if (menu != "43006") return false;
        if (action == "VIEW") return await Can(c, "43001", "VIEW", token);
        if (action == "CREATE" || action == "DELETE") return await Can(c, "43002", action, token);
        if (action == "EDIT") return await Can(c, "43001", "EDIT", token) && await Can(c, "43002", "EDIT", token);
        return false;
    }

    [HttpGet("options")]
    public async Task<IActionResult> Options(CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await HasAnyView(c, token)) return Forbid();
        await EnsureSettings(c, company, user, token);
        const string sql = """
SELECT e.EmployeeID id,e.EmployeeCode code,e.FullName name,e.DepartmentOrgUnitID departmentId,
 CASE WHEN EXISTS(SELECT 1 FROM dbo.TDADUserEmployee ue WHERE ue.CompanyID=e.CompanyID AND ue.EmployeeID=e.EmployeeID AND ue.UserID=@user AND ue.IsActive=1) THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END isCurrent,
 CASE WHEN EXISTS(
   SELECT 1 FROM dbo.TDADUserPermissionPoint pp
   WHERE pp.CompanyID=e.CompanyID AND pp.ProjectID=@permissionProject
     AND pp.EmployeeID=e.EmployeeID AND pp.MenuCode=N'43002' AND pp.PermissionPointCode=N'APPROVE' AND pp.IsActive=1 AND pp.IsAllowed=1
 ) THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END isApprover
FROM dbo.TDADEmployee e WHERE e.CompanyID=@co AND e.IsActive=1 ORDER BY e.FullName;
SELECT OrgUnitID id,UnitCode code,NameTH name
FROM dbo.TDADOrganizationUnit WHERE CompanyID=@co AND UnitType=N'DEP' AND IsActive=1 ORDER BY UnitCode;
SELECT RequireApprovalAnnouncement requireApprovalAnnouncement,RequireApprovalDocument requireApprovalDocument,RequireApprovalNews requireApprovalNews,RequireApprovalActivity requireApprovalActivity,RequireApprovalVideo requireApprovalVideo,RequireApproval requireApproval,DefaultApproverEmployeeID defaultApproverEmployeeID,
 DefaultApproverAnnouncementID defaultApproverAnnouncementID,DefaultApproverDocumentID defaultApproverDocumentID,DefaultApproverNewsID defaultApproverNewsID,DefaultApproverActivityID defaultApproverActivityID,DefaultApproverVideoID defaultApproverVideoID,
 CAST(1 AS bit) newsEnabled,CAST(1 AS bit) activityPhotosEnabled,
 CAST(1 AS bit) annualHolidayEnabled,CAST(1 AS bit) videoEnabled,DefaultPublishDays defaultPublishDays,ContentTypeSettingsJson contentTypeSettingsJson,NewsImageMaxMb newsImageMaxMb,ActivityImageMaxMb activityImageMaxMb,VideoMaxMb videoMaxMb
FROM dbo.TDSTCompanySetupSystemIntranet WHERE CompanyID=@co;
""";
        await using var q = new SqlCommand(sql, c);
        P(q, "@co", SqlDbType.BigInt, company);
        P(q, "@user", SqlDbType.BigInt, user);
        P(q, "@permissionProject", SqlDbType.BigInt, long.TryParse(User.FindFirstValue("project_id"), out var permissionProject) ? permissionProject : 0);
        var options = await Multi(q, token, ["employees", "departments", "features"]);
        var employee = await CurrentEmployee(c, company, user, token);
        var admin = await IsCompanyAdmin(c, company, user, token);
        options["currentEmployeeId"] = employee;
        options["currentUserId"] = user;
        options["canApproveAssigned"] = employee is not null && await Can(c, "43003", "VIEW", token)
            && (admin || await ApproverPermission(c, company, employee, token));
        return Ok(options);
    }

    [HttpGet("settings")]
    public async Task<IActionResult> Settings(CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43001", "VIEW", token)) return Forbid();
        await EnsureSettings(c, company, user, token);
        await using var q = new SqlCommand("""
SELECT RequireApprovalAnnouncement requireApprovalAnnouncement,RequireApprovalDocument requireApprovalDocument,RequireApprovalNews requireApprovalNews,RequireApprovalActivity requireApprovalActivity,RequireApprovalVideo requireApprovalVideo,
 DefaultApproverAnnouncementID defaultApproverAnnouncementID,DefaultApproverDocumentID defaultApproverDocumentID,DefaultApproverNewsID defaultApproverNewsID,DefaultApproverActivityID defaultApproverActivityID,DefaultApproverVideoID defaultApproverVideoID,
 CAST(1 AS bit) isEnabled,ShowCentralMenus showCentralMenus,RequireApproval requireApproval,
 DefaultApproverEmployeeID defaultApproverEmployeeID,DefaultPublishDays defaultPublishDays,ContentTypeSettingsJson contentTypeSettingsJson,
 CAST(1 AS bit) birthdayEnabled,BirthdayAllowLike birthdayAllowLike,
 BirthdayAllowMessage birthdayAllowMessage,BirthdayAllowImage birthdayAllowImage,
 CAST(1 AS bit) newEmployeeWelcomeEnabled,
 NewEmployeeWelcomeAllowLike newEmployeeWelcomeAllowLike,
 NewEmployeeWelcomeAllowMessage newEmployeeWelcomeAllowMessage,
 NewEmployeeWelcomeAllowImage newEmployeeWelcomeAllowImage,
 CAST(1 AS bit) annualHolidayEnabled,CAST(1 AS bit) otherServicesEnabled,
 CAST(1 AS bit) newsEnabled,NewsDisplayMode newsDisplayMode,CAST(1 AS bit) videoEnabled,CAST(1 AS bit) activityPhotosEnabled,
 BirthdayDisplayDaysAfterBirthday birthdayDisplayDaysAfterBirthday,BirthdayDisplayMode birthdayDisplayMode,
 BirthdayDaysBefore birthdayDaysBefore,BirthdayDaysAfter birthdayDaysAfter,NewsImageMaxMb newsImageMaxMb,ActivityImageMaxMb activityImageMaxMb,VideoMaxMb videoMaxMb,
 NewEmployeeWelcomeDaysAfterStart newEmployeeWelcomeDaysAfterStart, BirthdayCardDisplayMode birthdayCardDisplayMode, WelcomeCardDisplayMode welcomeCardDisplayMode
FROM dbo.TDSTCompanySetupSystemIntranet WHERE CompanyID=@co;
SELECT IsEnabled isEnabled,ServiceName serviceName,ServiceLink serviceLink
FROM dbo.TDINOtherService WHERE CompanyID=@co
ORDER BY DisplayOrder,OtherServiceID;
""", c);
        P(q, "@co", SqlDbType.BigInt, company);
        var result = await Multi(q, token, ["settings", "otherServices"]);
        var settings = ((List<Dictionary<string, object?>>)result["settings"])
            .FirstOrDefault() ?? new Dictionary<string, object?>();
        settings["otherServices"] = result["otherServices"];
        return Ok(settings);
    }

    [HttpPut("settings")]
    public async Task<IActionResult> SaveSettings(IntranetSettingsInput input, CancellationToken token)
    {
        if (input.ContentTypeSettingsJson is not null)
        {
            try
            {
                using var doc = JsonDocument.Parse(input.ContentTypeSettingsJson);
                var codes = new[] { "ANNOUNCEMENT", "DOCUMENT", "NEWS", "ACTIVITY", "VIDEO" };
                if (doc.RootElement.ValueKind != JsonValueKind.Object || doc.RootElement.EnumerateObject().Count() != codes.Length || codes.Any(code =>
                    !doc.RootElement.TryGetProperty(code, out var item) || item.ValueKind != JsonValueKind.Object ||
                    !item.TryGetProperty("days", out var days) || days.ValueKind != JsonValueKind.Number || !days.TryGetInt32(out var d) || d is < 1 or > 3650 ||
                    !item.TryGetProperty("limit", out var limit) || limit.ValueKind != JsonValueKind.Number || !limit.TryGetInt32(out var n) || n is < 1 or > 1000))
                    return Bad("ข้อมูลตั้งค่าไม่ถูกต้อง", "จำนวนวันต้องอยู่ระหว่าง 1–3650 และจำนวนรายการต้องอยู่ระหว่าง 1–1000");
                var video = doc.RootElement.GetProperty("VIDEO");
                if (video.TryGetProperty("sliderSeconds", out var videoSeconds) &&
                    (videoSeconds.ValueKind != JsonValueKind.Number || !videoSeconds.TryGetInt32(out var videoSec) || videoSec is < 1 or > 300))
                    return Bad("Invalid video interval", "Choose 1 to 300 seconds");
                if (video.TryGetProperty("displayMode", out var videoMode) &&
                    (videoMode.ValueKind != JsonValueKind.String || videoMode.GetString() is not ("CARD" or "SLIDER")))
                    return Bad("Invalid video mode", "Choose CARD or SLIDER");
                var activity = doc.RootElement.GetProperty("ACTIVITY");
                foreach (var field in new[] { "cardWidth", "cardHeight" })
                    if (activity.TryGetProperty(field, out var dimension) && (dimension.ValueKind != JsonValueKind.Number || !dimension.TryGetInt32(out var px) || px is < 160 or > 1000))
                        return Bad("Invalid activity card size", "Card dimensions must be between 160 and 1000 pixels");
                if (activity.TryGetProperty("titlePosition", out var position) && (position.ValueKind != JsonValueKind.String || position.GetString() is not ("TOP" or "BOTTOM" or "NONE")))
                    return Bad("Invalid activity title position", "Choose TOP, BOTTOM or NONE");
                if (doc.RootElement.GetProperty("NEWS").TryGetProperty("sliderSeconds", out var seconds) &&
                    (seconds.ValueKind != JsonValueKind.Number || !seconds.TryGetInt32(out var sec) || sec is < 1 or > 300))
                    return Bad("ระยะเวลาเลื่อนข่าวไม่ถูกต้อง", "กำหนดได้ตั้งแต่ 1 ถึง 300 วินาที");
            }
            catch (JsonException) { return Bad("ข้อมูลตั้งค่าไม่ถูกต้อง", "กรุณาตรวจสอบค่าของแต่ละประเภท"); }
        }
        if (input.VideoMaxMb is < 1 or > 1000) return Bad("ขนาดวิดีโอไม่ถูกต้อง", "กำหนดขนาดได้ตั้งแต่ 1 ถึง 1000 MB");
        if (input.NewsDisplayMode is not null and not ("CARD" or "SLIDER")) return Bad("รูปแบบข่าวสารไม่ถูกต้อง", "กรุณาเลือกรูปแบบ Card หรือรูปภาพเลื่อน");
        if (input.NewsImageMaxMb is < 1 or > 10 || input.ActivityImageMaxMb is < 1 or > 10) return Bad("ขนาดรูปไม่ถูกต้อง", "กำหนดขนาดรูปได้ตั้งแต่ 1 ถึง 10 MB");
        if (input.DefaultPublishDays is < 1 or > 3650)
            return Bad("ข้อมูลตั้งค่าไม่ถูกต้อง", "จำนวนวันเผยแพร่เริ่มต้นต้องอยู่ระหว่าง 1-3650 วัน");
        if (input.BirthdayDisplayDaysAfterBirthday is < 1 or > 365 ||
            input.NewEmployeeWelcomeDaysAfterStart is < 1 or > 365)
            return Bad("จำนวนวันแสดงผลไม่ถูกต้อง", "กำหนดจำนวนวันได้ตั้งแต่ 1 ถึง 365 วัน");
        if (input.BirthdayCardDisplayMode is not (null or "AUTO" or "MANUAL") || input.WelcomeCardDisplayMode is not (null or "AUTO" or "MANUAL")) return Bad("รูปแบบการแสดงไม่ถูกต้อง", "กรุณาเลือกรูปแบบการแสดงอีกครั้ง");
        if (input.BirthdayDisplayMode is not null && input.BirthdayDisplayMode is not ("DAYS" or "MONTH") || input.BirthdayDaysBefore is < 0 or > 365 || input.BirthdayDaysAfter is < 0 or > 365)
            return Bad("ช่วงวันเกิดไม่ถูกต้อง", "เลือกจำนวนวันก่อนและหลังระหว่าง 0 ถึง 365 วัน");
        if (input.OtherServices is { Count: > 100 })
            return Bad("มีรายการบริการมากเกินไป", "เพิ่มรายการบริการได้ไม่เกิน 100 รายการ");
        if (input.OtherServices is not null && input.OtherServices.Any(service =>
                string.IsNullOrWhiteSpace(service.ServiceName) || service.ServiceName.Trim().Length > 200 ||
                string.IsNullOrWhiteSpace(service.ServiceLink) || service.ServiceLink.Trim().Length > 1000 ||
                !ValidServiceLink(service.ServiceLink.Trim())))
            return Bad("ข้อมูลบริการไม่ถูกต้อง", "แต่ละรายการต้องมีชื่อบริการและ Link ที่เป็น URL http/https หรือพาธภายในที่ขึ้นต้นด้วย /");
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43001", "EDIT", token)) return Forbid();
        foreach (var selected in new[] { input.DefaultApproverAnnouncementID, input.DefaultApproverDocumentID, input.DefaultApproverNewsID, input.DefaultApproverActivityID, input.DefaultApproverVideoID }.Where(x => x.HasValue).Distinct())
        {
            var project = long.TryParse(User.FindFirstValue("project_id"), out var projectId) ? projectId : 0;
            await using var check = new SqlCommand("SELECT COUNT(*) FROM dbo.TDADEmployee e JOIN dbo.TDADUserPermissionPoint p ON p.CompanyID=e.CompanyID AND p.EmployeeID=e.EmployeeID WHERE e.CompanyID=@co AND e.EmployeeID=@employee AND e.IsActive=1 AND p.ProjectID=@project AND p.MenuCode=N'43002' AND p.PermissionPointCode=N'APPROVE' AND p.IsActive=1 AND p.IsAllowed=1", c);
            P(check,"@co",SqlDbType.BigInt,company); P(check,"@employee",SqlDbType.BigInt,selected); P(check,"@project",SqlDbType.BigInt,project);
            if (Convert.ToInt32(await check.ExecuteScalarAsync(token)) == 0) return Bad("ผู้อนุมัติไม่ถูกต้อง", "กรุณาเลือกพนักงานที่มีสิทธิ์อนุมัติเนื้อหา Intranet");
        }
        if (input.DefaultApproverEmployeeID is long approver && !await EmployeeExists(c, company, approver, token))
            return Bad("ผู้อนุมัติไม่ถูกต้อง", "เลือกพนักงานที่เปิดใช้งานในบริษัทเดียวกัน");
        await EnsureSettings(c, company, user, token);
        await using var transaction = (SqlTransaction)await c.BeginTransactionAsync(token);
        await using var q = new SqlCommand("""
UPDATE dbo.TDSTCompanySetupSystemIntranet
SET RequireApprovalAnnouncement=COALESCE(@approvalAnnouncement,RequireApprovalAnnouncement),RequireApprovalDocument=COALESCE(@approvalDocument,RequireApprovalDocument),RequireApprovalNews=COALESCE(@approvalNews,RequireApprovalNews),RequireApprovalActivity=COALESCE(@approvalActivity,RequireApprovalActivity),RequireApprovalVideo=COALESCE(@approvalVideo,RequireApprovalVideo),
 DefaultApproverAnnouncementID=@defaultAnnouncement,DefaultApproverDocumentID=@defaultDocument,DefaultApproverNewsID=@defaultNews,DefaultApproverActivityID=@defaultActivity,DefaultApproverVideoID=@defaultVideo,
 IsEnabled=@enabled,ShowCentralMenus=COALESCE(@showCentralMenus,ShowCentralMenus),RequireApproval=@approval,
 DefaultApproverEmployeeID=@approver,DefaultPublishDays=@days,ContentTypeSettingsJson=COALESCE(@typeSettings,ContentTypeSettingsJson),
 BirthdayEnabled=@birthday,BirthdayAllowLike=@birthdayLike,
 BirthdayAllowMessage=@birthdayMessage,BirthdayAllowImage=@birthdayImage,
 NewEmployeeWelcomeEnabled=@welcome,NewEmployeeWelcomeAllowLike=@welcomeLike,
 NewEmployeeWelcomeAllowMessage=@welcomeMessage,NewEmployeeWelcomeAllowImage=@welcomeImage,
 AnnualHolidayEnabled=@holiday,OtherServicesEnabled=@otherServices,NewsImageMaxMb=@newsMax,ActivityImageMaxMb=@activityMax,VideoMaxMb=COALESCE(@videoMax,VideoMaxMb),
 NewsEnabled=@news,NewsDisplayMode=COALESCE(@newsMode,NewsDisplayMode),VideoEnabled=@video,ActivityPhotosEnabled=@activityPhotos,
 BirthdayDisplayDaysAfterBirthday=@birthdayDays,
 BirthdayDisplayMode=COALESCE(@birthdayMode,BirthdayDisplayMode),
 BirthdayDaysBefore=COALESCE(@birthdayBefore,BirthdayDaysBefore),BirthdayDaysAfter=COALESCE(@birthdayAfter,BirthdayDaysAfter),
 NewEmployeeWelcomeDaysAfterStart=@welcomeDays, BirthdayCardDisplayMode=COALESCE(@birthdayCardMode,BirthdayCardDisplayMode), WelcomeCardDisplayMode=COALESCE(@welcomeCardMode,WelcomeCardDisplayMode),
 UpdateBy=@user,UpdateDate=SYSUTCDATETIME()
WHERE CompanyID=@co
""", c, transaction);
        P(q, "@enabled", SqlDbType.Bit, true);
        P(q, "@showCentralMenus", SqlDbType.Bit, input.ShowCentralMenus);
        P(q, "@approval", SqlDbType.Bit, input.RequireApproval);
        P(q, "@approvalAnnouncement", SqlDbType.Bit, input.RequireApprovalAnnouncement);
        P(q, "@approvalDocument", SqlDbType.Bit, input.RequireApprovalDocument);
        P(q, "@approvalNews", SqlDbType.Bit, input.RequireApprovalNews);
        P(q, "@approvalActivity", SqlDbType.Bit, input.RequireApprovalActivity);
        P(q, "@approvalVideo", SqlDbType.Bit, input.RequireApprovalVideo);
        P(q, "@defaultAnnouncement", SqlDbType.BigInt, input.DefaultApproverAnnouncementID);
        P(q, "@defaultDocument", SqlDbType.BigInt, input.DefaultApproverDocumentID);
        P(q, "@defaultNews", SqlDbType.BigInt, input.DefaultApproverNewsID);
        P(q, "@defaultActivity", SqlDbType.BigInt, input.DefaultApproverActivityID);
        P(q, "@defaultVideo", SqlDbType.BigInt, input.DefaultApproverVideoID);
        P(q, "@approver", SqlDbType.BigInt, input.DefaultApproverEmployeeID);
        P(q, "@days", SqlDbType.Int, input.DefaultPublishDays);
        q.Parameters.Add("@typeSettings", SqlDbType.NVarChar, -1).Value = (object?)input.ContentTypeSettingsJson ?? DBNull.Value;
        P(q, "@birthday", SqlDbType.Bit, true);
        P(q, "@birthdayLike", SqlDbType.Bit, input.BirthdayAllowLike);
        P(q, "@birthdayMessage", SqlDbType.Bit, input.BirthdayAllowMessage);
        P(q, "@birthdayImage", SqlDbType.Bit, input.BirthdayAllowImage);
        P(q, "@welcome", SqlDbType.Bit, true);
        P(q, "@welcomeLike", SqlDbType.Bit, input.NewEmployeeWelcomeAllowLike);
        P(q, "@welcomeMessage", SqlDbType.Bit, input.NewEmployeeWelcomeAllowMessage);
        P(q, "@welcomeImage", SqlDbType.Bit, input.NewEmployeeWelcomeAllowImage);
        P(q, "@holiday", SqlDbType.Bit, true);
        P(q, "@newsMax", SqlDbType.Int, input.NewsImageMaxMb ?? 3); P(q, "@activityMax", SqlDbType.Int, input.ActivityImageMaxMb ?? 3);
        P(q, "@videoMax", SqlDbType.Int, input.VideoMaxMb);
        P(q, "@otherServices", SqlDbType.Bit, true);
        P(q, "@news", SqlDbType.Bit, true);
        P(q, "@newsMode", SqlDbType.NVarChar, input.NewsDisplayMode, 20);
        P(q, "@video", SqlDbType.Bit, true);
        P(q, "@activityPhotos", SqlDbType.Bit, true);
        P(q, "@birthdayDays", SqlDbType.Int, input.BirthdayDisplayDaysAfterBirthday);
        P(q, "@birthdayMode", SqlDbType.NVarChar, input.BirthdayDisplayMode, 10);
        P(q, "@birthdayCardMode", SqlDbType.NVarChar, input.BirthdayCardDisplayMode, 10);
        P(q, "@welcomeCardMode", SqlDbType.NVarChar, input.WelcomeCardDisplayMode, 10);
        P(q, "@birthdayBefore", SqlDbType.Int, input.BirthdayDaysBefore);
        P(q, "@birthdayAfter", SqlDbType.Int, input.BirthdayDaysAfter);
        P(q, "@welcomeDays", SqlDbType.Int, input.NewEmployeeWelcomeDaysAfterStart);
        P(q, "@user", SqlDbType.BigInt, user);
        P(q, "@co", SqlDbType.BigInt, company);
        await q.ExecuteNonQueryAsync(token);
        if (input.OtherServices is not null)
        {
            await using (var delete = new SqlCommand(
                "DELETE dbo.TDINOtherService WHERE CompanyID=@co", c, transaction))
            {
                P(delete, "@co", SqlDbType.BigInt, company);
                await delete.ExecuteNonQueryAsync(token);
            }
            for (var index = 0; index < input.OtherServices.Count; index++)
            {
                var service = input.OtherServices[index];
                await using var insert = new SqlCommand("""
INSERT dbo.TDINOtherService
 (CompanyID,ProjectID,DisplayOrder,IsEnabled,ServiceName,ServiceLink,CreateBy)
SELECT @co,ProjectID,@order,@enabled,@name,@link,@user
FROM dbo.TDSTCompanySetupSystemIntranet WHERE CompanyID=@co;
""", c, transaction);
                P(insert, "@co", SqlDbType.BigInt, company);
                P(insert, "@order", SqlDbType.Int, index + 1);
                P(insert, "@enabled", SqlDbType.Bit, service.IsEnabled);
                P(insert, "@name", SqlDbType.NVarChar, service.ServiceName.Trim(), 200);
                P(insert, "@link", SqlDbType.NVarChar, service.ServiceLink.Trim(), 1000);
                P(insert, "@user", SqlDbType.BigInt, user);
                await insert.ExecuteNonQueryAsync(token);
            }
        }
        await transaction.CommitAsync(token);
        return NoContent();
    }

    [HttpGet("contents")]
    public async Task<IActionResult> Contents([FromQuery] string? search, [FromQuery] string? status, [FromQuery] bool? displayed, [FromQuery] int page = 1, [FromQuery] int pageSize = 10, [FromQuery] string? type = null, CancellationToken token = default)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43002", "VIEW", token)) return Forbid();
        page = Math.Max(1, page); pageSize = Math.Clamp(pageSize, 1, 100);
        const string where = """
FROM dbo.TDINContent c
LEFT JOIN dbo.TDADEmployee e ON e.CompanyID=c.CompanyID AND e.EmployeeID=c.ApproverEmployeeID
LEFT JOIN dbo.TDADUser editor ON editor.CompanyID=c.CompanyID AND editor.UserID=c.UpdateBy
OUTER APPLY (SELECT TOP(1) emp.FullName FROM dbo.TDADUserEmployee ue
 JOIN dbo.TDADEmployee emp ON emp.CompanyID=ue.CompanyID AND emp.EmployeeID=ue.EmployeeID
 WHERE ue.CompanyID=c.CompanyID AND ue.UserID=c.UpdateBy
 ORDER BY ue.IsActive DESC,emp.IsActive DESC,emp.EmployeeID) editorEmployee
OUTER APPLY (SELECT TOP(1) h.ActionCode,h.ActionBy FROM dbo.TDINContentApprovalHistory h
 WHERE h.CompanyID=c.CompanyID AND h.ContentID=c.ContentID ORDER BY h.ContentApprovalHistoryID DESC) lastApproval
WHERE c.CompanyID=@co AND c.IsActive=1
 AND (@status IS NULL OR c.StatusCode=@status)
 AND (@displayed IS NULL OR c.IsDisplayed=@displayed)
 AND (@type IS NULL OR c.ContentTypeCode=@type)
 AND (@search IS NULL OR c.Title LIKE N'%'+@search+N'%')
""";
        var sql = $"""
SELECT COUNT(*) {where};
SELECT c.ContentID id,c.ContentCode code,c.ContentTypeCode type,c.Title title,c.SummaryText summary,c.BodyText body,
 c.TargetMode targetMode,c.IsPinned pinned,c.RequiresAcknowledgement requiresAck,c.PublishAt publishAt,c.ExpireAt expireAt,
 c.StatusCode status,c.IsDisplayed isDisplayed,c.ReturnReason,e.FullName approver,c.ApproverEmployeeID approverId,
 lastApproval.ActionCode lastApprovalAction,lastApproval.ActionBy lastApprovalBy,
 COALESCE(editorEmployee.FullName,editor.Username) updatedByName,c.UpdateDate updatedAt
{where}
ORDER BY c.CreateDate DESC,c.ContentID DESC OFFSET @offset ROWS FETCH NEXT @size ROWS ONLY;
""";
        await using var q = new SqlCommand(sql, c);
        P(q, "@co", SqlDbType.BigInt, company);
        P(q, "@status", SqlDbType.NVarChar, Clean(status), 30);
        P(q, "@displayed", SqlDbType.Bit, displayed);
        P(q, "@type", SqlDbType.NVarChar, Clean(type), 20);
        P(q, "@search", SqlDbType.NVarChar, Clean(search), 250);
        P(q, "@offset", SqlDbType.Int, (page - 1) * pageSize);
        P(q, "@size", SqlDbType.Int, pageSize);
        var data = await Multi(q, token, ["count", "items"]);
        var countRows = (List<Dictionary<string, object?>>)data["count"];
        var total = countRows.Count == 0 ? 0 : Convert.ToInt32(countRows[0].Values.First() ?? 0);
        return Ok(new { items = data["items"], total, page, pageSize });
    }

    [HttpGet("contents/{id:long}")]
    public async Task<IActionResult> Content(long id, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43002", "VIEW", token)) return Forbid();
        const string sql = """
SELECT ContentID id,ContentCode code,ContentTypeCode type,Title title,SummaryText summary,BodyText body,ImageData imageData,
 SourceUrl sourceUrl,TargetMode targetMode,IsPinned pinned,RequiresAcknowledgement requiresAck,IsDisplayed isDisplayed,
 PublishAt publishAt,ExpireAt expireAt,ApproverEmployeeID approverId,StatusCode status,ReturnReason
FROM dbo.TDINContent WHERE CompanyID=@co AND ContentID=@id AND IsActive=1;
SELECT DepartmentOrgUnitID id FROM dbo.TDINContentTargetDepartment WHERE CompanyID=@co AND ContentID=@id;
SELECT EmployeeID id FROM dbo.TDINContentTargetEmployee WHERE CompanyID=@co AND ContentID=@id;
""";
        await using var q = new SqlCommand(sql, c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@id", SqlDbType.BigInt, id);
        var data = await Multi(q, token, ["header", "departments", "employees"]);
        if (((List<Dictionary<string, object?>>)data["header"]).Count == 0) return NotFound();
        return Ok(data);
    }

    [HttpPost("contents")]
    public Task<IActionResult> CreateContent(IntranetContentInput input, CancellationToken token) => SaveContent(null, input, token);

    [HttpPut("contents/{id:long}")]
    public Task<IActionResult> UpdateContent(long id, IntranetContentInput input, CancellationToken token) => SaveContent(id, input, token);

    [HttpDelete("contents/{id:long}")]
    public async Task<IActionResult> DeleteContent(long id, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43002", "DELETE", token)) return Forbid();
        await using var q = new SqlCommand("UPDATE dbo.TDINContent SET IsActive=0,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@co AND ContentID=@id AND StatusCode IN(N'DRAFT',N'RETURNED',N'PENDING_APPROVAL') AND CreateBy=@user;SELECT @@ROWCOUNT", c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@id", SqlDbType.BigInt, id); P(q, "@user", SqlDbType.BigInt, user);
        return Convert.ToInt32(await q.ExecuteScalarAsync(token)) == 1
            ? NoContent()
            : Conflict(new { message = "ลบเนื้อหาไม่ได้", description = "ลบได้เฉพาะฉบับร่างหรือรายการที่ส่งกลับของผู้สร้าง" });
    }

    [HttpPost("contents/{id:long}/submit")]
    public async Task<IActionResult> Submit(long id, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43002", "VIEW", token) || !await SubmitPermission(c, company, user, token)) return Forbid();
        await EnsureSettings(c, company, user, token);
        const string sql = """
DECLARE @type nvarchar(20)=(SELECT ContentTypeCode FROM dbo.TDINContent WHERE CompanyID=@co AND ContentID=@id);
DECLARE @approval bit=(SELECT CASE @type WHEN N'ANNOUNCEMENT' THEN RequireApprovalAnnouncement WHEN N'DOCUMENT' THEN RequireApprovalDocument WHEN N'NEWS' THEN RequireApprovalNews WHEN N'ACTIVITY' THEN RequireApprovalActivity WHEN N'VIDEO' THEN RequireApprovalVideo ELSE RequireApproval END FROM dbo.TDSTCompanySetupSystemIntranet WHERE CompanyID=@co);
UPDATE dbo.TDINContent
SET StatusCode=CASE WHEN @approval=1 THEN N'PENDING_APPROVAL' ELSE N'PUBLISHED' END,
 SubmittedAt=SYSUTCDATETIME(),ApprovedAt=CASE WHEN @approval=0 THEN SYSUTCDATETIME() ELSE ApprovedAt END,
 PublishedAt=CASE WHEN @approval=0 THEN SYSUTCDATETIME() ELSE PublishedAt END,
 UpdateBy=@user,UpdateDate=SYSUTCDATETIME()
WHERE CompanyID=@co AND ContentID=@id AND CreateBy=@user AND StatusCode IN(N'DRAFT',N'RETURNED')
 AND (@approval=0 OR ApproverEmployeeID IS NOT NULL);
SELECT @@ROWCOUNT;
""";
        await using var q = new SqlCommand(sql, c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@id", SqlDbType.BigInt, id); P(q, "@user", SqlDbType.BigInt, user);
        if (Convert.ToInt32(await q.ExecuteScalarAsync(token)) != 1)
            return Conflict(new { message = "ส่งอนุมัติไม่ได้", description = "ตรวจสอบผู้อนุมัติ สถานะรายการ และผู้สร้างก่อนส่งอนุมัติ" });
        return NoContent();
    }

    [HttpPost("contents/{id:long}/cancel-submission")]
    public async Task<IActionResult> CancelSubmission(long id, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43002", "VIEW", token) || !await SubmitPermission(c, company, user, token)) return Forbid();
        await using var q = new SqlCommand("UPDATE dbo.TDINContent SET StatusCode=N'DRAFT',SubmittedAt=NULL,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@co AND ContentID=@id AND CreateBy=@user AND IsActive=1 AND StatusCode=N'PENDING_APPROVAL'; SELECT @@ROWCOUNT", c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@user",SqlDbType.BigInt,user);
        return Convert.ToInt32(await q.ExecuteScalarAsync(token)) == 1 ? NoContent() : Conflict(new { message = "ยกเลิกส่งอนุมัติไม่ได้", description = "รายการอาจได้รับการอนุมัติแล้วหรือไม่ใช่รายการของผู้ใช้" });
    }

    [HttpGet("approvals")]
    public async Task<IActionResult> Approvals([FromQuery] string? status = "PENDING_APPROVAL", CancellationToken token = default)
    {
        if (status is not (null or "" or "PENDING_APPROVAL" or "RETURNED" or "PUBLISHED")) return Bad("สถานะไม่ถูกต้อง", "กรุณาเลือกสถานะที่รองรับ");
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43003", "VIEW", token)) return Forbid();
        var employee = await CurrentEmployee(c, company, user, token);
        var admin = await IsCompanyAdmin(c, company, user, token);
        await using var q = new SqlCommand("""
SELECT c.ContentID id,c.ContentTypeCode type,c.Title title,c.SummaryText summary,c.BodyText body,c.SourceUrl sourceUrl,c.ImageData imageData,
 (SELECT COUNT(*) FROM dbo.TDINActivityAlbumImage a WHERE a.CompanyID=c.CompanyID AND a.ContentID=c.ContentID) albumCount,
 c.PublishAt publishAt,c.ExpireAt expireAt,c.StatusCode status,COALESCE(c.UpdateDate,c.CreateDate) updatedAt,COALESCE(editorEmployee.FullName,editor.Username) updatedByName,e.FullName approver
FROM dbo.TDINContent c LEFT JOIN dbo.TDADEmployee e ON e.CompanyID=c.CompanyID AND e.EmployeeID=c.ApproverEmployeeID
LEFT JOIN dbo.TDADUser editor ON editor.CompanyID=c.CompanyID AND editor.UserID=COALESCE(c.UpdateBy,c.CreateBy)
OUTER APPLY (SELECT TOP(1) emp.FullName FROM dbo.TDADUserEmployee ue JOIN dbo.TDADEmployee emp ON emp.CompanyID=ue.CompanyID AND emp.EmployeeID=ue.EmployeeID WHERE ue.CompanyID=c.CompanyID AND ue.UserID=COALESCE(c.UpdateBy,c.CreateBy) ORDER BY ue.IsActive DESC,emp.IsActive DESC,emp.EmployeeID) editorEmployee
WHERE c.CompanyID=@co AND c.IsActive=1 AND c.StatusCode IN(N'PENDING_APPROVAL',N'RETURNED',N'PUBLISHED')
 AND (@status IS NULL OR c.StatusCode=@status)
 AND (c.StatusCode=N'PENDING_APPROVAL' OR c.ApproverEmployeeID IS NOT NULL OR EXISTS (SELECT 1 FROM dbo.TDINContentApprovalHistory h WHERE h.CompanyID=c.CompanyID AND h.ContentID=c.ContentID))
 AND (@admin=1 OR (
   EXISTS (SELECT 1 FROM dbo.TDADUserPermissionPoint P WHERE P.CompanyID=c.CompanyID AND P.ProjectID=@permissionProject AND P.EmployeeID=@employee AND P.MenuCode=N'43002' AND P.PermissionPointCode=N'APPROVE' AND P.IsActive=1 AND P.IsAllowed=1)
   AND (c.ApproverEmployeeID=@employee OR (c.ApproverEmployeeID IS NULL AND (c.StatusCode=N'PENDING_APPROVAL' OR EXISTS (SELECT 1 FROM dbo.TDINContentApprovalHistory h WHERE h.CompanyID=c.CompanyID AND h.ContentID=c.ContentID AND h.ActionBy=@user))))
 ))
ORDER BY c.SubmittedAt,c.ContentID
""", c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@admin", SqlDbType.Bit, admin); P(q, "@employee", SqlDbType.BigInt, employee);
        P(q, "@user", SqlDbType.BigInt, user);
        P(q, "@status", SqlDbType.NVarChar, Clean(status), 30);
        P(q, "@permissionProject", SqlDbType.BigInt, long.TryParse(User.FindFirstValue("project_id"), out var permissionProject) ? permissionProject : 0);
        return Ok(await Rows(q, token));
    }

    [HttpPost("contents/{id:long}/approve-assigned")]
    public async Task<IActionResult> ApproveAssigned(long id, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43002", "VIEW", token) || !await Can(c, "43003", "VIEW", token)) return Forbid();
        var employee = await CurrentEmployee(c, company, user, token);
        if (employee is null) return Forbid();
        var admin = await IsCompanyAdmin(c, company, user, token);
        if (!admin && !await ApproverPermission(c, company, employee, token)) return Forbid();
        await using var tx = (SqlTransaction)await c.BeginTransactionAsync(token);
        await using var q = new SqlCommand("""
DECLARE @from nvarchar(30);
SELECT @from=StatusCode FROM dbo.TDINContent WITH(UPDLOCK,HOLDLOCK)
WHERE CompanyID=@co AND ContentID=@id AND IsActive=1 AND ApproverEmployeeID=@employee
 AND StatusCode IN(N'DRAFT',N'RETURNED',N'PENDING_APPROVAL');
IF @from IS NOT NULL
BEGIN
 UPDATE dbo.TDINContent SET StatusCode=N'PUBLISHED',ReturnReason=NULL,ApprovedAt=SYSUTCDATETIME(),
 PublishedAt=SYSUTCDATETIME(),UpdateBy=@user,UpdateDate=SYSUTCDATETIME()
 WHERE CompanyID=@co AND ContentID=@id;
 INSERT dbo.TDINContentApprovalHistory(CompanyID,ContentID,ActionCode,FromStatusCode,ToStatusCode,ReasonText,ActionBy)
 VALUES(@co,@id,N'APPROVE',@from,N'PUBLISHED',NULL,@user);
END
SELECT CASE WHEN @from IS NULL THEN 0 ELSE 1 END;
""", c, tx);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id);
        P(q,"@employee",SqlDbType.BigInt,employee); P(q,"@user",SqlDbType.BigInt,user);
        if (Convert.ToInt32(await q.ExecuteScalarAsync(token)) != 1)
        {
            await tx.RollbackAsync(token);
            return Conflict(new { message="อนุมัติไม่ได้", description="รายการเปลี่ยนสถานะหรือผู้อนุมัติแล้ว กรุณาโหลดข้อมูลใหม่" });
        }
        await tx.CommitAsync(token);
        return NoContent();
    }

    [HttpPost("contents/{id:long}/cancel-assigned-approval")]
    public async Task<IActionResult> CancelAssignedApproval(long id, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43002", "VIEW", token) || !await Can(c, "43003", "VIEW", token)) return Forbid();
        var employee = await CurrentEmployee(c, company, user, token);
        if (employee is null) return Forbid();
        var admin = await IsCompanyAdmin(c, company, user, token);
        if (!admin && !await ApproverPermission(c, company, employee, token)) return Forbid();
        await using var tx = (SqlTransaction)await c.BeginTransactionAsync(token);
        await using var q = new SqlCommand("""
DECLARE @previous nvarchar(30),@action nvarchar(30),@actor bigint,@status nvarchar(30);
SELECT @status=StatusCode FROM dbo.TDINContent WITH(UPDLOCK,HOLDLOCK)
WHERE CompanyID=@co AND ContentID=@id AND IsActive=1 AND ApproverEmployeeID=@employee;
SELECT TOP(1) @previous=FromStatusCode,@action=ActionCode,@actor=ActionBy
FROM dbo.TDINContentApprovalHistory WITH(UPDLOCK,HOLDLOCK)
WHERE CompanyID=@co AND ContentID=@id ORDER BY ContentApprovalHistoryID DESC;
IF @status=N'PUBLISHED' AND @action=N'APPROVE' AND @actor=@user
BEGIN
 DECLARE @restore nvarchar(30)=CASE WHEN @previous=N'PENDING_APPROVAL' THEN N'PENDING_APPROVAL' ELSE N'DRAFT' END;
 UPDATE dbo.TDINContent SET StatusCode=@restore,ApprovedAt=NULL,PublishedAt=NULL,
 UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@co AND ContentID=@id;
 INSERT dbo.TDINContentApprovalHistory(CompanyID,ContentID,ActionCode,FromStatusCode,ToStatusCode,ReasonText,ActionBy)
 VALUES(@co,@id,N'CANCEL_APPROVAL',N'PUBLISHED',@restore,NULL,@user);
 SELECT 1;
END
ELSE SELECT 0;
""",c,tx);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id);
        P(q,"@employee",SqlDbType.BigInt,employee); P(q,"@user",SqlDbType.BigInt,user);
        if (Convert.ToInt32(await q.ExecuteScalarAsync(token)) != 1)
        {
            await tx.RollbackAsync(token);
            return Conflict(new { message="ยกเลิกอนุมัติไม่ได้", description="สถานะ ผู้อนุมัติ หรือประวัติเปลี่ยนแล้ว กรุณาโหลดข้อมูลใหม่" });
        }
        await tx.CommitAsync(token);
        return NoContent();
    }

    [HttpPost("approvals/{id:long}/decision")]
    public async Task<IActionResult> Decide(long id, IntranetDecisionInput input, CancellationToken token)
    {
        var action = input.Action.Trim().ToUpperInvariant();
        if (action is not ("APPROVE" or "RETURN")) return Bad("คำสั่งไม่ถูกต้อง", "เลือกอนุมัติหรือส่งกลับแก้ไข");
        if (action == "RETURN" && string.IsNullOrWhiteSpace(input.Reason)) return Bad("กรุณาระบุเหตุผล", "การส่งกลับต้องมีเหตุผลให้ผู้สร้างแก้ไข");
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43003", "VIEW", token)) return Forbid();
        var employee = await CurrentEmployee(c, company, user, token);
        var admin = await IsCompanyAdmin(c, company, user, token);
        if (!admin && !await ApproverPermission(c, company, employee, token)) return Forbid();
        await using var tx = (SqlTransaction)await c.BeginTransactionAsync(token);
        const string metaSql = "SELECT CreateBy,ApproverEmployeeID FROM dbo.TDINContent WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@co AND ContentID=@id AND IsActive=1 AND StatusCode=N'PENDING_APPROVAL'";
        await using var meta = new SqlCommand(metaSql, c, tx);
        P(meta, "@co", SqlDbType.BigInt, company); P(meta, "@id", SqlDbType.BigInt, id);
        await using var reader = await meta.ExecuteReaderAsync(token);
        if (!await reader.ReadAsync(token)) { await tx.RollbackAsync(token); return Conflict(new { message = "อนุมัติไม่ได้", description = "รายการไม่ได้อยู่สถานะรออนุมัติ" }); }
        var owner = reader.GetInt64(0);
        var approver = reader.IsDBNull(1) ? (long?)null : reader.GetInt64(1);
        await reader.DisposeAsync();
        if (!admin && approver is not null && approver != employee) { await tx.RollbackAsync(token); return Forbid(); }
        var to = action == "APPROVE" ? "PUBLISHED" : "RETURNED";
        await using var update = new SqlCommand("""
UPDATE dbo.TDINContent SET StatusCode=@to,ReturnReason=@reason,
 ApprovedAt=CASE WHEN @to=N'PUBLISHED' THEN SYSUTCDATETIME() ELSE ApprovedAt END,
 PublishedAt=CASE WHEN @to=N'PUBLISHED' THEN SYSUTCDATETIME() ELSE PublishedAt END,
 UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@co AND ContentID=@id AND StatusCode=N'PENDING_APPROVAL';
INSERT dbo.TDINContentApprovalHistory(CompanyID,ContentID,ActionCode,FromStatusCode,ToStatusCode,ReasonText,ActionBy)
VALUES(@co,@id,@action,N'PENDING_APPROVAL',@to,@reason,@user);
""", c, tx);
        P(update, "@to", SqlDbType.NVarChar, to, 30); P(update, "@reason", SqlDbType.NVarChar, Clean(input.Reason), 1000);
        P(update, "@user", SqlDbType.BigInt, user); P(update, "@co", SqlDbType.BigInt, company); P(update, "@id", SqlDbType.BigInt, id); P(update, "@action", SqlDbType.NVarChar, action, 30);
        await update.ExecuteNonQueryAsync(token);
        await tx.CommitAsync(token);
        return NoContent();
    }

    async Task<bool> SubmitPermission(SqlConnection c, long company, long user, CancellationToken token)
    {
        if (await IsCompanyAdmin(c, company, user, token)) return true;
        var employee = await CurrentEmployee(c, company, user, token);
        if (employee is null) return false;
        await using var q = new SqlCommand("SELECT COUNT(*) FROM dbo.TDADUserPermissionPoint WHERE CompanyID=@co AND ProjectID=@project AND EmployeeID=@employee AND MenuCode=N'43002' AND PermissionPointCode=N'SUBMIT' AND IsActive=1 AND IsAllowed=1", c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@employee", SqlDbType.BigInt, employee.Value);
        P(q, "@project", SqlDbType.BigInt, long.TryParse(User.FindFirstValue("project_id"), out var project) ? project : 0);
        return Convert.ToInt32(await q.ExecuteScalarAsync(token)) > 0;
    }

    async Task<bool> ApproverPermission(SqlConnection c, long company, long? employee, CancellationToken token)
    {
        if (employee is null) return false;
        await using var q = new SqlCommand("""
SELECT COUNT(*) FROM dbo.TDADUserPermissionPoint P
WHERE P.CompanyID=@co AND P.ProjectID=@permissionProject
  AND P.EmployeeID=@employee AND P.MenuCode=N'43002' AND P.PermissionPointCode=N'APPROVE' AND P.IsActive=1 AND P.IsAllowed=1
""", c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@employee", SqlDbType.BigInt, employee.Value);
        P(q, "@permissionProject", SqlDbType.BigInt, long.TryParse(User.FindFirstValue("project_id"), out var permissionProject) ? permissionProject : 0);
        return Convert.ToInt32(await q.ExecuteScalarAsync(token)) > 0;
    }
}
