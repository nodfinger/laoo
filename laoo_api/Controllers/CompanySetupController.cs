using System.Data;
using System.Security.Claims;
using LaooApi.Models;
using LaooApi.Security;
using LaooApi.Services.Assistant;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController]
[Route("api/company-setup")]
[Authorize]
public sealed class CompanySetupController : ControllerBase
{
    private readonly IConfiguration _configuration;
    private readonly PasswordService _passwordService;
    private readonly CompanySetupSecretService _secretService;
    private readonly IWebHostEnvironment _environment;

    public CompanySetupController(
        IConfiguration configuration,
        PasswordService passwordService,
        CompanySetupSecretService secretService,
        IWebHostEnvironment environment)
    {
        _configuration = configuration;
        _passwordService = passwordService;
        _secretService = secretService;
        _environment = environment;
    }

    [HttpGet("ai-chat")]
    public async Task<IActionResult> GetAiChat(CancellationToken token)
    {
        var company = AiChatSettingsStore.CompanyId(User);
        if (company is null) return Forbid();
        await using var db = CreateConnection();
        await db.OpenAsync(token);
        if (!await AiChatSettingsStore.IsEnabledAsync(db, User, token) || !await AllowedAiAsync(db, "VIEW", token)) return Forbid();
        var settings = await AiChatSettingsStore.ReadAsync(db, company.Value, null, token);
        if (settings is null) return NotFound();
        var hasImage = !string.IsNullOrEmpty(settings.ImagePath);
        settings.ImagePath = null;
        var canEdit = await AllowedAiAsync(db, "EDIT", token);
        return Ok(new { settings, hasImage, canEdit });
    }

    [HttpPut("ai-chat")]
    public async Task<IActionResult> SaveAiChat(AiChatSettings settings, CancellationToken token)
    {
        var company = AiChatSettingsStore.CompanyId(User);
        if (company is null) return Forbid();
        var texts = new[] { settings.Name, settings.Pronoun, settings.MorningText, settings.LateMorningText, settings.AfternoonText, settings.EveningText, settings.NightText };
        if (settings.FrequentCommandLimit is < 0 or > 10000 || settings.RecentCommandLimit is < 0 or > 10000 || settings.RetentionDays is <= 0 or > 3650 || string.IsNullOrWhiteSpace(settings.Name) || string.IsNullOrWhiteSpace(settings.Pronoun) ||
            settings.Name.Length > 100 || settings.Pronoun.Length > 50 || texts.Any(x => x is null || x.Length > 200) || settings.GreetingMode is not (1 or 2))
            return BadRequest(new { message = "กรุณาตรวจสอบชื่อ คำเรียก และข้อความทักทาย" });
        var raw = new[] { settings.MorningStart, settings.MorningEnd, settings.LateMorningStart, settings.LateMorningEnd,
            settings.AfternoonStart, settings.AfternoonEnd, settings.EveningStart, settings.EveningEnd, settings.NightStart, settings.NightEnd };
        var nightUnset = string.IsNullOrWhiteSpace(settings.NightStart) && string.IsNullOrWhiteSpace(settings.NightEnd);
        var times = new TimeSpan[raw.Length];
        for (var i=0; i<raw.Length; i++)
        {
            if (i >= 8 && nightUnset) continue;
            if (!TimeSpan.TryParseExact(raw[i], @"hh\:mm", System.Globalization.CultureInfo.InvariantCulture, out times[i]) || times[i] >= TimeSpan.FromDays(1))
                return BadRequest(new { message = "กรุณาระบุเวลาเป็น HH:mm" });
        }
        var occupied = new bool[1440];
        for (var i=0; i<raw.Length; i+=2)
        {
            if (i == 8 && nightUnset) continue;
            var start = (int)times[i].TotalMinutes; var end = (int)times[i+1].TotalMinutes;
            if (start == end) return BadRequest(new { message = "เวลาเริ่มและสิ้นสุดต้องต่างกัน" });
            for (var minute=start; minute!=end; minute=(minute+1)%1440)
            {
                if (occupied[minute]) return BadRequest(new { message = "ช่วงเวลาทักทายต้องไม่ทับซ้อนกัน" });
                occupied[minute] = true;
            }
        }
        await using var db = CreateConnection();
        await db.OpenAsync(token);
        if (!await AllowedAiAsync(db, "EDIT", token) || !await AiChatSettingsStore.IsEnabledAsync(db, User, token)) return Forbid();
        const string sql = """
UPDATE dbo.TDSTCompanySetUp SET AiChatName=@name,AiChatPronoun=@pronoun,AiChatGreetingMode=@mode,
AiChatMorningStart=@t0,AiChatMorningEnd=@t1,AiChatMorningText=@m0,
AiChatLateMorningStart=@t2,AiChatLateMorningEnd=@t3,AiChatLateMorningText=@m1,
AiChatAfternoonStart=@t4,AiChatAfternoonEnd=@t5,AiChatAfternoonText=@m2,
AiChatEveningStart=@t6,AiChatEveningEnd=@t7,AiChatEveningText=@m3,
AiChatNightStart=@t8,AiChatNightEnd=@t9,AiChatNightText=@m4,
AiChatShowUserImage=@userImage,AiChatShowAiImage=@aiImage,AiChatRetentionDays=COALESCE(@retention,AiChatRetentionDays),
AiFrequentCommandLimit=COALESCE(@frequent,AiFrequentCommandLimit),AiRecentCommandLimit=COALESCE(@recent,AiRecentCommandLimit)
WHERE OwnerType='C' AND CompanyID=@company AND IsActive=1
""";
        await using var cmd = new SqlCommand(sql, db);
        cmd.Parameters.Add("@name", SqlDbType.NVarChar,100).Value=settings.Name.Trim();
        cmd.Parameters.Add("@pronoun", SqlDbType.NVarChar,50).Value=settings.Pronoun.Trim();
        cmd.Parameters.Add("@mode",SqlDbType.TinyInt).Value=settings.GreetingMode;
        for (var i=0;i<times.Length;i++) cmd.Parameters.Add("@t"+i, SqlDbType.Time).Value=i >= 8 && nightUnset ? DBNull.Value : times[i];
        for (var i=0;i<5;i++) cmd.Parameters.Add("@m"+i,SqlDbType.NVarChar,200).Value=texts[i+2].Trim();
        cmd.Parameters.Add("@userImage",SqlDbType.Bit).Value=settings.ShowUserImage;
        cmd.Parameters.Add("@aiImage",SqlDbType.Bit).Value=settings.ShowAiImage;
        cmd.Parameters.Add("@retention",SqlDbType.Int).Value=(object?)settings.RetentionDays ?? DBNull.Value;
        cmd.Parameters.Add("@frequent",SqlDbType.Int).Value=(object?)settings.FrequentCommandLimit ?? DBNull.Value;
        cmd.Parameters.Add("@recent",SqlDbType.Int).Value=(object?)settings.RecentCommandLimit ?? DBNull.Value;
        cmd.Parameters.Add("@company",SqlDbType.BigInt).Value=company.Value;
        return await cmd.ExecuteNonQueryAsync(token)==1 ? NoContent() : NotFound();
    }

    [HttpPost("ai-chat/image"), RequestSizeLimit(3 * 1024 * 1024 + 65536)]
    public async Task<IActionResult> UploadAiChatImage(IFormFile file, CancellationToken token)
    {
        var company = AiChatSettingsStore.CompanyId(User);
        if (company is null) return Forbid();
        if (file is null || file.Length <= 0 || file.Length > 3*1024*1024) return BadRequest(new { message="รูปต้องมีขนาดไม่เกิน 3 MB" });
        var ext = Path.GetExtension(file.FileName).ToLowerInvariant();
        if (ext is not (".png" or ".jpg" or ".jpeg" or ".webp")) return BadRequest(new { message="รองรับ JPG, PNG, WEBP" });
        await using var input = file.OpenReadStream();
        var header = new byte[12]; var count = await input.ReadAsync(header.AsMemory(0,12), token);
        var valid = ext switch { ".png" => count>=8 && header.AsSpan(0,8).SequenceEqual(new byte[]{137,80,78,71,13,10,26,10}),
            ".webp" => count>=12 && header.AsSpan(0,4).SequenceEqual("RIFF"u8) && header.AsSpan(8,4).SequenceEqual("WEBP"u8),
            _ => count>=3 && header[0]==255 && header[1]==216 && header[2]==255 };
        if (!valid) return BadRequest(new { message="รูปภาพไม่ถูกต้อง" });
        await using var db = CreateConnection(); await db.OpenAsync(token);
        if (!await AllowedAiAsync(db,"EDIT",token) || !await AiChatSettingsStore.IsEnabledAsync(db,User,token)) return Forbid();
        var dir=Path.Combine(_environment.ContentRootPath,"uploads","ai-chat",company.Value.ToString()); Directory.CreateDirectory(dir);
        var name=Guid.NewGuid().ToString("N")+ext; var path=Path.Combine(dir,name);
        try {
            await using (var output=System.IO.File.Create(path)) await file.CopyToAsync(output,token);
            await using var cmd=new SqlCommand("UPDATE dbo.TDSTCompanySetUp SET AiChatImagePath=@path WHERE CompanyID=@company AND OwnerType='C' AND IsActive=1",db);
            cmd.Parameters.Add("@path",SqlDbType.NVarChar,1000).Value=name; cmd.Parameters.Add("@company",SqlDbType.BigInt).Value=company.Value;
            if (await cmd.ExecuteNonQueryAsync(token)!=1) { System.IO.File.Delete(path); return NotFound(); }
        } catch { if (System.IO.File.Exists(path)) System.IO.File.Delete(path); throw; }
        return NoContent();
    }

    private async Task<bool> AllowedAiAsync(SqlConnection db, string action, CancellationToken token)
    {
        await using var query = new SqlCommand("SELECT COUNT_BIG(*) FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_AI' AND IsActive=1", db);
        return Convert.ToInt64(await query.ExecuteScalarAsync(token)) > 0
            ? await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_AI", "64002", action, token)
            : await AllowedAsync(db, action, token);
    }

    [HttpGet]
    public async Task<ActionResult<CompanySetupResponse>> GetAsync(
        CancellationToken cancellationToken)
    {
        var owner = ResolveOwner();
        if (owner is null)
            return Forbid();

        await using var connection = CreateConnection();
        await connection.OpenAsync(cancellationToken);
        if (!await AllowedAsync(connection, "VIEW", cancellationToken))
            return Forbid();

        var response = await LoadOwnerSetupAsync(
            connection, owner.Value, cancellationToken);

        if (response is null)
            return NotFound(new { message = "ไม่พบข้อมูลกำหนดค่าระบบของผู้ใช้งาน" });

        return Ok(response);
    }

    [HttpPut]
    public async Task<ActionResult<CompanySetupResponse>> UpdateAsync(
        [FromBody] CompanySetupUpdateRequest request,
        [FromQuery] bool additionalOnly,
        CancellationToken cancellationToken)
    {
        var owner = ResolveOwner();
        if (owner is null)
            return Forbid();

        var validationError = ValidateRequest(request);
        if (validationError is not null)
            return BadRequest(new { message = validationError });

        var passwordCry = HashIfProvided(request.PasswordCry);
        var passwordEmpDefault = HashIfProvided(request.PasswordEmpDefault);
        var passwordDirect = HashIfProvided(request.PasswordDirect);
        var emailPasswordCenter = _secretService.Protect(request.EmailPasswordCenter);
        var actorId = GetActorIdFromToken();

        await using var connection = CreateConnection();
        await connection.OpenAsync(cancellationToken);
        if (!await AllowedAsync(connection, "EDIT", cancellationToken))
            return Forbid();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(cancellationToken);

        var hasBusinessTypeColumn = await HasBusinessTypeColumnAsync(
            connection, transaction, cancellationToken);
        var requestedBusinessType = string.IsNullOrWhiteSpace(request.BusinessTypeCode)
            ? null
            : CompanyBusinessType.Normalize(request.BusinessTypeCode);
        if (requestedBusinessType is not null
            && !CompanyBusinessType.IsSupported(requestedBusinessType))
        {
            return BadRequest(new
            {
                message = "ประเภทธุรกิจไม่ถูกต้อง",
                description = "กรุณาเลือกประเภทธุรกิจจากรายการที่ระบบกำหนด",
            });
        }

        if (owner.Value.OwnerType == "C" && requestedBusinessType is not null)
        {
            if (!hasBusinessTypeColumn)
            {
                return BadRequest(new
                {
                    message = "ยังไม่พร้อมบันทึกประเภทธุรกิจ",
                    description = "ฐานข้อมูลยังไม่ได้ติดตั้ง Schema ประเภทธุรกิจ Company กรุณาให้ผู้ดูแลรัน Migration ก่อน",
                });
            }

        }

        var businessTypeSet = hasBusinessTypeColumn
            ? "BusinessTypeCode = COALESCE(@BusinessTypeCode, BusinessTypeCode),"
            : string.Empty;

        var sql = $$"""
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
UPDATE dbo.TDSTCompanySetUp
SET
    CustomerNameTH = @CustomerNameTH,
    CustomerNameEN = @CustomerNameEN,
    AddressText = @CustomerAddressText,
    Telephone = @CustomerTelephone,
    TaxID = @CustomerTaxID,
    Name = @Name,
    TitleHeader = @TitleHeader,
    WebsiteUrl = CASE WHEN @WebsiteUrl IS NULL THEN WebsiteUrl ELSE NULLIF(@WebsiteUrl,N'') END,
    FacebookUrl = CASE WHEN @FacebookUrl IS NULL THEN FacebookUrl ELSE NULLIF(@FacebookUrl,N'') END,
    YoutubeUrl = CASE WHEN @YoutubeUrl IS NULL THEN YoutubeUrl ELSE NULLIF(@YoutubeUrl,N'') END,
    RowSTD = @RowSTD,
    RowCardSTD = @RowCardSTD,
    TimeAlert = @TimeAlert,
    ReceiveStockImmediately = @ReceiveStockImmediately,
    ReceiveStockPriceModeCode = @ReceiveStockPriceModeCode,
    OrgStructureType = @OrgStructureType,
    EmployeeNameDisplay = COALESCE(@EmployeeNameDisplay, EmployeeNameDisplay),
    {{businessTypeSet}}
    PasswordPolicyCode = @PasswordPolicyCode,
    YearFormat = @YearFormat,
    VersionID = @VersionID,
    EmailHost = @EmailHost,
    EmailPort = @EmailPort,
    EmailCenter = @EmailCenter,
    EmailAdmin = @EmailAdmin,
    EmailPasswordCenter =
        CASE WHEN @EmailPasswordCenter IS NULL THEN EmailPasswordCenter ELSE @EmailPasswordCenter END,
    SuperUserName =
        CASE WHEN @SuperUserName IS NULL THEN SuperUserName ELSE @SuperUserName END,
    PasswordCry =
        CASE WHEN @PasswordCry IS NULL THEN PasswordCry ELSE @PasswordCry END,
    PasswordEmpDefault =
        CASE WHEN @PasswordEmpDefault IS NULL THEN PasswordEmpDefault ELSE @PasswordEmpDefault END,
    PasswordDirect =
        CASE WHEN @PasswordDirect IS NULL THEN PasswordDirect ELSE @PasswordDirect END,
    UpdateDate = SYSUTCDATETIME(),
    UpdateBy = @ActorID
WHERE OwnerType = @OwnerType
  AND (
        (@OwnerType = 'L' AND PartnerID IS NULL AND CompanyID IS NULL)
        OR (@OwnerType = 'P' AND PartnerID = @PartnerID AND CompanyID IS NULL)
        OR (@OwnerType = 'C' AND CompanyID = @CompanyID)
       );
""";

        await using var command = new SqlCommand(sql, connection, transaction);
        Add(command, "@CustomerNameTH", SqlDbType.NVarChar, NullIfBlank(request.CustomerNameTh), 200);
        Add(command, "@CustomerNameEN", SqlDbType.NVarChar, NullIfBlank(request.CustomerNameEn), 200);
        Add(command, "@CustomerAddressText", SqlDbType.NVarChar, NullIfBlank(request.AddressText), 1000);
        Add(command, "@CustomerTelephone", SqlDbType.NVarChar, NullIfBlank(request.Telephone), 50);
        Add(command, "@CustomerTaxID", SqlDbType.NVarChar, NullIfBlank(request.TaxID), 20);
        Add(command, "@Name", SqlDbType.NVarChar, request.Name.Trim(), 200);
        Add(command, "@TitleHeader", SqlDbType.NVarChar, request.TitleHeader.Trim(), 300);
        Add(command, "@WebsiteUrl", SqlDbType.NVarChar, request.WebsiteUrl?.Trim(), 500);
        Add(command, "@FacebookUrl", SqlDbType.NVarChar, request.FacebookUrl?.Trim(), 500);
        Add(command, "@YoutubeUrl", SqlDbType.NVarChar, request.YoutubeUrl?.Trim(), 500);
        Add(command, "@RowSTD", SqlDbType.Int, request.RowSTD);
        Add(command, "@RowCardSTD", SqlDbType.Int, request.RowCardSTD);
        Add(command, "@TimeAlert", SqlDbType.Int, request.TimeAlert);
        Add(command, "@ReceiveStockImmediately", SqlDbType.Bit, request.ReceiveStockImmediately);
        Add(command, "@ReceiveStockPriceModeCode", SqlDbType.NVarChar, request.ReceiveStockPriceModeCode.Trim().ToUpperInvariant(), 20);
        Add(command, "@OrgStructureType", SqlDbType.Int, request.OrgStructureType);
        Add(command, "@EmployeeNameDisplay", SqlDbType.VarChar, request.EmployeeNameDisplay?.Trim().ToUpperInvariant(), 10);
        Add(command, "@BusinessTypeCode", SqlDbType.NVarChar, requestedBusinessType, 20);
        Add(command, "@PasswordPolicyCode", SqlDbType.TinyInt, PasswordService.NormalizePolicyCode(request.PasswordPolicyCode));
        Add(command, "@YearFormat", SqlDbType.NVarChar, NullIfBlank(request.YearFormat), 10);
        Add(command, "@VersionID", SqlDbType.NVarChar, NullIfBlank(request.VersionID), 50);
        Add(command, "@EmailHost", SqlDbType.NVarChar, NullIfBlank(request.EmailHost), 255);
        Add(command, "@EmailPort", SqlDbType.Int, request.EmailPort);
        Add(command, "@EmailCenter", SqlDbType.NVarChar, NullIfBlank(request.EmailCenter), 320);
        Add(command, "@EmailAdmin", SqlDbType.NVarChar, NullIfBlank(request.EmailAdmin), 320);
        Add(command, "@EmailPasswordCenter", SqlDbType.NVarChar, emailPasswordCenter, 1000);
        Add(command, "@SuperUserName", SqlDbType.NVarChar, NullIfBlank(request.SuperUserName), 200);
        Add(command, "@PasswordCry", SqlDbType.NVarChar, passwordCry, 500);
        Add(command, "@PasswordEmpDefault", SqlDbType.NVarChar, passwordEmpDefault, 500);
        Add(command, "@PasswordDirect", SqlDbType.NVarChar, passwordDirect, 500);
        Add(command, "@ActorID", SqlDbType.BigInt, actorId);
        Add(command, "@OwnerType", SqlDbType.Char, owner.Value.OwnerType, 1);
        Add(command, "@PartnerID", SqlDbType.BigInt, owner.Value.PartnerID);
        Add(command, "@CompanyID", SqlDbType.BigInt, owner.Value.CompanyID);

        var affected = await command.ExecuteNonQueryAsync(cancellationToken);
        if (additionalOnly)
        await using (var runItem = new SqlCommand("""
IF EXISTS (
    SELECT 1
    FROM dbo.TDSTCompanySetupSystem
    WHERE ProjectID=@ProjectID
      AND OwnerType=@OwnerType
      AND ISNULL(PartnerID,0)=ISNULL(@PartnerID,0)
      AND ISNULL(CompanyID,0)=ISNULL(@CompanyID,0)
)
    UPDATE dbo.TDSTCompanySetupSystem
    SET RunItem=@RunItem,
        MarkItem=@MarkItem,
        ItemDigit=@ItemDigit,
        RunCus=@RunCus,
        MarkCus=@MarkCus,
        CustomerDigit=@CustomerDigit,
        IsActive=1,
        UpdateDate=SYSUTCDATETIME()
    WHERE ProjectID=@ProjectID
      AND OwnerType=@OwnerType
      AND ISNULL(PartnerID,0)=ISNULL(@PartnerID,0)
      AND ISNULL(CompanyID,0)=ISNULL(@CompanyID,0);
ELSE
    INSERT dbo.TDSTCompanySetupSystem
        (ProjectID,OwnerType,PartnerID,CompanyID,RunItem,MarkItem,ItemDigit,RunCus,MarkCus,CustomerDigit,IsActive,CreateDate)
    VALUES
        (@ProjectID,@OwnerType,@PartnerID,@CompanyID,@RunItem,@MarkItem,@ItemDigit,@RunCus,@MarkCus,@CustomerDigit,1,SYSUTCDATETIME());
""", connection, transaction))
        {
            Add(runItem, "@ProjectID", SqlDbType.BigInt, owner.Value.ProjectID);
            Add(runItem, "@OwnerType", SqlDbType.Char, owner.Value.OwnerType, 1);
            Add(runItem, "@PartnerID", SqlDbType.BigInt, owner.Value.PartnerID);
            Add(runItem, "@CompanyID", SqlDbType.BigInt, owner.Value.CompanyID);
            Add(runItem, "@RunItem", SqlDbType.NVarChar, NullIfBlank(request.RunItem), 10);
            Add(runItem, "@MarkItem", SqlDbType.NVarChar, NullIfBlank(request.MarkItem), 20);
            Add(runItem, "@ItemDigit", SqlDbType.Int, request.ItemDigit);
            Add(runItem, "@RunCus", SqlDbType.NVarChar, NullIfBlank(request.RunCus), 10);
            Add(runItem, "@MarkCus", SqlDbType.NVarChar, NullIfBlank(request.MarkCus), 20);
            Add(runItem, "@CustomerDigit", SqlDbType.Int, request.CustomerDigit);
            await runItem.ExecuteNonQueryAsync(cancellationToken);
        }
        if (affected == 0)
            return NotFound(new { message = "ไม่พบ Setup ของเจ้าของที่ Login อยู่" });

        await transaction.CommitAsync(cancellationToken);

        var response = await LoadOwnerSetupAsync(
            connection, owner.Value, cancellationToken);

        if (response is null)
            return NotFound(new { message = "ไม่พบข้อมูลหลังบันทึก ItemDigit" });

        if (additionalOnly && response.ItemDigit != request.ItemDigit)
            return StatusCode(StatusCodes.Status500InternalServerError, new
            {
                message = "บันทึก ItemDigit ไม่สำเร็จ",
                description = $"ค่าที่ส่งคือ {request.ItemDigit} แต่ค่าที่อ่านกลับจากฐานข้อมูลคือ {response.ItemDigit}"
            });

        if (additionalOnly && (response.CustomerDigit != request.CustomerDigit ||
            !string.Equals(response.RunCus, request.RunCus, StringComparison.OrdinalIgnoreCase)))
            return StatusCode(StatusCodes.Status500InternalServerError, new
            {
                message = "บันทึกการตั้งค่ารหัสลูกค้าไม่สำเร็จ",
                description = $"ค่าที่ส่ง RunCus={request.RunCus}, CustomerDigit={request.CustomerDigit} " +
                              $"แต่ค่าที่อ่านกลับ RunCus={response.RunCus}, CustomerDigit={response.CustomerDigit}"
            });

        return Ok(response);
    }

    [HttpGet("actions")]
    public async Task<ActionResult<object>> Actions(CancellationToken cancellationToken)
    {
        await using var connection = CreateConnection();
        await connection.OpenAsync(cancellationToken);
        return Ok(new { view = await AllowedAsync(connection, "VIEW", cancellationToken), edit = await AllowedAsync(connection, "EDIT", cancellationToken) });
    }

    [HttpGet("logo")]
    public async Task<IActionResult> GetLogo(CancellationToken token)
    {
        var company = AiChatSettingsStore.CompanyId(User);
        if (company is null) return Forbid();
        await using var db = CreateConnection();
        await db.OpenAsync(token);
        await using var cmd = new SqlCommand("SELECT ImageData,ContentType FROM dbo.TDSTCompanyLogo WHERE CompanyID=@company", db);
        cmd.Parameters.Add("@company", SqlDbType.BigInt).Value = company.Value;
        await using var reader = await cmd.ExecuteReaderAsync(token);
        if (!await reader.ReadAsync(token)) return Ok(new { image = (string?)null });
        return Ok(new { image = Convert.ToBase64String((byte[])reader.GetValue(0)), contentType = reader.GetString(1) });
    }

    [HttpPost("logo"), RequestSizeLimit(3 * 1024 * 1024 + 65536)]
    public async Task<IActionResult> UploadLogo(IFormFile? file, CancellationToken token)
    {
        var company = AiChatSettingsStore.CompanyId(User);
        if (company is null) return Forbid();
        if (file is null || file.Length <= 0 || file.Length > 3 * 1024 * 1024)
            return BadRequest(new { message = "กรุณาเลือกรูปโลโก้ขนาดไม่เกิน 3 MB" });
        await using var db = CreateConnection();
        await db.OpenAsync(token);
        if (!await AllowedAsync(db, "EDIT", token)) return Forbid();
        await using var data = new MemoryStream();
        await file.CopyToAsync(data, token);
        var bytes = data.ToArray();
        var jpeg = bytes.Length >= 3 && bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff;
        var png = bytes.Length >= 8 && bytes.AsSpan(0, 8).SequenceEqual(new byte[] {137,80,78,71,13,10,26,10});
        if (!jpeg && !png) return BadRequest(new { message = "รองรับโลโก้รูป JPG หรือ PNG เท่านั้น" });
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var cmd = new SqlCommand("UPDATE dbo.TDSTCompanyLogo SET ImageData=@image,ContentType=@type,UpdatedBy=@user,UpdatedAt=SYSUTCDATETIME() WHERE CompanyID=@company; IF @@ROWCOUNT=0 INSERT dbo.TDSTCompanyLogo(CompanyID,ImageData,ContentType,UpdatedBy) VALUES(@company,@image,@type,@user)", db, tx);
        cmd.Parameters.Add("@company", SqlDbType.BigInt).Value = company.Value;
        cmd.Parameters.Add("@user", SqlDbType.BigInt).Value = (object?)GetActorIdFromToken() ?? DBNull.Value;
        cmd.Parameters.Add("@image", SqlDbType.VarBinary, -1).Value = bytes;
        cmd.Parameters.Add("@type", SqlDbType.NVarChar, 50).Value = jpeg ? "image/jpeg" : "image/png";
        await cmd.ExecuteNonQueryAsync(token);
        await tx.CommitAsync(token);
        return Ok(new { saved = true });
    }

    [HttpPost("member-cover"), RequestSizeLimit(1024 * 1024 + 65536)]
    public async Task<ActionResult<object>> UploadMemberCover(
        IFormFile file,
        CancellationToken cancellationToken)
    {
        var owner = ResolveOwner();
        if (owner is null || owner.Value.OwnerType != "C" || owner.Value.CompanyID is null)
            return Forbid();
        if (file is null || file.Length <= 0)
            return BadRequest(new { message = "กรุณาเลือกไฟล์รูปปกสมาชิก" });
        if (file.Length > 1024 * 1024)
            return BadRequest(new { message = "รูปปกสมาชิกต้องมีขนาดไม่เกิน 1 MB หลังลดขนาด" });
        var extension = Path.GetExtension(file.FileName).ToLowerInvariant();
        if (extension is not ".jpg" and not ".jpeg" and not ".png" and not ".webp")
            return BadRequest(new { message = "รองรับเฉพาะรูป JPG, PNG และ WEBP" });
        await using var source = file.OpenReadStream();
        var header = new byte[12];
        var read = await source.ReadAsync(header.AsMemory(0, header.Length), cancellationToken);
        var jpeg = read >= 3 && header[0] == 0xff && header[1] == 0xd8 && header[2] == 0xff;
        var png = read >= 8 && header.AsSpan(0, 8).SequenceEqual(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 });
        var webp = read >= 12 && header.AsSpan(0, 4).SequenceEqual("RIFF"u8) && header.AsSpan(8, 4).SequenceEqual("WEBP"u8);
        if (!jpeg && !png && !webp)
            return BadRequest(new { message = "เนื้อหาไฟล์รูปไม่ถูกต้อง" });
        if ((jpeg && extension is not ".jpg" and not ".jpeg") || (png && extension != ".png") || (webp && extension != ".webp"))
            return BadRequest(new { message = "นามสกุลไฟล์ไม่ตรงกับชนิดรูปภาพ" });

        await using var connection = CreateConnection();
        await connection.OpenAsync(cancellationToken);
        if (!await AllowedAsync(connection, "EDIT", cancellationToken)) return Forbid();
        if (!await HasMemberCoverColumnsAsync(connection, cancellationToken))
            return BadRequest(new { message = "ฐานข้อมูลยังไม่พร้อมเก็บรูปปกสมาชิก กรุณารัน Migration ของ LAOO_PROVIDER" });
        const string oldSql = "SELECT MemberCoverImagePath FROM dbo.TDSTCompanySetUp WHERE OwnerType='C' AND CompanyID=@CompanyID";
        await using var oldCommand = new SqlCommand(oldSql, connection);
        Add(oldCommand, "@CompanyID", SqlDbType.BigInt, owner.Value.CompanyID);
        var oldPath = Convert.ToString(await oldCommand.ExecuteScalarAsync(cancellationToken));

        var root = _environment.WebRootPath ?? Path.Combine(_environment.ContentRootPath, "wwwroot");
        var relativeFolder = Path.Combine("uploads", "provider", "companies", owner.Value.CompanyID.Value.ToString(), "cover");
        var folder = Path.Combine(root, relativeFolder);
        Directory.CreateDirectory(folder);
        var storedName = $"{Guid.NewGuid():N}{extension}";
        var absolutePath = Path.Combine(folder, storedName);
        await using (var output = System.IO.File.Create(absolutePath))
            await file.CopyToAsync(output, cancellationToken);
        var relativePath = (relativeFolder + "/" + storedName).Replace((char)92, '/');
        try
        {
            const string updateSql = """
UPDATE dbo.TDSTCompanySetUp
SET MemberCoverImagePath=@Path,MemberCoverMimeType=@Mime,MemberCoverSizeBytes=@Size,
    UpdateBy=@UserID,UpdateDate=SYSUTCDATETIME()
WHERE OwnerType='C' AND CompanyID=@CompanyID
""";
            await using var update = new SqlCommand(updateSql, connection);
            Add(update, "@Path", SqlDbType.NVarChar, relativePath, 1000);
            Add(update, "@Mime", SqlDbType.NVarChar, jpeg ? "image/jpeg" : png ? "image/png" : "image/webp", 100);
            Add(update, "@Size", SqlDbType.BigInt, file.Length);
            Add(update, "@UserID", SqlDbType.BigInt, GetActorIdFromToken());
            Add(update, "@CompanyID", SqlDbType.BigInt, owner.Value.CompanyID);
            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                System.IO.File.Delete(absolutePath);
                return NotFound();
            }
        }
        catch
        {
            if (System.IO.File.Exists(absolutePath)) System.IO.File.Delete(absolutePath);
            throw;
        }
        DeleteStoredFile(root, oldPath);
        return Ok(new { memberCoverImagePath = relativePath, sizeBytes = file.Length });
    }

    [HttpGet("run-item-options")]
    public async Task<ActionResult<List<CompanySetupOption>>> RunItemOptions(
        [FromQuery] string? groupCode,
        CancellationToken cancellationToken)
    {
        await using var connection = CreateConnection();
        await connection.OpenAsync(cancellationToken);
        if (!await AllowedAsync(connection, "VIEW", cancellationToken)) return Forbid();
        const string sql = "SELECT Code,MAX(Name) AS Name FROM dbo.TDSTMasterCont WHERE GroupCode=@GroupCode GROUP BY Code ORDER BY MIN(Seq),Code";
        await using var command = new SqlCommand(sql, connection);
        Add(command, "@GroupCode", SqlDbType.NVarChar,
            string.IsNullOrWhiteSpace(groupCode)
                ? MasterConstCodes.ItemCodeGeneration
                : groupCode.Trim(),
            10);
        var result = new List<CompanySetupOption>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            result.Add(new CompanySetupOption(reader.GetString(0), reader.GetString(1)));
        return Ok(result);
    }

    [HttpGet("business-type-options")]
    public async Task<ActionResult<List<CompanySetupOption>>> BusinessTypeOptions(
        CancellationToken cancellationToken)
    {
        await using var connection = CreateConnection();
        await connection.OpenAsync(cancellationToken);
        if (!await AllowedAsync(connection, "VIEW", cancellationToken)) return Forbid();

        const string sql = """
            SELECT Code, Name
            FROM dbo.TDSTMasterCont
            WHERE GroupCode = N'012'
            ORDER BY Seq, Code;
            """;
        await using var command = new SqlCommand(sql, connection);
        var result = new List<CompanySetupOption>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            result.Add(new CompanySetupOption(reader.GetString(0), reader.GetString(1)));
        return Ok(result);
    }

    private async Task<bool> AllowedAsync(SqlConnection connection, string action, CancellationToken token)
    {
        var userType = User.FindFirstValue("user_type") ?? string.Empty;
        var isPartner = userType.Equals("PARTNER_USER", StringComparison.OrdinalIgnoreCase);
        var isLaoo = userType.Equals("LAOO_SUPPORT", StringComparison.OrdinalIgnoreCase);
        if (!isPartner && !isLaoo)
            return await CompanyProjectPermission.IsAllowedAsync(connection, User, "05001", action, token);
        if (!long.TryParse(User.FindFirstValue("project_id"), out var projectId)) return false;
        const string menuCode = "COMPANY_SETUP";
        var sql = isPartner ? """
            SELECT CASE WHEN EXISTS(SELECT 1 FROM dbo.TDADPartnerUser U WHERE U.PartnerID=@partner AND U.NormalizedUsername=@username AND U.IsPartnerAdmin=1 AND U.IsActive=1)
              OR EXISTS(SELECT 1 FROM dbo.TDADPartnerUser U INNER JOIN dbo.TDADPartnerUserPermission UP ON UP.PartnerUserID=U.PartnerUserID INNER JOIN dbo.TDADPermission P ON P.PermissionID=UP.PermissionID AND P.ProjectID=UP.ProjectID WHERE U.PartnerID=@partner AND U.NormalizedUsername=@username AND U.IsActive=1 AND UP.ProjectID=@project AND UP.IsAllowed=1 AND UP.IsActive=1 AND P.IsActive=1 AND P.ScreenCode=@menu AND P.ActionCode=@action)
              OR EXISTS(SELECT 1 FROM dbo.TDADPartnerUser U INNER JOIN dbo.TDADPartnerUserEmployee PUE ON PUE.PartnerUserID=U.PartnerUserID INNER JOIN dbo.TDADEmployeeRoleGroup ERG ON ERG.EmployeeID=PUE.EmployeeID INNER JOIN dbo.TDADRoleGroup RG ON RG.RoleGroupID=ERG.RoleGroupID AND RG.ScopeType='P' AND RG.PartnerID=U.PartnerID AND RG.ProjectID=@project INNER JOIN dbo.TDADRoleGroupPermission RP ON RP.RoleGroupID=RG.RoleGroupID AND RP.ProjectID=@project AND RP.MenuCode=@menu AND RP.ActionCode=@action AND RP.IsAllowed=1 WHERE U.PartnerID=@partner AND U.NormalizedUsername=@username AND U.IsActive=1 AND ERG.IsActive=1 AND ERG.EffectiveFrom<=CONVERT(date,SYSUTCDATETIME()) AND (ERG.EffectiveTo IS NULL OR ERG.EffectiveTo>=CONVERT(date,SYSUTCDATETIME()))) THEN 1 ELSE 0 END
            """ : isLaoo ? """
            SELECT CASE WHEN EXISTS(SELECT 1 FROM dbo.TDADLaooUserPermission UP INNER JOIN dbo.TDADPermission P ON P.PermissionID=UP.PermissionID AND P.ProjectID=UP.ProjectID WHERE UP.LaooUserID=@user AND UP.ProjectID=@project AND UP.IsAllowed=1 AND UP.IsActive=1 AND P.IsActive=1 AND P.ScreenCode=@menu AND P.ActionCode=@action) THEN 1 ELSE 0 END
            """ : """
            SELECT CASE WHEN EXISTS(SELECT 1 FROM dbo.TDADUser U WHERE U.UserID=@user AND U.IsActive=1 AND U.IsCompanyAdmin=1)
              OR EXISTS(SELECT 1 FROM dbo.TDADUserPermission UP INNER JOIN dbo.TDADPermission P ON P.PermissionID=UP.PermissionID AND P.ProjectID=UP.ProjectID WHERE UP.UserID=@user AND UP.ProjectID=@project AND UP.IsAllowed=1 AND UP.IsActive=1 AND P.IsActive=1 AND P.ScreenCode=@menu AND P.ActionCode=@action)
              OR EXISTS(SELECT 1 FROM dbo.TDADUser U INNER JOIN dbo.TDADUserEmployee UE ON UE.UserID=U.UserID INNER JOIN dbo.TDADEmployeeRoleGroup ERG ON ERG.EmployeeID=UE.EmployeeID INNER JOIN dbo.TDADRoleGroup RG ON RG.RoleGroupID=ERG.RoleGroupID AND RG.ScopeType='C' AND RG.CompanyID=U.CompanyID AND RG.ProjectID=@project INNER JOIN dbo.TDADRoleGroupPermission RP ON RP.RoleGroupID=RG.RoleGroupID AND RP.ProjectID=@project AND RP.MenuCode=@menu AND RP.ActionCode=@action AND RP.IsAllowed=1 WHERE U.UserID=@user AND U.IsActive=1 AND ERG.IsActive=1 AND ERG.EffectiveFrom<=CONVERT(date,SYSUTCDATETIME()) AND (ERG.EffectiveTo IS NULL OR ERG.EffectiveTo>=CONVERT(date,SYSUTCDATETIME()))) THEN 1 ELSE 0 END
            """;
        await using var command = new SqlCommand(sql, connection);
        Add(command, "@project", SqlDbType.BigInt, projectId); Add(command, "@menu", SqlDbType.NVarChar, menuCode, 20); Add(command, "@action", SqlDbType.NVarChar, action, 50);
        if (isPartner) { Add(command, "@partner", SqlDbType.BigInt, GetLongClaim("partner_id")); Add(command, "@username", SqlDbType.NVarChar, (User.Identity?.Name ?? User.FindFirstValue("unique_name") ?? string.Empty).Trim().ToUpperInvariant(), 100); }
        else Add(command, "@user", SqlDbType.BigInt, GetLongClaim(isLaoo ? "laoo_user_id" : "user_id"));
        return Convert.ToBoolean(await command.ExecuteScalarAsync(token));
    }

    private OwnerScope? ResolveOwner()
    {
        // A selected company is the most specific runtime context, including
        // when a LAOO support user is working on behalf of that company.
        var companyId = GetLongClaim("company_id");
        var projectId = GetLongClaim("project_id");
        if (projectId is null)
            return null;

        if (companyId is not null)
            return new OwnerScope(projectId.Value, "C", null, companyId);

        var partnerId = GetLongClaim("partner_id");
        if (partnerId is not null)
            return new OwnerScope(projectId.Value, "P", partnerId, null);

        var loginMode = User.FindFirstValue("login_mode");

        // LAOO account owns the single LAOO setup.
        if (string.Equals(loginMode, "LAOO", StringComparison.OrdinalIgnoreCase))
            return new OwnerScope(projectId.Value, "L", null, null);

        return null;
    }

    private async Task<CompanySetupResponse?> LoadOwnerSetupAsync(
        SqlConnection connection,
        OwnerScope owner,
        CancellationToken cancellationToken)
    {
        var hasBusinessTypeColumn = await HasBusinessTypeColumnAsync(
            connection, transaction: null, cancellationToken);
        var businessTypeProjection = hasBusinessTypeColumn
            ? "S.BusinessTypeCode"
            : "N'COMPANY'";
        var hasMemberCoverColumns = await HasMemberCoverColumnsAsync(connection, cancellationToken);
        var memberCoverProjection = hasMemberCoverColumns
            ? "S.MemberCoverImagePath,S.MemberCoverMimeType,S.MemberCoverSizeBytes"
            : "CAST(NULL AS nvarchar(1000)) AS MemberCoverImagePath,CAST(NULL AS nvarchar(100)) AS MemberCoverMimeType,CAST(NULL AS bigint) AS MemberCoverSizeBytes";
        var sql = $$"""
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SELECT
    S.PKValue,
    S.OwnerType,
    S.PartnerID,
    P.PartnerNameTH AS PartnerNameTh,
    P.AddressText AS PartnerAddress,
    P.Telephone AS PartnerTelephone,
    P.Email AS PartnerEmail,
    S.CompanyID,
    CASE
        WHEN S.OwnerType = 'L' THEN N'LAOO'
        WHEN S.OwnerType = 'P' THEN COALESCE(P.PartnerCode, S.CompanyCode)
        ELSE S.CompanyCode
    END AS OwnerCode,
    CASE
        WHEN S.OwnerType = 'L' THEN N'Laoo Solutions'
        WHEN S.OwnerType = 'P' THEN COALESCE(P.PartnerCode, S.CompanyCode)
        ELSE COALESCE(NULLIF(S.CustomerNameTH, N''), S.CompanyCode)
    END AS OwnerName,
    S.CustomerNameTH AS CustomerNameTh,
    S.CustomerNameEN AS CustomerNameEn,
    S.AddressText AS AddressText,
    S.Telephone AS Telephone,
    S.TaxID AS TaxID,
    CAST(NULL AS nvarchar(320)) AS CustomerEmail,
    {{memberCoverProjection}},
    S.Name,
    S.TitleHeader,
    S.WebsiteUrl,
    S.FacebookUrl,
    S.YoutubeUrl,
    (SELECT TOP 1 RunItem
       FROM dbo.TDSTCompanySetupSystem AS SS
      WHERE SS.ProjectID = @ProjectID
        AND SS.OwnerType = S.OwnerType
        AND ISNULL(SS.PartnerID,0)=ISNULL(@PartnerID,0)
        AND ISNULL(SS.CompanyID,0)=ISNULL(@CompanyID,0)
        AND SS.IsActive=1
    ORDER BY ISNULL(SS.UpdateDate, SS.CreateDate) DESC, SS.PKValue DESC) AS RunItem,
    (SELECT TOP 1 MarkItem
       FROM dbo.TDSTCompanySetupSystem AS SS
      WHERE SS.ProjectID = @ProjectID
        AND SS.OwnerType = S.OwnerType
        AND ISNULL(SS.PartnerID,0)=ISNULL(@PartnerID,0)
        AND ISNULL(SS.CompanyID,0)=ISNULL(@CompanyID,0)
        AND SS.IsActive=1
      ORDER BY ISNULL(SS.UpdateDate, SS.CreateDate) DESC, SS.PKValue DESC) AS MarkItem,
    (SELECT TOP 1 ItemDigit
       FROM dbo.TDSTCompanySetupSystem AS SS
      WHERE SS.ProjectID = @ProjectID
        AND SS.OwnerType = S.OwnerType
        AND ISNULL(SS.PartnerID,0)=ISNULL(@PartnerID,0)
        AND ISNULL(SS.CompanyID,0)=ISNULL(@CompanyID,0)
        AND SS.IsActive=1
      ORDER BY ISNULL(SS.UpdateDate, SS.CreateDate) DESC, SS.PKValue DESC) AS ItemDigit,
    (SELECT TOP 1 RunCus
       FROM dbo.TDSTCompanySetupSystem AS SS
      WHERE SS.ProjectID = @ProjectID
        AND SS.OwnerType = S.OwnerType
        AND ISNULL(SS.PartnerID,0)=ISNULL(@PartnerID,0)
        AND ISNULL(SS.CompanyID,0)=ISNULL(@CompanyID,0)
        AND SS.IsActive=1
    ORDER BY ISNULL(SS.UpdateDate, SS.CreateDate) DESC, SS.PKValue DESC) AS RunCus,
    (SELECT TOP 1 MarkCus
       FROM dbo.TDSTCompanySetupSystem AS SS
      WHERE SS.ProjectID = @ProjectID
        AND SS.OwnerType = S.OwnerType
        AND ISNULL(SS.PartnerID,0)=ISNULL(@PartnerID,0)
        AND ISNULL(SS.CompanyID,0)=ISNULL(@CompanyID,0)
        AND SS.IsActive=1
      ORDER BY ISNULL(SS.UpdateDate, SS.CreateDate) DESC, SS.PKValue DESC) AS MarkCus,
    (SELECT TOP 1 CustomerDigit
       FROM dbo.TDSTCompanySetupSystem AS SS
      WHERE SS.ProjectID = @ProjectID
        AND SS.OwnerType = S.OwnerType
        AND ISNULL(SS.PartnerID,0)=ISNULL(@PartnerID,0)
        AND ISNULL(SS.CompanyID,0)=ISNULL(@CompanyID,0)
        AND SS.IsActive=1
      ORDER BY ISNULL(SS.UpdateDate, SS.CreateDate) DESC, SS.PKValue DESC) AS CustomerDigit,
    S.RowSTD,
    S.RowCardSTD,
    S.TimeAlert,
    S.ReceiveStockImmediately,
    COALESCE(S.ReceiveStockPriceModeCode,N'CUSTOM') AS ReceiveStockPriceModeCode,
    S.OrgStructureType,
    S.EmployeeNameDisplay,
    {{businessTypeProjection}} AS BusinessTypeCode,
    CAST(COALESCE(S.PasswordPolicyCode, 3) AS tinyint) AS PasswordPolicyCode,
    S.YearFormat,
    S.VersionID,
    S.EmailHost,
    S.EmailPort,
    S.EmailCenter,
    S.EmailAdmin,
    S.IsActive,
    S.CreateDate,
    S.CreateBy,
    S.UpdateDate,
    S.UpdateBy,
    CAST(CASE WHEN NULLIF(LTRIM(RTRIM(S.SuperUserName)), N'') IS NULL THEN 0 ELSE 1 END AS bit) AS HasSuperUser,
    CAST(CASE WHEN NULLIF(LTRIM(RTRIM(S.PasswordCry)), N'') IS NULL THEN 0 ELSE 1 END AS bit) AS HasPasswordCry,
    CAST(CASE WHEN NULLIF(LTRIM(RTRIM(S.EmailPasswordCenter)), N'') IS NULL THEN 0 ELSE 1 END AS bit) AS HasEmailPasswordCenter,
    CAST(CASE WHEN NULLIF(LTRIM(RTRIM(S.PasswordEmpDefault)), N'') IS NULL THEN 0 ELSE 1 END AS bit) AS HasPasswordEmpDefault,
    CAST(CASE WHEN NULLIF(LTRIM(RTRIM(S.PasswordDirect)), N'') IS NULL THEN 0 ELSE 1 END AS bit) AS HasPasswordDirect
FROM dbo.TDSTCompanySetUp AS S
LEFT JOIN dbo.TDADPartner AS P
    ON P.PartnerID = S.PartnerID
WHERE S.OwnerType = @OwnerType
  AND (
        (@OwnerType = 'L' AND S.PartnerID IS NULL AND S.CompanyID IS NULL)
        OR (@OwnerType = 'P' AND S.PartnerID = @PartnerID AND S.CompanyID IS NULL)
        OR (@OwnerType = 'C' AND S.CompanyID = @CompanyID)
      );
""";

        await using var command = new SqlCommand(sql, connection);
        Add(command, "@OwnerType", SqlDbType.Char, owner.OwnerType, 1);
        Add(command, "@PartnerID", SqlDbType.BigInt, owner.PartnerID);
        Add(command, "@CompanyID", SqlDbType.BigInt, owner.CompanyID);
        Add(command, "@ProjectID", SqlDbType.BigInt, owner.ProjectID);

        // Finish the lock lookup before opening the setup reader. The connection
        // must also work when MultipleActiveResultSets is disabled.
        var isBusinessTypeLocked = false;

        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            return null;

        long? NLong(string name)
        {
            var i = reader.GetOrdinal(name);
            return reader.IsDBNull(i) ? null : reader.GetInt64(i);
        }

        int? NInt(string name)
        {
            var i = reader.GetOrdinal(name);
            return reader.IsDBNull(i) ? null : reader.GetInt32(i);
        }

        string? NString(string name)
        {
            var i = reader.GetOrdinal(name);
            return reader.IsDBNull(i) ? null : reader.GetString(i);
        }

        DateTime? NDate(string name)
        {
            var i = reader.GetOrdinal(name);
            return reader.IsDBNull(i) ? null : reader.GetDateTime(i);
        }

        var businessTypeCode = CompanyBusinessType.Normalize(NString("BusinessTypeCode"));
        return new CompanySetupResponse(
            NLong("PKValue"),
            reader.GetString(reader.GetOrdinal("OwnerType")),
            NLong("PartnerID"),
            NString("PartnerNameTh"),
            NString("PartnerAddress"),
            NString("PartnerTelephone"),
            NString("PartnerEmail"),
            NLong("CompanyID"),
            reader.GetString(reader.GetOrdinal("OwnerCode")),
            reader.GetString(reader.GetOrdinal("OwnerName")),
            NString("CustomerNameTh"),
            NString("CustomerNameEn"),
            NString("AddressText"),
            NString("Telephone"),
            NString("TaxID"),
            NString("CustomerEmail"),
            NString("MemberCoverImagePath"),
            NString("MemberCoverMimeType"),
            NLong("MemberCoverSizeBytes"),
            reader.GetString(reader.GetOrdinal("Name")),
            reader.GetString(reader.GetOrdinal("TitleHeader")),
            NString("RunItem"),
            NString("MarkItem"),
            reader.IsDBNull(reader.GetOrdinal("ItemDigit"))
                ? 3
                : Convert.ToInt32(reader.GetValue(reader.GetOrdinal("ItemDigit"))),
            NString("RunCus"),
            NString("MarkCus"),
            reader.IsDBNull(reader.GetOrdinal("CustomerDigit"))
                ? 5
                : Convert.ToInt32(reader.GetValue(reader.GetOrdinal("CustomerDigit"))),
            reader.GetInt32(reader.GetOrdinal("RowSTD")),
            reader.GetInt32(reader.GetOrdinal("RowCardSTD")),
            reader.GetInt32(reader.GetOrdinal("TimeAlert")),
            reader.GetBoolean(reader.GetOrdinal("ReceiveStockImmediately")),
            reader.GetString(reader.GetOrdinal("ReceiveStockPriceModeCode")),
            reader.GetInt32(reader.GetOrdinal("OrgStructureType")),
            businessTypeCode,
            CompanyBusinessType.RequesterMode(businessTypeCode),
            CompanyBusinessType.RequesterCaption(businessTypeCode),
            isBusinessTypeLocked,
            reader.GetByte(reader.GetOrdinal("PasswordPolicyCode")),
            NString("YearFormat"),
            NString("VersionID"),
            NString("EmailHost"),
            NInt("EmailPort"),
            NString("EmailCenter"),
            NString("EmailAdmin"),
            reader.GetBoolean(reader.GetOrdinal("IsActive")),
            NDate("CreateDate"),
            NLong("CreateBy"),
            NDate("UpdateDate"),
            NLong("UpdateBy"),
            reader.GetBoolean(reader.GetOrdinal("HasSuperUser")),
            reader.GetBoolean(reader.GetOrdinal("HasPasswordCry")),
            reader.GetBoolean(reader.GetOrdinal("HasEmailPasswordCenter")),
            reader.GetBoolean(reader.GetOrdinal("HasPasswordEmpDefault")),
            reader.GetBoolean(reader.GetOrdinal("HasPasswordDirect")),
            reader.GetString(reader.GetOrdinal("EmployeeNameDisplay")),
            NString("WebsiteUrl"), NString("FacebookUrl"), NString("YoutubeUrl"));
    }

    private static async Task<bool> HasBusinessTypeColumnAsync(
        SqlConnection connection,
        SqlTransaction? transaction,
        CancellationToken cancellationToken)
    {
        const string sql = """
            SELECT CASE WHEN COL_LENGTH(N'dbo.TDSTCompanySetUp', N'BusinessTypeCode') IS NULL
                THEN CAST(0 AS bit) ELSE CAST(1 AS bit) END;
            """;
        await using var command = new SqlCommand(sql, connection, transaction);
        return Convert.ToBoolean(await command.ExecuteScalarAsync(cancellationToken));
    }

    private static async Task<bool> HasMemberCoverColumnsAsync(
        SqlConnection connection,
        CancellationToken cancellationToken)
    {
        const string sql = """
SELECT CASE WHEN COL_LENGTH(N'dbo.TDSTCompanySetUp',N'MemberCoverImagePath') IS NOT NULL
                  AND COL_LENGTH(N'dbo.TDSTCompanySetUp',N'MemberCoverMimeType') IS NOT NULL
                  AND COL_LENGTH(N'dbo.TDSTCompanySetUp',N'MemberCoverSizeBytes') IS NOT NULL
            THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END
""";
        await using var command = new SqlCommand(sql, connection);
        return Convert.ToBoolean(await command.ExecuteScalarAsync(cancellationToken));
    }

    private static void DeleteStoredFile(string root, string? relativePath)
    {
        if (string.IsNullOrWhiteSpace(relativePath)) return;
        var fullRoot = Path.GetFullPath(root);
        var absolute = Path.GetFullPath(Path.Combine(fullRoot, relativePath.Replace('/', Path.DirectorySeparatorChar)));
        if (absolute.StartsWith(fullRoot + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)
            && System.IO.File.Exists(absolute))
            System.IO.File.Delete(absolute);
    }

    private static async Task<string> LoadBusinessTypeAsync(
        SqlConnection connection,
        SqlTransaction transaction,
        long companyId,
        CancellationToken cancellationToken)
    {
        const string sql = """
            SELECT TOP (1) BusinessTypeCode
            FROM dbo.TDSTCompanySetUp
            WHERE OwnerType = 'C' AND CompanyID = @CompanyID;
            """;
        await using var command = new SqlCommand(sql, connection, transaction);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        return CompanyBusinessType.Normalize(
            Convert.ToString(await command.ExecuteScalarAsync(cancellationToken)));
    }

    private static async Task<bool> HasBusinessDataAsync(
        SqlConnection connection,
        SqlTransaction? transaction,
        long companyId,
        CancellationToken cancellationToken)
    {
        const string sql = """
            SELECT CASE WHEN EXISTS
            (
                SELECT 1
                FROM dbo.TDADEmployee
                WHERE CompanyID = @CompanyID
            ) THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END;
            """;
        await using var command = new SqlCommand(sql, connection, transaction);
        Add(command, "@CompanyID", SqlDbType.BigInt, companyId);
        return Convert.ToBoolean(await command.ExecuteScalarAsync(cancellationToken));
    }

    private SqlConnection CreateConnection()
    {
        var connectionString =
            _configuration.GetConnectionString("LaooDatabase");

        if (string.IsNullOrWhiteSpace(connectionString))
            throw new InvalidOperationException(
                "ไม่พบ ConnectionStrings:LaooDatabase");

        return new SqlConnection(connectionString);
    }

    private long? GetLongClaim(string type)
    {
        var raw = User.FindFirstValue(type);
        return long.TryParse(raw, out var value) ? value : null;
    }

    private long? GetActorIdFromToken()
    {
        foreach (var claim in new[] { "user_id", "laoo_user_id" })
        {
            var value = GetLongClaim(claim);
            if (value is not null) return value;
        }

        return null;
    }

    private string? HashIfProvided(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw))
            return null;

        var username =
            User.FindFirstValue(ClaimTypes.Name)
            ?? User.FindFirstValue("username")
            ?? User.FindFirstValue("name")
            ?? User.FindFirstValue("laoo_user_id")
            ?? User.FindFirstValue("user_id")
            ?? "system";

        return _passwordService.HashPassword(username, raw);
    }

    private static string? ValidateRequest(CompanySetupUpdateRequest request)
    {
        foreach (var link in new[] { request.WebsiteUrl, request.FacebookUrl, request.YoutubeUrl }) {
            if (string.IsNullOrWhiteSpace(link)) continue;
            var value = link.Trim();
            if (value.Length > 500 || !Uri.TryCreate(value.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? "https://" + value : value, UriKind.Absolute, out var url) ||
                url.Scheme is not ("http" or "https") || string.IsNullOrEmpty(url.Host))
                return "ลิงก์เว็บไซต์ต้องเป็น URL ที่ถูกต้อง";
        }
        if (string.IsNullOrWhiteSpace(request.Name))
            return "กรุณาระบุชื่อระบบ";
        if (string.IsNullOrWhiteSpace(request.TitleHeader))
            return "กรุณาระบุหัวข้อระบบ";
        if (request.RowSTD <= 0)
            return "จำนวนแถว List ต้องมากกว่า 0";
        if (request.RowCardSTD <= 0)
            return "จำนวน Card ต้องมากกว่า 0";
        if (request.TimeAlert <= 0)
            return "เวลา Alert ต้องมากกว่า 0";
        if (request.ItemDigit is < 1 or > 10)
            return "จำนวนหลักของสินค้าต้องอยู่ระหว่าง 1 ถึง 10";
        if (request.CustomerDigit is < 1 or > 10)
            return "จำนวนหลักของลูกค้าต้องอยู่ระหว่าง 1 ถึง 10";
        if (request.OrgStructureType is not (1 or 2))
            return "รูปแบบโครงสร้างองค์กรต้องเป็น 1 หรือ 2";
        if (request.EmployeeNameDisplay is not null && request.EmployeeNameDisplay.Trim().ToUpperInvariant() is not ("FULL" or "NICK" or "BOTH"))
            return "รูปแบบชื่อพนักงานไม่ถูกต้อง";
        if (request.PasswordPolicyCode is not (1 or 2 or 3))
            return "รูปแบบ Password ต้องเป็น 1, 2 หรือ 3";
        if (request.EmailPort is < 1 or > 65535)
            return "Email Port ต้องอยู่ระหว่าง 1 ถึง 65535";
        if (!string.IsNullOrWhiteSpace(request.PasswordCry)
            && request.PasswordCry.Length < 4)
            return "PasswordCry ต้องอย่างน้อย 4 ตัวอักษร";
        if (!string.IsNullOrWhiteSpace(request.PasswordEmpDefault)
            && request.PasswordEmpDefault.Length < 4)
            return "PasswordEmpDefault ต้องอย่างน้อย 4 ตัวอักษร";

        return null;
    }

    private static string? NullIfBlank(string? value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();

    private static void Add(
        SqlCommand command,
        string name,
        SqlDbType type,
        object? value,
        int? size = null)
    {
        var parameter =
            size.HasValue
                ? command.Parameters.Add(name, type, size.Value)
                : command.Parameters.Add(name, type);

        parameter.Value = value ?? DBNull.Value;
    }

    private readonly record struct OwnerScope(
        long ProjectID,
        string OwnerType,
        long? PartnerID,
        long? CompanyID);
}
