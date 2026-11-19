using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooIntranetModule.Controllers;

public sealed partial class IntranetController
{
    const int GreetingImageMaxBytes = 1024 * 1024;

    [HttpPost("home/greetings")]
    public async Task<IActionResult> CreateGreeting(
        IntranetGreetingInput input,
        CancellationToken token)
    {
        var type = input.Type?.Trim().ToUpperInvariant();
        if (type is not ("BIRTHDAY" or "NEW_EMPLOYEE"))
            return Bad("ประเภทคำอวยพรไม่ถูกต้อง", "เลือกคำอวยพรวันเกิดหรือยินดีต้อนรับพนักงานใหม่");
        var message = Clean(input.Message);
        if (message?.Length > 1000)
            return Bad("ข้อความยาวเกินกำหนด", "ข้อความต้องไม่เกิน 1,000 ตัวอักษร");

        byte[]? image = null;
        var imageType = Clean(input.ImageContentType)?.ToLowerInvariant();
        if (!string.IsNullOrWhiteSpace(input.ImageDataBase64))
        {
            if (input.ImageDataBase64.Length > 1_398_104)
                return Bad("รูปภาพมีขนาดเกินกำหนด", "แนบรูปภาพได้ไม่เกิน 1 MB ต่อรูป");
            try { image = Convert.FromBase64String(input.ImageDataBase64); }
            catch (FormatException) { return Bad("รูปภาพไม่ถูกต้อง", "เลือกไฟล์รูปภาพแล้วลองอีกครั้ง"); }
            if (image.Length is 0 or > GreetingImageMaxBytes || !ValidGreetingImage(imageType, image))
                return Bad("รูปภาพไม่ถูกต้อง", "รองรับไฟล์ JPG, PNG หรือ WebP ขนาดไม่เกิน 1 MB");
        }
        else if (!string.IsNullOrWhiteSpace(imageType))
        {
            return Bad("ไม่พบข้อมูลรูปภาพ", "แนบรูปภาพใหม่อีกครั้ง");
        }
        if (message is null && image is null)
            return Bad("ยังไม่มีคำอวยพร", "พิมพ์ข้อความหรือแนบรูปภาพก่อนส่ง");
        if (!Scope(out var company, out var user)) return Forbid();

        await using var c = await Open(token);
        if (!await Can(c, "43004", "VIEW", token)) return Forbid();
        var flags = await GreetingOptions(c, company, input.TargetEmployeeID, type, token);
        if (flags is null)
            return Conflict(new { message = "ไม่พบรายการนี้", description = "รายการนี้ไม่ได้อยู่ในช่วงแสดงผลที่ตั้งค่าไว้ หรือไม่ได้เปิดใช้งาน" });
        if (message is not null && !flags.Value.AllowMessage)
            return Forbid();
        if (image is not null && !flags.Value.AllowImage)
            return Forbid();

        await using var q = new SqlCommand("""
INSERT dbo.TDINGreetingPost
 (CompanyID,ProjectID,TargetEmployeeID,GreetingTypeCode,UserID,MessageText,ImageData,ImageContentType)
SELECT @co,cfg.ProjectID,@employee,@type,@user,@message,@image,@imageType
FROM dbo.TDSTCompanySetupSystemIntranet cfg WHERE cfg.CompanyID=@co;
SELECT CAST(SCOPE_IDENTITY() AS bigint);
""", c);
        P(q, "@co", SqlDbType.BigInt, company);
        P(q, "@employee", SqlDbType.BigInt, input.TargetEmployeeID);
        P(q, "@type", SqlDbType.NVarChar, type, 20);
        P(q, "@user", SqlDbType.BigInt, user);
        P(q, "@message", SqlDbType.NVarChar, message, 1000);
        P(q, "@image", SqlDbType.VarBinary, image);
        P(q, "@imageType", SqlDbType.NVarChar, imageType, 100);
        var id = Convert.ToInt64(await q.ExecuteScalarAsync(token));
        return Ok(new { id });
    }

    [HttpPost("home/greetings/{id:long}/like")]
    public async Task<IActionResult> ToggleGreetingLike(long id, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43004", "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("""
DECLARE @type nvarchar(20),@employee bigint,@today date=CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'SE Asia Standard Time');
SELECT @type=GreetingTypeCode,@employee=TargetEmployeeID
FROM dbo.TDINGreetingPost WHERE CompanyID=@co AND GreetingPostID=@id AND IsActive=1;
IF @type IS NULL THROW 54320,N'Greeting post is unavailable.',1;
IF @type=N'BIRTHDAY' AND NOT EXISTS(
 SELECT 1 FROM dbo.TDSTCompanySetupSystemIntranet cfg JOIN dbo.TDADEmployee e ON e.CompanyID=cfg.CompanyID
 CROSS APPLY dbo.TDINBirthdayOccurrence(e.BirthDate,@today,cfg.BirthdayDisplayMode,cfg.BirthdayDaysBefore,cfg.BirthdayDaysAfter) d
 WHERE cfg.CompanyID=@co AND cfg.BirthdayAllowLike=1
  AND e.EmployeeID=@employee AND e.IsActive=1 AND e.BirthDate IS NOT NULL)
 THROW 54321,N'Birthday like is unavailable.',1;
IF @type=N'NEW_EMPLOYEE' AND NOT EXISTS(
 SELECT 1 FROM dbo.TDSTCompanySetupSystemIntranet cfg JOIN dbo.TDADEmployee e ON e.CompanyID=cfg.CompanyID
 WHERE cfg.CompanyID=@co AND cfg.NewEmployeeWelcomeAllowLike=1
  AND e.EmployeeID=@employee AND e.IsActive=1 AND e.StartWorkDate IS NOT NULL
  AND e.StartWorkDate<=@today AND e.StartWorkDate>=DATEADD(day,1-cfg.NewEmployeeWelcomeDaysAfterStart,@today))
 THROW 54321,N'Welcome like is unavailable.',1;
IF EXISTS(SELECT 1 FROM dbo.TDINGreetingPostLike WHERE CompanyID=@co AND GreetingPostID=@id AND UserID=@user)
 DELETE dbo.TDINGreetingPostLike WHERE CompanyID=@co AND GreetingPostID=@id AND UserID=@user;
ELSE
 INSERT dbo.TDINGreetingPostLike(CompanyID,GreetingPostID,UserID) VALUES(@co,@id,@user);
""", c);
        P(q, "@co", SqlDbType.BigInt, company);
        P(q, "@user", SqlDbType.BigInt, user);
        P(q, "@id", SqlDbType.BigInt, id);
        try { await q.ExecuteNonQueryAsync(token); }
        catch (SqlException ex) when (ex.Number == 54320)
        {
            return NotFound(new { message = "ไม่พบคำอวยพร", description = "โหลดหน้าใหม่แล้วลองอีกครั้ง" });
        }
        catch (SqlException ex) when (ex.Number == 54321)
        {
            return Conflict(new { message = "กด Like ไม่ได้", description = "ตัวเลือกนี้ไม่ได้เปิดใช้หรือรายการหมดช่วงแสดงผลแล้ว" });
        }
        return NoContent();
    }

    async Task<(bool AllowMessage, bool AllowImage)?> GreetingOptions(
        SqlConnection c,
        long company,
        long employee,
        string type,
        CancellationToken token)
    {
        await using var q = new SqlCommand("""
DECLARE @today date=CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'SE Asia Standard Time');
SELECT CASE WHEN @type=N'BIRTHDAY' THEN cfg.BirthdayAllowMessage ELSE cfg.NewEmployeeWelcomeAllowMessage END,
       CASE WHEN @type=N'BIRTHDAY' THEN cfg.BirthdayAllowImage ELSE cfg.NewEmployeeWelcomeAllowImage END
FROM dbo.TDSTCompanySetupSystemIntranet cfg
JOIN dbo.TDADEmployee e ON e.CompanyID=cfg.CompanyID AND e.EmployeeID=@employee AND e.IsActive=1
CROSS APPLY dbo.TDINBirthdayOccurrence(e.BirthDate,@today,cfg.BirthdayDisplayMode,cfg.BirthdayDaysBefore,cfg.BirthdayDaysAfter) d
WHERE cfg.CompanyID=@co AND @type=N'BIRTHDAY'
 AND e.BirthDate IS NOT NULL
UNION ALL
SELECT cfg.NewEmployeeWelcomeAllowMessage,cfg.NewEmployeeWelcomeAllowImage
FROM dbo.TDSTCompanySetupSystemIntranet cfg
JOIN dbo.TDADEmployee e ON e.CompanyID=cfg.CompanyID AND e.EmployeeID=@employee AND e.IsActive=1
WHERE cfg.CompanyID=@co AND @type=N'NEW_EMPLOYEE'
 AND e.StartWorkDate IS NOT NULL AND e.StartWorkDate<=@today
 AND e.StartWorkDate>=DATEADD(day,1-cfg.NewEmployeeWelcomeDaysAfterStart,@today);
""", c);
        P(q, "@co", SqlDbType.BigInt, company);
        P(q, "@employee", SqlDbType.BigInt, employee);
        P(q, "@type", SqlDbType.NVarChar, type, 20);
        await using var r = await q.ExecuteReaderAsync(token);
        if (!await r.ReadAsync(token)) return null;
        return (r.GetBoolean(0), r.GetBoolean(1));
    }

    static bool ValidGreetingImage(string? contentType, byte[] bytes)
    {
        if (contentType == "image/jpeg")
            return bytes.Length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
        if (contentType == "image/png")
            return bytes.Length >= 8 && bytes.AsSpan(0, 8).SequenceEqual(
                new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A });
        if (contentType == "image/webp")
            return bytes.Length >= 12 && bytes.AsSpan(0, 4).SequenceEqual("RIFF"u8) && bytes.AsSpan(8, 4).SequenceEqual("WEBP"u8);
        return false;
    }
}
