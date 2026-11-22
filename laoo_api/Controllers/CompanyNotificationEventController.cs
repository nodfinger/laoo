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
    public sealed record MenuUpdate(bool Enabled);
    public sealed record TimeZoneUpdate(string TimeZoneId);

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
        var items = new List<object>();
        foreach (var x in candidates)
            if (x.Menu == "HOME_TASKS" || await Laoo.Shared.Contracts.CompanyMenuAccess.IsAllowedForProjectAsync(db, User, x.Project, x.Menu, "VIEW", token))
                items.Add(new { menuCode=x.Menu, menuName=x.Menu == "HOME_TASKS" ? "หน้าหลัก / งานส่วนตัว" : x.Name, eventCode=x.Event, eventName=x.EventName,
                    supportsRealtime=x.Realtime, supportsScheduled=x.Scheduled, enabled=x.Enabled,
                    realtime=x.UseRealtime, scheduled=x.UseScheduled, reminderDays=x.Days, reminderTime=x.Time.ToString(@"hh\:mm"),menuEnabled=x.MenuEnabled,free=x.Free,available=x.Free || paid });
        return Ok(new { items, canEdit, paid });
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
UPDATE dbo.TDSTCompanyNotificationMenu WITH(UPDLOCK,HOLDLOCK) SET IsEnabled=@enabled,UpdatedBy=@user,UpdatedAt=SYSUTCDATETIME()
 WHERE CompanyID=@company AND MenuCode=@menu;
IF @@ROWCOUNT=0 INSERT dbo.TDSTCompanyNotificationMenu(CompanyID,MenuCode,IsEnabled,UpdatedBy)
 VALUES(@company,@menu,@enabled,@user);
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@user",UserId);
        q.Parameters.AddWithValue("@menu",menuCode);q.Parameters.AddWithValue("@enabled",input.Enabled);
        q.Parameters.AddWithValue("@paid",paid);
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
}
