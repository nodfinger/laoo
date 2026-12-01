using System.Data;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooIntranetModule.Controllers;

public sealed partial class IntranetController
{
    private static readonly string[] BirthdayFields = ["code", "name", "nickname", "division", "department", "position", "birthday"];

    [HttpGet("settings/birthday-layout")]
    public Task<IActionResult> BirthdayLayout(CancellationToken token) => GetGreetingLayout(false, token);
    [HttpGet("settings/welcome-layout")]
    public Task<IActionResult> WelcomeLayout(CancellationToken token) => GetGreetingLayout(true, token);
    async Task<IActionResult> GetGreetingLayout(bool welcome, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43001", "VIEW", token)) return Forbid();
        var table = welcome ? "dbo.TDINWelcomeLayout" : "dbo.TDINBirthdayLayout";
        await using var q = new SqlCommand($"SELECT COALESCE(l.Template,1) template,COALESCE(l.Orientation,N'LANDSCAPE') orientation,l.FieldsJson fieldsJson,l.BackgroundData backgroundData,cfg.GreetingPhotoWidthPercent photoWidthPercent,cfg.GreetingPhotoHeightPercent photoHeightPercent FROM dbo.TDSTCompanySetupSystemIntranet cfg LEFT JOIN {table} l ON l.CompanyID=cfg.CompanyID WHERE cfg.CompanyID=@co", c);
        P(q, "@co", SqlDbType.BigInt, company);
        var result = await Multi(q, token, ["items"]);
        return Ok(result);
    }

    [HttpPut("settings/birthday-layout")]
    public Task<IActionResult> SaveBirthdayLayout(BirthdayLayoutInput input, CancellationToken token) => SaveGreetingLayout(false, input, token);
    [HttpPut("settings/welcome-layout")]
    public Task<IActionResult> SaveWelcomeLayout(BirthdayLayoutInput input, CancellationToken token) => SaveGreetingLayout(true, input, token);
    async Task<IActionResult> SaveGreetingLayout(bool welcome, BirthdayLayoutInput input, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43001", "EDIT", token)) return Forbid();
        var fields = welcome ? new[] { "code", "name", "nickname", "division", "department", "position", "startDate" } : BirthdayFields;
        if (input.Template is < 1 or > 3 || !new[] { "LANDSCAPE", "PORTRAIT" }.Contains(input.Orientation) || input.Fields is null || input.Fields.Distinct().Count() != input.Fields.Length || input.Fields.Any(x => !fields.Contains(x)))
            return Bad("รูปแบบไม่ถูกต้อง", "กรุณาตรวจสอบรูปแบบและข้อมูลที่เลือก");
        if (input.PhotoWidthPercent is < 1 or > 100 || input.PhotoHeightPercent is < 1 or > 100)
            return Bad("ขนาดรูปไม่ถูกต้อง", "ขนาดรูปต้องอยู่ระหว่าง 1 ถึง 100 เปอร์เซ็นต์");
        byte[]? image = null;
        if (!string.IsNullOrEmpty(input.BackgroundData))
        {
            if (input.BackgroundData.Length > 4194304) return Bad("รูปภาพใหญ่เกินไป", "รูปภาพต้องไม่เกิน 3 MB");
            try { image = Convert.FromBase64String(input.BackgroundData); } catch (FormatException) { return Bad("รูปภาพไม่ถูกต้อง", "กรุณาเลือกไฟล์รูปภาพใหม่"); }
            if (image.Length > 3145728 || !(image.Length >= 3 && image[0] == 0xff && image[1] == 0xd8 && image[2] == 0xff || image.Length >= 8 && image.AsSpan(0, 8).SequenceEqual(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 })))
                return Bad("รูปภาพไม่ถูกต้อง", "ใช้ไฟล์ JPG หรือ PNG ขนาดไม่เกิน 3 MB");
        }
        var table = welcome ? "dbo.TDINWelcomeLayout" : "dbo.TDINBirthdayLayout";
        await using var q = new SqlCommand($"""
SET XACT_ABORT ON;
BEGIN TRANSACTION;
UPDATE dbo.TDSTCompanySetupSystemIntranet SET GreetingPhotoWidthPercent=COALESCE(@width,GreetingPhotoWidthPercent),GreetingPhotoHeightPercent=COALESCE(@height,GreetingPhotoHeightPercent) WHERE CompanyID=@co;
IF @@ROWCOUNT=0 THROW 54511,N'Intranet settings not found',1;
UPDATE {table} SET Template=@template,Orientation=@orientation,FieldsJson=@fields,BackgroundData=@image,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@co;
IF @@ROWCOUNT=0 INSERT {table}(CompanyID,Template,Orientation,FieldsJson,BackgroundData,UpdateBy) VALUES(@co,@template,@orientation,@fields,@image,@user);
COMMIT;
""", c);
        P(q, "@co", SqlDbType.BigInt, company); P(q, "@user", SqlDbType.BigInt, user);
        P(q, "@template", SqlDbType.Int, input.Template); P(q, "@orientation", SqlDbType.NVarChar, input.Orientation, 20);
        P(q, "@width", SqlDbType.Int, input.PhotoWidthPercent); P(q, "@height", SqlDbType.Int, input.PhotoHeightPercent);
        var positions = input.Positions ?? new Dictionary<string, double>();
        if (positions.Any(p => !new[] { "dataLeft", "dataTop", "photoLeft", "photoTop" }.Contains(p.Key) || !double.IsFinite(p.Value) || p.Value < 0 || p.Value > 100))
            return Bad("ตำแหน่งไม่ถูกต้อง", "ตำแหน่งต้องอยู่ระหว่าง 0 ถึง 100");
        P(q, "@fields", SqlDbType.NVarChar, JsonSerializer.Serialize(new { fields = input.Fields, positions }), -1); P(q, "@image", SqlDbType.VarBinary, image, -1);
        await q.ExecuteNonQueryAsync(token);
        return NoContent();
    }
}

public sealed record BirthdayLayoutInput(int Template, string Orientation, string[] Fields, string? BackgroundData, Dictionary<string, double>? Positions = null, int? PhotoWidthPercent = null, int? PhotoHeightPercent = null);
