using System.Data;
using LaooApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/notification-events")]
public sealed class CompanyNotificationEventController(IConfiguration configuration) : ControllerBase
{
    private long CompanyId => RegistryControllerSupport.ClaimLong(User, "company_id");
    private long UserId => RegistryControllerSupport.ClaimLong(User, "user_id");
    public sealed record Update(bool Enabled, bool Realtime, bool Scheduled, int ReminderDays, TimeSpan ReminderTime);
    public sealed record MenuUpdate(bool Enabled, bool? HomepageEnabled = null, bool? Realtime = null, bool? Scheduled = null, int? ReminderDays = null, TimeSpan? ReminderTime = null);
    public sealed record PostApprovalUpdate(List<string>? Events);
    public sealed record TimeZoneUpdate(string TimeZoneId);
    public sealed record RecipientTarget(string Type, long Id);

    [HttpGet("timezone")]
    public async Task<IActionResult> TimeZoneSettings(CancellationToken token)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,token);
        if (CompanyId<=0 || UserId<=0 || !await CompanyProjectPermission.IsAllowedAsync(db,User,"10012","VIEW",token)) return Forbid();
        await using var q=new SqlCommand("SELECT COALESCE((SELECT TimeZoneId FROM dbo.TDSTCompanyNotificationSettings WHERE CompanyID=@company),N'SE Asia Standard Time'); SELECT name FROM sys.time_zone_info ORDER BY name;",db);
        q.Parameters.AddWithValue("@company",CompanyId);
        await using var r=await q.ExecuteReaderAsync(token); await r.ReadAsync(token); var current=r.GetString(0);
        await r.NextResultAsync(token); var zones=new List<string>(); while(await r.ReadAsync(token)) zones.Add(r.GetString(0));
        return Ok(new {timeZoneId=current,zones});
    }

    [HttpPut("timezone")]
    public async Task<IActionResult> SaveTimeZone(TimeZoneUpdate input,CancellationToken token)
    {
        var zone=input?.TimeZoneId?.Trim(); if(string.IsNullOrEmpty(zone) || zone.Length>128)return BadRequest(new {message="กรุณาเลือกเขตเวลา"});
        await using var db=await RegistryControllerSupport.Open(configuration,token);
        if(CompanyId<=0 || UserId<=0 || !await CompanyProjectPermission.IsAllowedAsync(db,User,"10012","VIEW",token) || !await CompanyProjectPermission.IsAllowedAsync(db,User,"10012","EDIT",token))return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,token);
        await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM sys.time_zone_info WHERE name=@zone) THROW 54242,N'Invalid time zone',1;
UPDATE dbo.TDSTCompanyNotificationSettings WITH(UPDLOCK,HOLDLOCK) SET TimeZoneId=@zone,UpdatedBy=@user,UpdatedAt=SYSUTCDATETIME() WHERE CompanyID=@company;
IF @@ROWCOUNT=0 INSERT dbo.TDSTCompanyNotificationSettings(CompanyID,TimeZoneId,UpdatedBy) VALUES(@company,@zone,@user);
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@user",UserId);q.Parameters.AddWithValue("@zone",zone);
        try {await q.ExecuteNonQueryAsync(token);await tx.CommitAsync(token);return Ok(new {saved=true});}
        catch(SqlException ex) when(ex.Number==54242){return BadRequest(new {message="เขตเวลาที่เลือกไม่รองรับ"});}
    }

    private async Task<bool> HasPaidPackage(SqlConnection db, CancellationToken token)
    {
        await using var q = new SqlCommand("""
SELECT CAST(CASE WHEN EXISTS(
 SELECT 1 FROM dbo.TDSTCompanySetUp C
 JOIN dbo.TDADProject P ON P.ProjectCode=N'LAOO_NOTIFICATION' AND P.IsActive=1
 JOIN dbo.TDADCompanyProject CP ON CP.ProjectID=P.ProjectID AND CP.CompanyID=C.CompanyID AND CP.PartnerID=C.PartnerID AND CP.IsEnabled=1
  AND (CP.StartDate IS NULL OR CP.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CP.ExpireDate IS NULL OR CP.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
 JOIN dbo.TDADCompanyProjectSubscription S ON S.CompanyID=C.CompanyID AND S.PartnerID=C.PartnerID AND S.ProjectID=P.ProjectID AND S.IsCurrent=1
  AND S.StatusCode IN (N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=P.ProjectID AND PK.IsActive=1
 JOIN dbo.TDADProjectPackageFeature PF ON PF.PackageID=PK.PackageID AND PF.FeatureCode=N'NOTIFICATION_SYSTEM' AND PF.IsEnabled=1
 JOIN dbo.TDADCompanyFeature CF ON CF.CompanyID=C.CompanyID AND CF.PartnerID=C.PartnerID AND CF.ProjectID=P.ProjectID AND CF.FeatureCode=PF.FeatureCode AND CF.IsEnabled=1
  AND (CF.StartDate IS NULL OR CF.StartDate<=CONVERT(date,SYSUTCDATETIME())) AND (CF.ExpireDate IS NULL OR CF.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
 JOIN dbo.TDADFeature F ON F.FeatureCode=CF.FeatureCode AND F.IsActive=1
 WHERE C.CompanyID=@company AND C.IsActive=1
) THEN 1 ELSE 0 END AS bit);
""",db);
        q.Parameters.AddWithValue("@company",CompanyId);
        return Convert.ToBoolean(await q.ExecuteScalarAsync(token));
    }

    [HttpGet]
    public async Task<IActionResult> List(CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 ||
            !await CompanyProjectPermission.IsAllowedAsync(db, User, "10012", "VIEW", token)) return Forbid();
        var canEdit = await CompanyProjectPermission.IsAllowedAsync(db, User, "10012", "EDIT", token);
        var paid = await HasPaidPackage(db, token);
        await using var q = new SqlCommand("""
SELECT E.MenuCode,M.MenuName,E.EventCode,E.EventName,E.SupportsRealtime,E.SupportsScheduled,
 COALESCE(S.IsEnabled,CAST(0 AS bit)),COALESCE(S.RealtimeEnabled,CAST(0 AS bit)),COALESCE(S.ScheduledEnabled,CAST(0 AS bit)),
 COALESCE(S.ReminderDays,1),COALESCE(S.ReminderTime,CAST('09:00' AS time)),P.ProjectCode,COALESCE(CM.IsEnabled,CAST(0 AS bit)),E.AvailableFree
FROM dbo.TDSTNotificationEvent E
JOIN dbo.TDADMainMenu M ON M.MenuCode=CASE WHEN E.MenuCode=N'HOME_TASKS' THEN N'10012' ELSE E.MenuCode END AND M.IsActive=1 AND (M.SendToNotificationSystem=1 OR E.MenuCode=N'HOME_TASKS')
JOIN dbo.TDADProjectMenu PM ON PM.MenuCode=M.MenuCode AND PM.IsActive=1
JOIN dbo.TDADProject P ON P.ProjectID=PM.ProjectID AND P.IsActive=1
LEFT JOIN dbo.TDSTCompanyNotificationEvent S ON S.CompanyID=@company AND S.MenuCode=E.MenuCode AND S.EventCode=E.EventCode
LEFT JOIN dbo.TDSTCompanyNotificationMenu CM ON CM.CompanyID=@company AND CM.MenuCode=E.MenuCode
WHERE E.IsActive=1 AND (E.MenuCode<>N'HOME_TASKS' OR P.ProjectCode=N'LAOO') ORDER BY M.MenuName,E.EventName;
""", db);
        q.Parameters.AddWithValue("@company", CompanyId);
        var candidates = new List<(string Menu,string Name,string Event,string EventName,bool Realtime,bool Scheduled,bool Enabled,bool UseRealtime,bool UseScheduled,int Days,TimeSpan Time,string Project,bool MenuEnabled,bool Free)>();
        await using (var r = await q.ExecuteReaderAsync(token))
            while (await r.ReadAsync(token))
                candidates.Add((r.GetString(0),r.GetString(1),r.GetString(2),r.GetString(3),r.GetBoolean(4),r.GetBoolean(5),r.GetBoolean(6),r.GetBoolean(7),r.GetBoolean(8),r.GetInt32(9),r.GetTimeSpan(10),r.GetString(11),r.GetBoolean(12),r.GetBoolean(13)));
        var postApproval = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);
        await using (var postQuery = new SqlCommand("SELECT MenuCode,EventCode FROM dbo.TDSTCompanyNotificationPostApprovalEvent WHERE CompanyID=@company ORDER BY MenuCode,SortOrder,EventCode", db))
        {
            postQuery.Parameters.AddWithValue("@company", CompanyId);
            await using var postReader = await postQuery.ExecuteReaderAsync(token);
            while (await postReader.ReadAsync(token))
            {
                var menuCode = postReader.GetString(0);
                if (!postApproval.TryGetValue(menuCode, out var list)) postApproval[menuCode] = list = [];
                list.Add(postReader.GetString(1));
            }
        }
        var items = new List<object>();
        foreach (var group in candidates.GroupBy(x => x.Menu))
        {
            var first = group.First();
            if (first.Menu != "HOME_TASKS" && !await Laoo.Shared.Contracts.CompanyMenuAccess.IsAllowedForProjectAsync(db, User, first.Project, first.Menu, "VIEW", token)) continue;
            var available = group.Any(x => x.Free) || paid;
            items.Add(new
            {
                menuCode = first.Menu,
                menuName = first.Menu == "HOME_TASKS" ? "หน้าหลัก / งานส่วนตัว" : first.Name,
                eventCode = "__MENU__",
                eventName = string.Join(" • ", group.Select(x => x.EventName).Distinct()),
                supportsRealtime = group.Any(x => x.Realtime),
                supportsScheduled = group.Any(x => x.Scheduled),
                enabled = group.Any(x => x.Enabled),
                realtime = group.Any(x => x.UseRealtime),
                scheduled = group.Any(x => x.UseScheduled),
                reminderDays = group.Select(x => x.Days).FirstOrDefault(),
                reminderTime = group.Select(x => x.Time).FirstOrDefault().ToString(@"hh\:mm"),
                menuEnabled = first.MenuEnabled,
                postApprovalEvents = postApproval.TryGetValue(first.Menu, out var configured) ? configured : [],
                free = group.All(x => x.Free),
                available
            });
        }
        return Ok(new { items, canEdit, paid });
    }

    [NonAction]
    public async Task<IActionResult> SavePostApproval(string menuCode, PostApprovalUpdate input, CancellationToken token)
    {
        var allowed = Laoo.Shared.Contracts.PostApprovalWorkflow.Events.ToHashSet(StringComparer.OrdinalIgnoreCase);
        var values = input?.Events ?? [];
        if (values.Count > allowed.Count || values.Any(x => string.IsNullOrWhiteSpace(x) || !allowed.Contains(x)) || values.Distinct(StringComparer.OrdinalIgnoreCase).Count() != values.Count)
            return BadRequest(new { message = "ลำดับเหตุการณ์ไม่ถูกต้อง" });
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 ||
            !await CompanyProjectPermission.IsAllowedAsync(db, User, "10012", "VIEW", token) ||
            !await CompanyProjectPermission.IsAllowedAsync(db, User, "10012", "EDIT", token) ||
            (menuCode != "HOME_TASKS" && !await CompanyProjectPermission.IsAllowedAsync(db, User, menuCode, "VIEW", token))) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var delete = new SqlCommand("DELETE FROM dbo.TDSTCompanyNotificationPostApprovalEvent WHERE CompanyID=@company AND MenuCode=@menu", db, tx);
        delete.Parameters.AddWithValue("@company", CompanyId); delete.Parameters.AddWithValue("@menu", menuCode);
        await delete.ExecuteNonQueryAsync(token);
        for (var i = 0; i < values.Count; i++)
        {
            await using var insert = new SqlCommand("INSERT dbo.TDSTCompanyNotificationPostApprovalEvent(CompanyID,MenuCode,EventCode,SortOrder,UpdatedBy) VALUES(@company,@menu,@event,@order,@user)", db, tx);
            insert.Parameters.AddWithValue("@company", CompanyId); insert.Parameters.AddWithValue("@menu", menuCode);
            insert.Parameters.AddWithValue("@event", values[i].ToUpperInvariant()); insert.Parameters.AddWithValue("@order", i + 1); insert.Parameters.AddWithValue("@user", UserId);
            await insert.ExecuteNonQueryAsync(token);
        }
        await tx.CommitAsync(token);
        return Ok(new { saved = true });
    }

    [HttpPut("{menuCode}/menu")]
    public async Task<IActionResult> SaveMenu(string menuCode, MenuUpdate input, CancellationToken token)
    {
        if (input is null) return BadRequest();
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 ||
            !await CompanyProjectPermission.IsAllowedAsync(db, User, "10012", "VIEW", token) ||
            !await CompanyProjectPermission.IsAllowedAsync(db, User, "10012", "EDIT", token) ||
            (menuCode != "HOME_TASKS" && !await CompanyProjectPermission.IsAllowedAsync(db, User, menuCode, "VIEW", token))) return Forbid();
        var paid = await HasPaidPackage(db, token);
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var q = new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationEvent E LEFT JOIN dbo.TDADMainMenu M ON E.MenuCode=M.MenuCode
 WHERE E.MenuCode=@menu AND (E.MenuCode=N'HOME_TASKS' OR (M.IsActive=1 AND M.SendToNotificationSystem=1)) AND E.IsActive=1 AND (@paid=1 OR E.AvailableFree=1))
 THROW 54241,N'Invalid notification menu',1;
UPDATE dbo.TDSTCompanyNotificationMenu WITH(UPDLOCK,HOLDLOCK) SET IsEnabled=@menuEnabled,UpdatedBy=@user,UpdatedAt=SYSUTCDATETIME()
 WHERE CompanyID=@company AND MenuCode=@menu;
IF @@ROWCOUNT=0 INSERT dbo.TDSTCompanyNotificationMenu(CompanyID,MenuCode,IsEnabled,UpdatedBy)
 VALUES(@company,@menu,@menuEnabled,@user);
UPDATE dbo.TDSTCompanyNotificationEvent WITH(UPDLOCK,HOLDLOCK)
SET IsEnabled=COALESCE(@eventEnabled,IsEnabled),
    RealtimeEnabled=COALESCE(@realtime,RealtimeEnabled),
    ScheduledEnabled=COALESCE(@scheduled,ScheduledEnabled),
    ReminderDays=COALESCE(@days,ReminderDays),
    ReminderTime=COALESCE(@time,ReminderTime),
    UpdatedBy=@user,UpdatedAt=SYSUTCDATETIME()
WHERE CompanyID=@company AND MenuCode=@menu;
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@user",UserId);
        q.Parameters.AddWithValue("@menu",menuCode);q.Parameters.AddWithValue("@enabled",input.Enabled);
        q.Parameters.AddWithValue("@menuEnabled", input.HomepageEnabled ?? input.Enabled);
        q.Parameters.AddWithValue("@paid",paid);
        q.Parameters.AddWithValue("@eventEnabled", input.Enabled);
        q.Parameters.AddWithValue("@realtime", (object?)input.Realtime ?? DBNull.Value);
        q.Parameters.AddWithValue("@scheduled", (object?)input.Scheduled ?? DBNull.Value);
        q.Parameters.AddWithValue("@days", (object?)input.ReminderDays ?? DBNull.Value);
        q.Parameters.Add("@time", SqlDbType.Time).Value = (object?)input.ReminderTime ?? DBNull.Value;
        try { await q.ExecuteNonQueryAsync(token); await tx.CommitAsync(token); return Ok(new {saved=true}); }
        catch(SqlException ex) when(ex.Number==54241) { return BadRequest(new {message="เมนูไม่รองรับการแจ้งเตือน"}); }
    }

    [HttpPut("{menuCode}/{eventCode}")]
    public async Task<IActionResult> Save(string menuCode, string eventCode, Update input, CancellationToken token)
    {
        if (input is null || input.ReminderDays is < 0 or > 365 || input.ReminderTime < TimeSpan.Zero ||
            input.ReminderTime >= TimeSpan.FromDays(1) || (input.Enabled && !input.Realtime && !input.Scheduled))
            return BadRequest(new { message = "กรุณาตรวจสอบวิธีและเวลาการแจ้งเตือน" });
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 ||
            !await CompanyProjectPermission.IsAllowedAsync(db, User, "10012", "VIEW", token) ||
            !await CompanyProjectPermission.IsAllowedAsync(db, User, "10012", "EDIT", token) ||
            (menuCode != "HOME_TASKS" && !await CompanyProjectPermission.IsAllowedAsync(db, User, menuCode, "VIEW", token))) return Forbid();
        var paid = await HasPaidPackage(db, token);
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var q = new SqlCommand("""
IF NOT EXISTS (SELECT 1 FROM dbo.TDSTNotificationEvent E LEFT JOIN dbo.TDADMainMenu M ON M.MenuCode=E.MenuCode
 WHERE E.MenuCode=@menu AND E.EventCode=@event AND E.IsActive=1 AND (E.MenuCode=N'HOME_TASKS' OR (M.IsActive=1 AND M.SendToNotificationSystem=1))
 AND (@paid=1 OR E.AvailableFree=1) AND (@realtime=0 OR E.SupportsRealtime=1) AND (@scheduled=0 OR E.SupportsScheduled=1))
 THROW 54241,N'Invalid notification event',1;
UPDATE dbo.TDSTCompanyNotificationEvent WITH(UPDLOCK,HOLDLOCK)
 SET IsEnabled=@enabled,RealtimeEnabled=@realtime,ScheduledEnabled=@scheduled,ReminderDays=@days,
 ReminderTime=@time,UpdatedBy=@user,UpdatedAt=SYSUTCDATETIME()
 WHERE CompanyID=@company AND MenuCode=@menu AND EventCode=@event;
IF @@ROWCOUNT=0 INSERT dbo.TDSTCompanyNotificationEvent
 (CompanyID,MenuCode,EventCode,IsEnabled,RealtimeEnabled,ScheduledEnabled,ReminderDays,ReminderTime,UpdatedBy)
 VALUES(@company,@menu,@event,@enabled,@realtime,@scheduled,@days,@time,@user);
""", db, tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@user",UserId);
        q.Parameters.AddWithValue("@menu",menuCode);q.Parameters.AddWithValue("@event",eventCode);
        q.Parameters.AddWithValue("@enabled",input.Enabled);q.Parameters.AddWithValue("@realtime",input.Realtime);
        q.Parameters.AddWithValue("@paid",paid);
        q.Parameters.AddWithValue("@scheduled",input.Scheduled);q.Parameters.AddWithValue("@days",input.ReminderDays);
        q.Parameters.Add("@time",SqlDbType.Time).Value=input.ReminderTime;
        try { await q.ExecuteNonQueryAsync(token); await tx.CommitAsync(token); return Ok(new { saved=true }); }
        catch (SqlException ex) when (ex.Number==54241) { return BadRequest(new { message="เหตุการณ์หรือวิธีแจ้งไม่รองรับ" }); }
    }

    [HttpGet("{menuCode}/{eventCode}/recipients")]
    public async Task<IActionResult> Recipients(string menuCode, string eventCode, CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 ||
            !await CompanyProjectPermission.IsAllowedAsync(db, User, "10012", "VIEW", token) ||
            !await CompanyProjectPermission.IsAllowedAsync(db, User, menuCode, "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationEvent E JOIN dbo.TDADMainMenu M ON M.MenuCode=E.MenuCode AND M.IsActive=1 AND M.SendToNotificationSystem=1 WHERE E.MenuCode=@menu AND E.EventCode=@event AND E.IsActive=1)
 THROW 54241,N'Invalid notification event',1;
SELECT RecipientType,TargetID FROM dbo.TDSTCompanyNotificationRecipient WHERE CompanyID=@company AND MenuCode=@menu AND EventCode=@event ORDER BY RecipientType,TargetID;
SELECT OrgUnitID,UnitType,NameTH,ParentOrgUnitID FROM dbo.TDADOrganizationUnit WHERE CompanyID=@company AND OwnerType='C' AND IsActive=1 AND UnitType IN('DIV','DEP') ORDER BY UnitType,NameTH;
SELECT E.EmployeeID,E.FullName,COALESCE(E.NickName,N''),E.DepartmentOrgUnitID,COALESCE(D.NameTH,N'')
FROM dbo.TDADEmployee E LEFT JOIN dbo.TDADOrganizationUnit D ON D.CompanyID=E.CompanyID AND D.OrgUnitID=E.DepartmentOrgUnitID
WHERE E.CompanyID=@company AND E.IsActive=1 AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1 WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1)
ORDER BY E.FullName,E.EmployeeID;
""", db);
        q.Parameters.AddWithValue("@company", CompanyId); q.Parameters.AddWithValue("@menu", menuCode); q.Parameters.AddWithValue("@event", eventCode);
        try
        {
            var targets = new List<object>(); var units = new List<object>(); var employees = new List<object>();
            await using var r = await q.ExecuteReaderAsync(token);
            while (await r.ReadAsync(token)) targets.Add(new { type = r.GetString(0), id = r.GetInt64(1) });
            await r.NextResultAsync(token); while (await r.ReadAsync(token)) units.Add(new { id=r.GetInt64(0), type=r.GetString(1), name=r.GetString(2), parentId=r.IsDBNull(3)?(long?)null:r.GetInt64(3) });
            await r.NextResultAsync(token); while (await r.ReadAsync(token)) employees.Add(new { id=r.GetInt64(0), name=r.GetString(1), nickname=r.GetString(2), departmentId=r.IsDBNull(3)?(long?)null:r.GetInt64(3), department=r.GetString(4) });
            return Ok(new { targets, units, employees, canEdit = await CompanyProjectPermission.IsAllowedAsync(db, User, "10012", "EDIT", token) });
        }
        catch (SqlException ex) when (ex.Number == 54241) { return NotFound(); }
    }

    [HttpPut("{menuCode}/{eventCode}/recipients")]
    public async Task<IActionResult> SaveRecipients(string menuCode, string eventCode, List<RecipientTarget>? input, CancellationToken token)
    {
        if (input is null || input.Count > 500 || input.Any(x => x is null || x.Id <= 0 || x.Type is not ("DIVISION" or "DEPARTMENT" or "EMPLOYEE")) || input.Select(x => $"{x.Type}:{x.Id}").Distinct().Count() != input.Count)
            return BadRequest(new { message = "ข้อมูลผู้รับแจ้งเตือนไม่ถูกต้อง" });
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await CompanyProjectPermission.IsAllowedAsync(db, User, "10012", "EDIT", token) || !await CompanyProjectPermission.IsAllowedAsync(db, User, menuCode, "VIEW", token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var validate = new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationEvent E JOIN dbo.TDADMainMenu M ON M.MenuCode=E.MenuCode AND M.IsActive=1 AND M.SendToNotificationSystem=1 WHERE E.MenuCode=@menu AND E.EventCode=@event AND E.IsActive=1) THROW 54241,N'Invalid notification event',1;
""", db, tx);
        validate.Parameters.AddWithValue("@menu", menuCode); validate.Parameters.AddWithValue("@event", eventCode);
        try
        {
            await validate.ExecuteNonQueryAsync(token);
            foreach (var item in input)
            {
                var sql = item.Type == "EMPLOYEE"
                    ? "SELECT COUNT_BIG(*) FROM dbo.TDADEmployee E WHERE E.CompanyID=@company AND E.EmployeeID=@id AND E.IsActive=1 AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee UE JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1 WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1)"
                    : "SELECT COUNT_BIG(*) FROM dbo.TDADOrganizationUnit WHERE CompanyID=@company AND OrgUnitID=@id AND OwnerType='C' AND IsActive=1 AND UnitType=@unit";
                await using var check = new SqlCommand(sql, db, tx); check.Parameters.AddWithValue("@company", CompanyId); check.Parameters.AddWithValue("@id", item.Id); if (item.Type != "EMPLOYEE") check.Parameters.AddWithValue("@unit", item.Type == "DIVISION" ? "DIV" : "DEP");
                if (Convert.ToInt64(await check.ExecuteScalarAsync(token)) != 1) return BadRequest(new { message = "ไม่พบฝ่าย แผนก หรือพนักงานที่เลือก" });
            }
            await using (var clear = new SqlCommand("DELETE dbo.TDSTCompanyNotificationRecipient WHERE CompanyID=@company AND MenuCode=@menu AND EventCode=@event", db, tx)) { clear.Parameters.AddWithValue("@company",CompanyId); clear.Parameters.AddWithValue("@menu",menuCode); clear.Parameters.AddWithValue("@event",eventCode); await clear.ExecuteNonQueryAsync(token); }
            foreach (var item in input)
            {
                await using var add = new SqlCommand("INSERT dbo.TDSTCompanyNotificationRecipient(CompanyID,MenuCode,EventCode,RecipientType,TargetID,CreateBy) VALUES(@company,@menu,@event,@type,@id,@user)", db, tx);
                add.Parameters.AddWithValue("@company",CompanyId); add.Parameters.AddWithValue("@menu",menuCode); add.Parameters.AddWithValue("@event",eventCode); add.Parameters.AddWithValue("@type",item.Type); add.Parameters.AddWithValue("@id",item.Id); add.Parameters.AddWithValue("@user",UserId); await add.ExecuteNonQueryAsync(token);
            }
            await tx.CommitAsync(token); return Ok(new { saved = true });
        }
        catch (SqlException ex) when (ex.Number == 54241) { await tx.RollbackAsync(token); return BadRequest(new { message = "เหตุการณ์ไม่รองรับ" }); }
    }
}
