using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooIntranetModule.Controllers;

public sealed partial class IntranetController
{
    [HttpGet("home")]
    public async Task<IActionResult> Home([FromQuery] string? type, [FromQuery] string? search, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43004", "VIEW", token)) return Forbid();
        await EnsureSettings(c, company, user, token);
        var employee = await CurrentEmployee(c, company, user, token);
        var department = await CurrentDepartment(c, company, employee, token);
        const string eligible = """
FROM dbo.TDINContent c
JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=c.CompanyID
LEFT JOIN dbo.TDINContentReceipt r ON r.CompanyID=c.CompanyID AND r.ContentID=c.ContentID AND r.UserID=@user
LEFT JOIN dbo.TDADUser creator ON creator.CompanyID=c.CompanyID AND creator.UserID=c.CreateBy
OUTER APPLY (SELECT TOP(1) emp.FullName FROM dbo.TDADUserEmployee ue
 JOIN dbo.TDADEmployee emp ON emp.CompanyID=ue.CompanyID AND emp.EmployeeID=ue.EmployeeID
 WHERE ue.CompanyID=c.CompanyID AND ue.UserID=c.CreateBy
 ORDER BY ue.IsActive DESC,emp.IsActive DESC,emp.EmployeeID) creatorEmployee
WHERE c.CompanyID=@co AND c.IsActive=1 AND c.IsDisplayed=1 AND c.StatusCode=N'PUBLISHED'
 AND c.PublishAt<=SYSUTCDATETIME() AND(c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME())
 AND (c.TargetMode=N'ALL'
  OR(c.TargetMode=N'EMPLOYEE' AND @employee IS NOT NULL AND EXISTS(SELECT 1 FROM dbo.TDINContentTargetEmployee te WHERE te.CompanyID=c.CompanyID AND te.ContentID=c.ContentID AND te.EmployeeID=@employee))
  OR(c.TargetMode=N'DEPARTMENT' AND @department IS NOT NULL AND EXISTS(SELECT 1 FROM dbo.TDINContentTargetDepartment td WHERE td.CompanyID=c.CompanyID AND td.ContentID=c.ContentID AND td.DepartmentOrgUnitID=@department)))
""";
        var sql = $"""
SELECT * FROM (
SELECT c.ContentID id,c.ContentCode code,c.ContentTypeCode type,c.Title title,c.SummaryText summary,c.BodyText body,c.SourceUrl sourceUrl,c.ImageData imageData,
 c.IsPinned pinned,c.RequiresAcknowledgement requiresAck,c.PublishAt,c.ExpireAt,r.FirstReadAt,r.AcknowledgedAt,
 COALESCE(NULLIF(creatorEmployee.FullName,N''),creator.Username) createdByName,
 TODATETIMEOFFSET(c.CreateDate,'+00:00') createdAt,
 ROW_NUMBER() OVER (PARTITION BY c.ContentTypeCode ORDER BY c.PublishAt DESC,c.ContentID DESC) AS __rank,
 COALESCE(TRY_CONVERT(int,JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE NCHAR(123)+NCHAR(125) END, CONCAT(N'$.',c.ContentTypeCode,N'.limit'))),CASE WHEN c.ContentTypeCode=N'VIDEO' THEN 3 ELSE 10 END) AS __limit
{eligible}
 AND (@type IS NULL OR c.ContentTypeCode=@type)
 AND (@search IS NULL OR c.Title LIKE N'%'+@search+N'%' OR c.SummaryText LIKE N'%'+@search+N'%' OR c.BodyText LIKE N'%'+@search+N'%')
) AS ranked WHERE __rank<=__limit
ORDER BY pinned DESC,PublishAt DESC,id DESC;
SELECT TOP(10) c.ContentID id,c.Title title,c.ExpireAt
{eligible} AND c.RequiresAcknowledgement=1 AND r.AcknowledgedAt IS NULL
ORDER BY c.ExpireAt,c.PublishAt;
SELECT s.ServiceName name,s.ServiceLink link
FROM dbo.TDINOtherService s
JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=s.CompanyID
WHERE s.CompanyID=@co AND s.IsEnabled=1
ORDER BY s.DisplayOrder,s.OtherServiceID;
SELECT CAST(1 AS bit) birthdayEnabled,CAST(1 AS bit) newEmployeeWelcomeEnabled,
 BirthdayAllowLike birthdayAllowLike,BirthdayAllowMessage birthdayAllowMessage,BirthdayAllowImage birthdayAllowImage,
 NewEmployeeWelcomeAllowLike newEmployeeWelcomeAllowLike,NewEmployeeWelcomeAllowMessage newEmployeeWelcomeAllowMessage,
 NewEmployeeWelcomeAllowImage newEmployeeWelcomeAllowImage,
 BirthdayDisplayDaysAfterBirthday birthdayDisplayDaysAfterBirthday,
 NewEmployeeWelcomeDaysAfterStart newEmployeeWelcomeDaysAfterStart,
 CAST(1 AS bit) annualHolidayEnabled,CAST(1 AS bit) otherServicesEnabled,
 CAST(1 AS bit) newsEnabled,NewsDisplayMode newsDisplayMode,CAST(1 AS bit) videoEnabled,CAST(1 AS bit) activityPhotosEnabled
FROM dbo.TDSTCompanySetupSystemIntranet WHERE CompanyID=@co;
DECLARE @today date=CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'SE Asia Standard Time');
SELECT TOP(30) eventType type,employeeID,name,eventDate,employeeCode,nickname,division,department,position,photoData
FROM (
 SELECT N'BIRTHDAY' eventType,e.EmployeeID employeeID,e.FullName name,d.EventDate eventDate,
 e.EmployeeCode employeeCode,e.NickName nickname,dv.NameTH division,dp.NameTH department,pos.Name position,COALESCE((SELECT TOP(1) img.ImageData FROM dbo.TDADEmployeeImage img WHERE img.EmployeeID=e.EmployeeID AND img.ImageType=N'FORMAL' AND ISNULL(img.IsActive,1)=1 AND DATALENGTH(img.ImageData)>0),card.PhotoData) photoData
 FROM dbo.TDSTCompanySetupSystemIntranet cfg
 JOIN dbo.TDADEmployee e ON e.CompanyID=cfg.CompanyID AND e.IsActive=1 AND e.BirthDate IS NOT NULL
 LEFT JOIN dbo.TDINBirthdayCard card ON card.CompanyID=e.CompanyID AND card.EmployeeID=e.EmployeeID
 LEFT JOIN dbo.TDADOrganizationUnit dv ON dv.CompanyID=e.CompanyID AND dv.OrgUnitID=e.DivisionOrgUnitID
 LEFT JOIN dbo.TDADOrganizationUnit dp ON dp.CompanyID=e.CompanyID AND dp.OrgUnitID=e.DepartmentOrgUnitID
 LEFT JOIN dbo.TDSTMaster pos ON pos.OwnerType=N'C' AND ISNULL(pos.OwnerPartnerID,0)=0 AND pos.OwnerCompanyID=e.CompanyID AND pos.MasterGroupCode=N'008' AND pos.MasterCode=e.PositionCode
 CROSS APPLY dbo.TDINBirthdayOccurrence(e.BirthDate,@today,cfg.BirthdayDisplayMode,cfg.BirthdayDaysBefore,cfg.BirthdayDaysAfter) d
 WHERE cfg.CompanyID=@co
 UNION ALL
 SELECT N'NEW_EMPLOYEE',e.EmployeeID,e.FullName,e.StartWorkDate,e.EmployeeCode,e.NickName,dv.NameTH,dp.NameTH,pos.Name,COALESCE((SELECT TOP(1) img.ImageData FROM dbo.TDADEmployeeImage img WHERE img.EmployeeID=e.EmployeeID AND img.ImageType=N'FORMAL' AND ISNULL(img.IsActive,1)=1 AND DATALENGTH(img.ImageData)>0),card.PhotoData)
 FROM dbo.TDSTCompanySetupSystemIntranet cfg
 JOIN dbo.TDADEmployee e ON e.CompanyID=cfg.CompanyID AND e.IsActive=1 AND e.StartWorkDate IS NOT NULL
 LEFT JOIN dbo.TDINWelcomeCard card ON card.CompanyID=e.CompanyID AND card.EmployeeID=e.EmployeeID
 LEFT JOIN dbo.TDADOrganizationUnit dv ON dv.CompanyID=e.CompanyID AND dv.OrgUnitID=e.DivisionOrgUnitID
 LEFT JOIN dbo.TDADOrganizationUnit dp ON dp.CompanyID=e.CompanyID AND dp.OrgUnitID=e.DepartmentOrgUnitID
 LEFT JOIN dbo.TDSTMaster pos ON pos.OwnerType=N'C' AND ISNULL(pos.OwnerPartnerID,0)=0 AND pos.OwnerCompanyID=e.CompanyID AND pos.MasterGroupCode=N'008' AND pos.MasterCode=e.PositionCode
 WHERE cfg.CompanyID=@co
  AND e.StartWorkDate<=@today
  AND e.StartWorkDate>=DATEADD(day,1-cfg.NewEmployeeWelcomeDaysAfterStart,@today)
) celebrations
ORDER BY eventDate DESC,name;
SELECT TOP(40) p.GreetingPostID id,p.GreetingTypeCode type,p.TargetEmployeeID targetEmployeeID,
 target.FullName targetEmployeeName,COALESCE(author.FullName,u.Username) authorName,
 p.MessageText message,p.ImageData imageData,p.ImageContentType imageContentType,p.CreateDate createDate,
 (SELECT COUNT(*) FROM dbo.TDINGreetingPostLike l WHERE l.CompanyID=p.CompanyID AND l.GreetingPostID=p.GreetingPostID) likeCount,
 CASE WHEN EXISTS(SELECT 1 FROM dbo.TDINGreetingPostLike l WHERE l.CompanyID=p.CompanyID AND l.GreetingPostID=p.GreetingPostID AND l.UserID=@user) THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END likedByMe
FROM dbo.TDINGreetingPost p
JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=p.CompanyID
JOIN dbo.TDADEmployee target ON target.CompanyID=p.CompanyID AND target.EmployeeID=p.TargetEmployeeID AND target.IsActive=1
LEFT JOIN dbo.TDADUser u ON u.CompanyID=p.CompanyID AND u.UserID=p.UserID
LEFT JOIN dbo.TDADUserEmployee ue ON ue.CompanyID=u.CompanyID AND ue.UserID=u.UserID AND ue.IsActive=1
LEFT JOIN dbo.TDADEmployee author ON author.CompanyID=ue.CompanyID AND author.EmployeeID=ue.EmployeeID AND author.IsActive=1
OUTER APPLY dbo.TDINBirthdayOccurrence(target.BirthDate,@today,cfg.BirthdayDisplayMode,cfg.BirthdayDaysBefore,cfg.BirthdayDaysAfter) birthday
WHERE p.CompanyID=@co AND p.IsActive=1 AND (
 (p.GreetingTypeCode=N'BIRTHDAY' AND target.BirthDate IS NOT NULL
  AND birthday.EventDate IS NOT NULL)
 OR(p.GreetingTypeCode=N'NEW_EMPLOYEE'
  AND target.StartWorkDate IS NOT NULL AND target.StartWorkDate<=@today
  AND target.StartWorkDate>=DATEADD(day,1-cfg.NewEmployeeWelcomeDaysAfterStart,@today)))
ORDER BY p.CreateDate DESC,p.GreetingPostID DESC;
SELECT l.Template template,l.Orientation orientation,l.FieldsJson fieldsJson,l.BackgroundData backgroundData,cfg.GreetingPhotoWidthPercent photoWidthPercent,cfg.GreetingPhotoHeightPercent photoHeightPercent
FROM dbo.TDSTCompanySetupSystemIntranet cfg LEFT JOIN dbo.TDINBirthdayLayout l ON l.CompanyID=cfg.CompanyID WHERE cfg.CompanyID=@co;
SELECT l.Template template,l.Orientation orientation,l.FieldsJson fieldsJson,l.BackgroundData backgroundData,cfg.GreetingPhotoWidthPercent photoWidthPercent,cfg.GreetingPhotoHeightPercent photoHeightPercent
FROM dbo.TDSTCompanySetupSystemIntranet cfg LEFT JOIN dbo.TDINWelcomeLayout l ON l.CompanyID=cfg.CompanyID WHERE cfg.CompanyID=@co;
""";
        await using var q = new SqlCommand(sql, c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@user", SqlDbType.BigInt, user);
        P(q, "@employee", SqlDbType.BigInt, employee); P(q, "@department", SqlDbType.BigInt, department);
        P(q, "@type", SqlDbType.NVarChar, Clean(type)?.ToUpperInvariant(), 20); P(q, "@search", SqlDbType.NVarChar, Clean(search), 250);
        return Ok(await Multi(q, token, ["items", "required", "otherServices", "features", "celebrations", "greetings", "birthdayLayout", "welcomeLayout"]));
    }

    [HttpPost("home/{id:long}/receipt")]
    public async Task<IActionResult> Receipt(long id, IntranetReceiptInput input, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43004", "VIEW", token)) return Forbid();
        var employee = await CurrentEmployee(c, company, user, token);
        var department = await CurrentDepartment(c, company, employee, token);
        const string eligible = """
SELECT COUNT(*) FROM dbo.TDINContent c
WHERE c.CompanyID=@co AND c.ContentID=@id AND c.IsActive=1 AND c.IsDisplayed=1 AND c.StatusCode=N'PUBLISHED'
 AND c.PublishAt<=SYSUTCDATETIME() AND(c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME())
 AND(c.TargetMode=N'ALL'
  OR(c.TargetMode=N'EMPLOYEE' AND @employee IS NOT NULL AND EXISTS(SELECT 1 FROM dbo.TDINContentTargetEmployee te WHERE te.CompanyID=c.CompanyID AND te.ContentID=c.ContentID AND te.EmployeeID=@employee))
  OR(c.TargetMode=N'DEPARTMENT' AND @department IS NOT NULL AND EXISTS(SELECT 1 FROM dbo.TDINContentTargetDepartment td WHERE td.CompanyID=c.CompanyID AND td.ContentID=c.ContentID AND td.DepartmentOrgUnitID=@department)))
""";
        await using var check = new SqlCommand(eligible, c);
        P(check, "@co", SqlDbType.BigInt, company); P(check, "@id", SqlDbType.BigInt, id);
        P(check, "@employee", SqlDbType.BigInt, employee); P(check, "@department", SqlDbType.BigInt, department);
        if (Convert.ToInt32(await check.ExecuteScalarAsync(token)) != 1) return NotFound();
        await using var q = new SqlCommand("""
MERGE dbo.TDINContentReceipt AS target
USING(SELECT @co CompanyID,@id ContentID,@user UserID) source
ON target.CompanyID=source.CompanyID AND target.ContentID=source.ContentID AND target.UserID=source.UserID
WHEN MATCHED THEN UPDATE SET LastReadAt=SYSUTCDATETIME(),AcknowledgedAt=CASE WHEN @ack=1 THEN COALESCE(target.AcknowledgedAt,SYSUTCDATETIME()) ELSE target.AcknowledgedAt END
WHEN NOT MATCHED THEN INSERT(CompanyID,ContentID,UserID,AcknowledgedAt) VALUES(@co,@id,@user,CASE WHEN @ack=1 THEN SYSUTCDATETIME() END);
""", c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@id", SqlDbType.BigInt, id); P(q, "@user", SqlDbType.BigInt, user); P(q, "@ack", SqlDbType.Bit, input.Acknowledge);
        await q.ExecuteNonQueryAsync(token);
        return NoContent();
    }

    [HttpGet("reports")]
    public async Task<IActionResult> Reports(CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43005", "VIEW", token)) return Forbid();
        const string sql = """
SELECT COUNT(*) totalContent,
 SUM(CASE WHEN StatusCode=N'PUBLISHED' THEN 1 ELSE 0 END) publishedContent,
 SUM(CASE WHEN StatusCode=N'PENDING_APPROVAL' THEN 1 ELSE 0 END) pendingContent,
 SUM(CASE WHEN RequiresAcknowledgement=1 THEN 1 ELSE 0 END) acknowledgementContent
FROM dbo.TDINContent WHERE CompanyID=@co AND IsActive=1;
SELECT TOP(100) c.ContentID id,c.ContentCode code,c.Title title,c.ContentTypeCode type,c.StatusCode status,c.PublishAt,c.ExpireAt,
 (SELECT COUNT(*) FROM dbo.TDINContentReceipt r WHERE r.CompanyID=c.CompanyID AND r.ContentID=c.ContentID) readCount,
 (SELECT COUNT(*) FROM dbo.TDINContentReceipt r WHERE r.CompanyID=c.CompanyID AND r.ContentID=c.ContentID AND r.AcknowledgedAt IS NOT NULL) acknowledgedCount
FROM dbo.TDINContent c WHERE c.CompanyID=@co AND c.IsActive=1 ORDER BY c.CreateDate DESC,c.ContentID DESC;
SELECT TOP(100) h.ContentApprovalHistoryID id,c.ContentCode code,c.Title title,h.ActionCode action,h.FromStatusCode fromStatus,h.ToStatusCode toStatus,h.ReasonText reason,h.ActionBy,h.ActionAt
FROM dbo.TDINContentApprovalHistory h JOIN dbo.TDINContent c ON c.CompanyID=h.CompanyID AND c.ContentID=h.ContentID
WHERE h.CompanyID=@co ORDER BY h.ActionAt DESC,h.ContentApprovalHistoryID DESC;
""";
        await using var q = new SqlCommand(sql, c); P(q, "@co", SqlDbType.BigInt, company);
        return Ok(await Multi(q, token, ["summary", "items", "history"]));
    }
}
