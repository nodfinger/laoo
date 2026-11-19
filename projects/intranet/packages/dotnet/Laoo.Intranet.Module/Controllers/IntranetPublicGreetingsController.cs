using System.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.AspNetCore.RateLimiting;

namespace LaooIntranetModule.Controllers;

public sealed record PublicGreetingInput(long CompanyId, long EmployeeId, string? Type, DateTime EventDate, string? Message, string? ImageBase64, string? ImageType, Guid? BrowserKey, string? StickerCode = null, int Page = 1);

public sealed partial class IntranetPublicLayoutController
{
    // Resolve the card against the published page and its company's active subscription.
    private async Task<(bool Like,bool Message,bool Image)?> PublicGreetingOptions(SqlConnection db, PublicGreetingInput input, CancellationToken token)
    {
        if (input.Type is not ("BIRTHDAY" or "WELCOME") || input.CompanyId<=0 || input.EmployeeId<=0) return null;
        await using var q=new SqlCommand("""
DECLARE @today date=CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'SE Asia Standard Time');
SELECT CASE WHEN @type=N'BIRTHDAY' THEN cfg.BirthdayAllowLike ELSE cfg.NewEmployeeWelcomeAllowLike END,
 CASE WHEN @type=N'BIRTHDAY' THEN cfg.BirthdayAllowMessage ELSE cfg.NewEmployeeWelcomeAllowMessage END,
 CASE WHEN @type=N'BIRTHDAY' THEN cfg.BirthdayAllowImage ELSE cfg.NewEmployeeWelcomeAllowImage END
FROM dbo.TDSTCompanySetupSystemIntranet cfg JOIN dbo.TDADEmployee e ON e.CompanyID=cfg.CompanyID AND e.EmployeeID=@employee AND e.IsActive=1
JOIN dbo.TDSTCompanySetUp co ON co.CompanyID=cfg.CompanyID AND co.OwnerType='C' AND co.IsActive=1
LEFT JOIN dbo.TDINBirthdayCard bc ON bc.CompanyID=e.CompanyID AND bc.EmployeeID=e.EmployeeID
LEFT JOIN dbo.TDINWelcomeCard wc ON wc.CompanyID=e.CompanyID AND wc.EmployeeID=e.EmployeeID
WHERE cfg.CompanyID=@co AND EXISTS(SELECT 1 FROM dbo.TDINPublicLayout l CROSS APPLY OPENJSON(CASE WHEN ISJSON(l.PublishedJson)=1 THEN l.PublishedJson ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') b WHERE l.LayoutID=1 AND b.BlockType=@type)
AND EXISTS(SELECT 1 FROM dbo.TDADProject p JOIN dbo.TDADProjectMenu pm ON pm.ProjectID=p.ProjectID AND pm.MenuCode=N'43004' AND pm.IsActive=1 JOIN dbo.TDADMainMenu m ON m.MenuCode=pm.MenuCode AND m.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription s ON s.ProjectID=p.ProjectID AND s.CompanyID=cfg.CompanyID AND s.PartnerID=co.PartnerID AND s.IsCurrent=1 JOIN dbo.TDADProjectPackage pk ON pk.PackageID=s.PackageID AND pk.ProjectID=s.ProjectID AND pk.IsActive=1 WHERE p.ProjectCode=N'LAOO_INTRANET' AND p.IsActive=1 AND s.StatusCode IN(N'ACTIVE',N'TRIAL') AND s.StartDate<=@today AND (s.ExpireDate IS NULL OR s.ExpireDate>=@today) AND (NULLIF(LTRIM(RTRIM(m.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature pf WHERE pf.PackageID=pk.PackageID AND pf.FeatureCode=m.FeatureCode AND pf.IsEnabled=1)))
AND ((@type=N'BIRTHDAY' AND (cfg.BirthdayCardDisplayMode=N'AUTO' OR bc.PhotoData IS NOT NULL) AND EXISTS(SELECT 1 FROM dbo.TDINBirthdayOccurrence(CASE WHEN cfg.BirthdayCardDisplayMode=N'MANUAL' AND bc.BirthMonth IS NOT NULL AND bc.BirthDay IS NOT NULL THEN DATEFROMPARTS(2000,bc.BirthMonth,bc.BirthDay) WHEN cfg.BirthdayCardDisplayMode=N'AUTO' THEN e.BirthDate ELSE NULL END,@today,cfg.BirthdayDisplayMode,cfg.BirthdayDaysBefore,cfg.BirthdayDaysAfter) d WHERE d.EventDate=@eventDate)) OR (@type=N'WELCOME' AND (cfg.WelcomeCardDisplayMode=N'AUTO' OR wc.PhotoData IS NOT NULL) AND CONVERT(date,e.StartWorkDate)=@eventDate AND e.StartWorkDate<=@today AND e.StartWorkDate>=DATEADD(day,1-cfg.NewEmployeeWelcomeDaysAfterStart,@today)));
""",db);
        q.Parameters.AddWithValue("@co",input.CompanyId);q.Parameters.AddWithValue("@employee",input.EmployeeId);q.Parameters.AddWithValue("@type",input.Type);q.Parameters.Add("@eventDate",SqlDbType.Date).Value=input.EventDate.Date;
        await using var r=await q.ExecuteReaderAsync(token);return await r.ReadAsync(token)?(r.GetBoolean(0),r.GetBoolean(1),r.GetBoolean(2)):null;
    }

    [AllowAnonymous, HttpPost("greetings/list")]
    public async Task<IActionResult> PublicGreetingList(PublicGreetingInput input,CancellationToken token)
    {
        await using var db=await Open(token); if(await PublicGreetingOptions(db,input,token) is null)return Forbid();
        await using var q=new SqlCommand("""
SELECT COUNT(*),CASE WHEN EXISTS(SELECT 1 FROM dbo.TDINPublicGreetingLike WHERE CompanyID=@co AND EmployeeID=@employee AND EventType=@type AND EventDate=@date AND BrowserKey=@key) THEN 1 ELSE 0 END,
 (SELECT COUNT(*) FROM dbo.TDINPublicGreeting WHERE CompanyID=@co AND EmployeeID=@employee)
 FROM dbo.TDINPublicGreetingLike WHERE CompanyID=@co AND EmployeeID=@employee AND EventType=@type AND EventDate=@date;
""",db);
        q.Parameters.AddWithValue("@co",input.CompanyId);q.Parameters.AddWithValue("@employee",input.EmployeeId);q.Parameters.AddWithValue("@type",input.Type!);q.Parameters.Add("@date",SqlDbType.Date).Value=input.EventDate.Date;q.Parameters.AddWithValue("@key",(object?)input.BrowserKey??DBNull.Value);
        await using var r=await q.ExecuteReaderAsync(token);await r.ReadAsync(token);return Ok(new {count=r.GetInt32(0),liked=r.GetInt32(1)==1,messageTotal=r.GetInt32(2)});
    }

    [AllowAnonymous, HttpPost("greetings/history")]
    public async Task<IActionResult> PublicGreetingHistory(PublicGreetingInput input,CancellationToken token)
    {
        await using var db=await Open(token);if(await PublicGreetingOptions(db,input,token) is null)return Forbid();
        var page=Math.Clamp(input.Page,1,100000);
        await using var q=new SqlCommand("""
SELECT kind,MessageText,ImageData,ImageContentType,StickerCode FROM (
 SELECT N'MESSAGE' kind,MessageText,ImageData,ImageContentType,StickerCode,CreatedAt,Id AS sortId FROM dbo.TDINPublicGreeting WHERE CompanyID=@co AND EmployeeID=@employee
 UNION ALL SELECT N'LIKE',NULL,NULL,NULL,NULL,CreatedAt,Id FROM dbo.TDINPublicGreetingLikeHistory WHERE CompanyID=@co AND EmployeeID=@employee
) h ORDER BY CreatedAt DESC,kind,sortId DESC OFFSET @skip ROWS FETCH NEXT 51 ROWS ONLY;
SELECT (SELECT COUNT(*) FROM dbo.TDINPublicGreetingLike WHERE CompanyID=@co AND EmployeeID=@employee),
       (SELECT COUNT(*) FROM dbo.TDINPublicGreeting WHERE CompanyID=@co AND EmployeeID=@employee);
""",db);
        q.Parameters.AddWithValue("@co",input.CompanyId);q.Parameters.AddWithValue("@employee",input.EmployeeId);q.Parameters.AddWithValue("@type",input.Type!);q.Parameters.AddWithValue("@skip",(page-1)*50);
        await using var r=await q.ExecuteReaderAsync(token);var items=new List<object>();while(await r.ReadAsync(token))items.Add(new {kind=r.GetString(0),message=r.IsDBNull(1)?null:r.GetString(1),imageBase64=r.IsDBNull(2)?null:Convert.ToBase64String((byte[])r[2]),imageType=r.IsDBNull(3)?null:r.GetString(3),stickerCode=r.IsDBNull(4)?null:r.GetString(4)});
        var more=items.Count>50;await r.NextResultAsync(token);await r.ReadAsync(token);
        return Ok(new {items=items.Take(50),more,likeTotal=r.GetInt32(0),messageTotal=r.GetInt32(1)});
    }

    [AllowAnonymous, HttpPost("greetings")]
    [EnableRateLimiting("provider-review")]
    [RequestSizeLimit(1500000)]
    public async Task<IActionResult> PublicGreeting(PublicGreetingInput input,CancellationToken token)
    {
        if(input.Type is not ("BIRTHDAY" or "WELCOME"))return BadRequest();
        var message=input.Message?.Trim(); if(message?.Length>1000)return BadRequest();
        byte[]? image=null; var mime=input.ImageType?.ToLowerInvariant();
        if(!string.IsNullOrEmpty(input.ImageBase64)) { if(input.ImageBase64.Length>1398104)return BadRequest(); try { image=Convert.FromBase64String(input.ImageBase64); } catch(FormatException) { return BadRequest(); }
            if(image.Length is 0 or >1048576 || !(mime=="image/jpeg" && image.Length>=3 && image[0]==255 && image[1]==216 && image[2]==255 || mime=="image/png" && image.Length>=8 && image.AsSpan(0,8).SequenceEqual(new byte[]{137,80,78,71,13,10,26,10}) || mime=="image/webp" && image.Length>=12 && image.AsSpan(0,4).SequenceEqual("RIFF"u8) && image.AsSpan(8,4).SequenceEqual("WEBP"u8))) return BadRequest(); }
        var sticker=input.StickerCode?.Trim();
        if(sticker is not null) { var prefix=sticker.StartsWith("EMOJI_",StringComparison.Ordinal)?"EMOJI_":input.Type+"_"; if(!sticker.StartsWith(prefix,StringComparison.Ordinal) || !int.TryParse(sticker[prefix.Length..],out var stickerNumber) || stickerNumber is < 1 or > 50)return BadRequest(); }
        if(string.IsNullOrEmpty(message) && image is null && sticker is null)return BadRequest();
        await using var db=await Open(token); var flags=await PublicGreetingOptions(db,input,token);
        if(flags is null || (!string.IsNullOrEmpty(message) && !flags.Value.Message) || ((image is not null || sticker is not null) && !flags.Value.Image))return Forbid();
        await using var q=new SqlCommand("INSERT dbo.TDINPublicGreeting(CompanyID,EmployeeID,EventType,EventDate,MessageText,ImageData,ImageContentType,StickerCode) VALUES(@co,@employee,@type,@date,@message,@image,@mime,@sticker)",db);
        q.Parameters.AddWithValue("@co",input.CompanyId);q.Parameters.AddWithValue("@employee",input.EmployeeId);q.Parameters.AddWithValue("@type",input.Type!);q.Parameters.Add("@date",SqlDbType.Date).Value=input.EventDate.Date;q.Parameters.Add("@message",SqlDbType.NVarChar,1000).Value=(object?)message??DBNull.Value;q.Parameters.Add("@image",SqlDbType.VarBinary).Value=(object?)image??DBNull.Value;q.Parameters.Add("@mime",SqlDbType.NVarChar,30).Value=(object?)mime??DBNull.Value;
        q.Parameters.Add("@sticker",SqlDbType.NVarChar,20).Value=(object?)sticker??DBNull.Value;
        await q.ExecuteNonQueryAsync(token);return Ok();
    }

    [AllowAnonymous, HttpPost("greetings/like")]
    [EnableRateLimiting("provider-review")]
    public async Task<IActionResult> PublicGreetingLike(PublicGreetingInput input,CancellationToken token)
    {
        if(input.BrowserKey is null || input.BrowserKey==Guid.Empty)return BadRequest();
        await using var db=await Open(token); var flags=await PublicGreetingOptions(db,input,token);if(flags is null || !flags.Value.Like)return Forbid();
        await using var q=new SqlCommand("""
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF EXISTS(SELECT 1 FROM dbo.TDINPublicGreetingLike WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@co AND EmployeeID=@employee AND EventType=@type AND EventDate=@date AND BrowserKey=@key)
 DELETE FROM dbo.TDINPublicGreetingLike WHERE CompanyID=@co AND EmployeeID=@employee AND EventType=@type AND EventDate=@date AND BrowserKey=@key;
ELSE BEGIN
 INSERT dbo.TDINPublicGreetingLike(CompanyID,EmployeeID,EventType,EventDate,BrowserKey) VALUES(@co,@employee,@type,@date,@key);
 INSERT dbo.TDINPublicGreetingLikeHistory(CompanyID,EmployeeID,EventType,EventDate) VALUES(@co,@employee,@type,@date);
END;
DECLARE @count int=(SELECT COUNT(*) FROM dbo.TDINPublicGreetingLike WHERE CompanyID=@co AND EmployeeID=@employee AND EventType=@type AND EventDate=@date);
COMMIT;
SELECT @count;
""",db);
        q.Parameters.AddWithValue("@co",input.CompanyId);q.Parameters.AddWithValue("@employee",input.EmployeeId);q.Parameters.AddWithValue("@type",input.Type!);q.Parameters.Add("@date",SqlDbType.Date).Value=input.EventDate.Date;q.Parameters.AddWithValue("@key",input.BrowserKey.Value);
        return Ok(new { count=Convert.ToInt32(await q.ExecuteScalarAsync(token)) });
    }
}
