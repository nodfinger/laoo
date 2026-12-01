using System.Data;
using System.IO.Compression;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooIntranetModule.Controllers;

public sealed record PublicBlock(string Type, string? Zone, string? Mode, int? Width = null, int? Column = null, string? Position = null, int? Height = null, bool? HeaderEnabled = null, string? HeaderText = null, string? HeaderBackground = null, string? HeaderForeground = null, bool? ShowTextOverlay = null);
public sealed record PublicMessageLine(string? Text, int Size);
public sealed record PublicPageSettings(bool ShowTopBar, bool ShowMessage, List<PublicMessageLine>? MessageLines, string? BackgroundColor, string? TextColor, string? ButtonColor, string? ButtonTextColor, string? TopText = null, int? TopTextSize = null, string? TopBackgroundColor = null, string? TopTextColor = null, int? TopBarHeight = null, string? LogoBase64 = null, string? BrandText = null, int? LogoWidth = null, int? LogoHeight = null, int? FooterLogoWidth = null, int? FooterLogoHeight = null);
public sealed record PublicTemplateSelection(long RevisionId, List<string>? VisibleSections, Dictionary<string, string>? Bindings = null, int? Slot = null);
public sealed record PublicLayoutInput(int Template, List<PublicBlock>? Blocks, PublicPageSettings? Settings = null, PublicTemplateSelection? TemplateSelection = null, List<PublicBlock>? CustomBlocks = null, string? TemplateMode = null, Dictionary<string, PublicTemplateSelection>? TemplateSelections = null);
public sealed record PublicVisibilityInput(bool IsPublic);

[ApiController, Route("api/intranet-public")]
public sealed partial class IntranetPublicLayoutController(IConfiguration config) : ControllerBase
{
    private async Task<SqlConnection> Open(CancellationToken t) { var db=new SqlConnection(config.GetConnectionString("LaooDatabase")); await db.OpenAsync(t); return db; }
    private bool Scope(out long company, out long user) { company=0;user=0;return User.FindFirstValue("user_type")=="COMPANY_USER" && long.TryParse(User.FindFirstValue("company_id"),out company) && long.TryParse(User.FindFirstValue("user_id"),out user); }
    private static async Task<bool> TemplateExists(SqlConnection db,PublicTemplateSelection? selection,string? mode,CancellationToken token) {
        if(selection is null)return true;
        await using var q=new SqlCommand("SELECT COUNT_BIG(1) FROM dbo.TDINPublicTemplateRevision WHERE RevisionID=@id AND (@slot IS NULL OR Slot=@slot) AND (@native=0 OR Slot=1)",db);
        q.Parameters.Add("@id",SqlDbType.BigInt).Value=selection.RevisionId;
        q.Parameters.Add("@slot",SqlDbType.TinyInt).Value=(object?)selection.Slot ?? DBNull.Value;
        q.Parameters.Add("@native",SqlDbType.Bit).Value=mode=="TEMPLATE";
        return Convert.ToInt64(await q.ExecuteScalarAsync(token))==1;
    }
    private static bool Valid(PublicLayoutInput input) => input.Template is >= 1 and <= 3 && input.Blocks is { Count: <= 11 } && input.Blocks.All(x=>x is not null) &&
        input.Blocks.Select(x=>x.Type).Distinct(StringComparer.Ordinal).Count()==input.Blocks.Count &&
        input.Blocks.All(x => (x.Type=="NEWS" && x.Mode is "CARD" or "SLIDER" || x.Type=="ACTIVITY" && x.Mode is "ALBUM" || x.Type=="VIDEO" && x.Mode is null or "SLIDER" or "LATEST" || (x.Type is "HOLIDAYS" or "SERVICES" or "ANNOUNCEMENT" or "DOCUMENT") && x.Mode is null or "LIST" or "CARD" || x.Type is "BIRTHDAY" or "WELCOME" or "CENTRAL" or "LOGIN" && x.Mode is null) &&
            (x.Width is null or >= 1 and <= 4) && (x.Column is null or >= 1 and <= 4) &&
            (x.Width is null || x.Column is null || x.Width + x.Column <= 5) &&
            (x.Position is null || (x.Type == "LOGIN" && x.Position is "TOP" or "COLUMN")) &&
            (x.Height is null || (x.Type == "NEWS" && x.Height is >= 100 and <= 800)) &&
            (x.HeaderText is null || x.HeaderText.Length <= 80) &&
            (x.HeaderBackground is null || Regex.IsMatch(x.HeaderBackground, "^#[0-9A-Fa-f]{6}$")) &&
            (x.HeaderForeground is null || Regex.IsMatch(x.HeaderForeground, "^#[0-9A-Fa-f]{6}$")) &&
            (x.ShowTextOverlay is null || x.Type == "NEWS")) &&
        (input.TemplateMode is null or "CUSTOM" or "TEMPLATE" or "HTML") &&
        (input.TemplateSelections is null || input.TemplateSelections.Count <= 10 && input.TemplateSelections.All(x => int.TryParse(x.Key,out var slot) && slot is >= 1 and <= 10 && x.Value is not null && x.Value.RevisionId > 0 && x.Value.Slot == slot && x.Value.VisibleSections is { Count: <= 10 } && x.Value.VisibleSections.All(IsTemplateSection) && x.Value.VisibleSections.Distinct(StringComparer.Ordinal).Count() == x.Value.VisibleSections.Count && ValidTemplateBindings(x.Value))) &&
        (input.TemplateMode is not ("TEMPLATE" or "HTML") || input.TemplateSelection is not null) &&
        (input.TemplateSelection is null || (input.TemplateSelection.RevisionId > 0 && input.TemplateSelection.Slot is null or >= 1 and <= 10 && input.TemplateSelection.VisibleSections is { Count: <= 10 } && input.TemplateSelection.VisibleSections.All(IsTemplateSection) && input.TemplateSelection.VisibleSections.Distinct(StringComparer.Ordinal).Count() == input.TemplateSelection.VisibleSections.Count && (input.TemplateMode is not ("TEMPLATE" or "HTML") || input.Blocks.Select(x=>x.Type).ToHashSet(StringComparer.Ordinal).SetEquals(input.TemplateSelection.VisibleSections)) && ValidTemplateBindings(input.TemplateSelection) && (input.TemplateMode != "HTML" || input.TemplateSelection.Slot == 1 || input.TemplateSelection.Bindings is not null && input.TemplateSelection.VisibleSections.All(type => type == "LOGIN" || input.TemplateSelection.Bindings.ContainsKey(type))))) &&
        (input.CustomBlocks is null || Valid(input with { Blocks = input.CustomBlocks, CustomBlocks = null, TemplateSelection = null, TemplateMode = null })) &&
        (input.Settings is null || (input.Settings.MessageLines is { Count: 3 } && input.Settings.MessageLines.All(x => x is not null && x.Size is >= 10 and <= 72 && (x.Text is null || x.Text.Length <= 200)) &&
        new[] {input.Settings.BackgroundColor, input.Settings.TextColor, input.Settings.ButtonColor, input.Settings.ButtonTextColor}.All(color => color is not null && Regex.IsMatch(color, "^#[0-9A-Fa-f]{6}$")) &&
        (input.Settings.TopText is null || input.Settings.TopText.Length <= 200) && (input.Settings.BrandText is null || input.Settings.BrandText.Length <= 200) && (input.Settings.TopTextSize is null or >= 10 and <= 72) && (input.Settings.TopBarHeight is null or >= 56 and <= 240) && (input.Settings.LogoWidth is null or >= 1 and <= 1000) && (input.Settings.LogoHeight is null or >= 1 and <= 1000) && (input.Settings.FooterLogoWidth is null or >= 1 and <= 1000) && (input.Settings.FooterLogoHeight is null or >= 1 and <= 1000) &&
        new[] {input.Settings.TopBackgroundColor, input.Settings.TopTextColor}.All(color => color is null || Regex.IsMatch(color, "^#[0-9A-Fa-f]{6}$")) && ValidLogo(input.Settings.LogoBase64)));

    private static bool IsTemplateSection(string x) => x is "NEWS" or "ANNOUNCEMENT" or "DOCUMENT" or "ACTIVITY" or "HOLIDAYS" or "SERVICES" or "VIDEO" or "BIRTHDAY" or "WELCOME" or "LOGIN";
    private static bool ValidTemplateBindings(PublicTemplateSelection selection) {
        if(selection.Bindings is null)return true;
        if(selection.Bindings.Count>10 || selection.VisibleSections is null)return false;
        const string segment="[a-zA-Z][a-zA-Z0-9-]*(?::nth-of-type\\([1-9][0-9]*\\))?";
        return selection.Bindings.All(x=>IsTemplateSection(x.Key) && x.Value is not null && x.Value.Length<=500 && Regex.IsMatch(x.Value,"^"+segment+"(?:>"+segment+")*$",RegexOptions.CultureInvariant,TimeSpan.FromMilliseconds(100))) && selection.Bindings.Values.Distinct(StringComparer.Ordinal).Count()==selection.Bindings.Count && !selection.Bindings.Values.Any(a=>selection.Bindings.Values.Any(b=>a!=b && b.StartsWith(a+">",StringComparison.Ordinal)));
    }

    private static bool ValidLogo(string? value)
    {
        if (string.IsNullOrEmpty(value)) return true;
        if (value.Length > 1398104) return false;
        try {
            var bytes = Convert.FromBase64String(value);
            return bytes.Length <= 1048576 && (bytes.Length >= 3 && bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff || bytes.Length >= 8 && bytes.AsSpan(0, 8).SequenceEqual(new byte[] {137,80,78,71,13,10,26,10}) || bytes.Length >= 12 && System.Text.Encoding.ASCII.GetString(bytes,0,4)=="RIFF" && System.Text.Encoding.ASCII.GetString(bytes,8,4)=="WEBP");
        } catch (FormatException) { return false; }
    }

    [AllowAnonymous, HttpGet, ResponseCache(NoStore=true, Location=ResponseCacheLocation.None)]
    public Task<IActionResult> Public(CancellationToken t) => LoadPublic(null,t);

    [Authorize, HttpPost("preview"), ResponseCache(NoStore=true, Location=ResponseCacheLocation.None)]
    public async Task<IActionResult> Preview(PublicLayoutInput input,CancellationToken t)
    {
        if(!Valid(input))return BadRequest();
        if(!Scope(out _,out _))return Forbid();
        await using var db=await Open(t);
        if(!await CompanyMenuAccess.IsAllowedAsync(db,User,"43001","VIEW",t))return Forbid();
        if(!await TemplateExists(db,input.TemplateSelection,input.TemplateMode,t))return BadRequest(new {message="ไม่พบรุ่นต้นแบบที่เลือก"});
        return await LoadPublic(JsonSerializer.Serialize(input,new JsonSerializerOptions(JsonSerializerDefaults.Web)),t);
    }

    private async Task<IActionResult> LoadPublic(string? previewJson,CancellationToken t)
    {
        await using var db=await Open(t);
        await using var q=new SqlCommand("""
SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1;
SELECT TOP(1) S.TitleHeader,S.VersionID,S.TimeAlert,L.ImageData,S.WebsiteUrl,S.FacebookUrl,S.YoutubeUrl FROM dbo.TDSTCompanySetUp S LEFT JOIN dbo.TDSTCompanyLogo L ON L.CompanyID=S.CompanyID WHERE S.OwnerType='C' AND S.IsActive=1 ORDER BY S.CompanyID;
SELECT * FROM (
SELECT c.ContentID id,c.Title title,c.SummaryText summary,c.BodyText body,c.SourceUrl sourceUrl,c.ImageData imageData,c.PublishAt publishAt,co.Name companyName, ROW_NUMBER() OVER (PARTITION BY c.CompanyID ORDER BY c.PublishAt DESC,c.ContentID DESC) AS __rank, COALESCE(TRY_CONVERT(int,JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END, N'$.NEWS.limit')),10) AS __limit, COALESCE(TRY_CONVERT(int,JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END, N'$.NEWS.sliderSeconds')),5) AS sliderSeconds
FROM dbo.TDINContent c JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=c.CompanyID
CROSS APPLY (SELECT TOP(1) s.Name,s.PartnerID FROM dbo.TDSTCompanySetUp s WHERE s.CompanyID=c.CompanyID AND s.OwnerType='C' AND s.IsActive=1 ORDER BY s.CompanyID) co
WHERE EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)))=1 THEN COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)) ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') B WHERE B.BlockType=N'NEWS') AND c.IsActive=1 AND c.IsDisplayed=1 AND c.TargetMode=N'ALL' AND c.ContentTypeCode=N'NEWS' AND c.StatusCode=N'PUBLISHED' AND c.PublishAt<=SYSUTCDATETIME() AND (c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME()) AND EXISTS(SELECT 1 FROM dbo.TDADProject P JOIN dbo.TDADProjectMenu PM ON PM.ProjectID=P.ProjectID AND PM.MenuCode=N'43002' AND PM.IsActive=1 JOIN dbo.TDADMainMenu M ON M.MenuCode=PM.MenuCode AND M.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription S ON S.ProjectID=P.ProjectID AND S.CompanyID=cfg.CompanyID AND S.PartnerID=co.PartnerID AND S.IsCurrent=1 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=S.ProjectID AND PK.IsActive=1 WHERE P.ProjectCode=N'LAOO_INTRANET' AND P.IsActive=1 AND S.StatusCode IN(N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME())) AND (NULLIF(LTRIM(RTRIM(M.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature PF WHERE PF.PackageID=PK.PackageID AND PF.FeatureCode=M.FeatureCode AND PF.IsEnabled=1)))
) AS ranked WHERE __rank<=__limit ORDER BY __rank;
SELECT * FROM (
SELECT c.ContentID id,c.Title title,c.SummaryText summary,c.BodyText body,c.SourceUrl sourceUrl,c.ImageData imageData,c.PublishAt publishAt,co.Name companyName, ROW_NUMBER() OVER (PARTITION BY c.CompanyID ORDER BY c.PublishAt DESC,c.ContentID DESC) AS __rank, COALESCE(TRY_CONVERT(int,JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END, N'$.ANNOUNCEMENT.limit')),10) AS __limit
FROM dbo.TDINContent c JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=c.CompanyID
CROSS APPLY (SELECT TOP(1) s.Name,s.PartnerID FROM dbo.TDSTCompanySetUp s WHERE s.CompanyID=c.CompanyID AND s.OwnerType='C' AND s.IsActive=1 ORDER BY s.CompanyID) co
WHERE EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)))=1 THEN COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)) ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') B WHERE B.BlockType=N'ANNOUNCEMENT') AND c.IsActive=1 AND c.IsDisplayed=1 AND c.TargetMode=N'ALL' AND c.ContentTypeCode=N'ANNOUNCEMENT' AND c.StatusCode=N'PUBLISHED' AND c.PublishAt<=SYSUTCDATETIME() AND (c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME()) AND EXISTS(SELECT 1 FROM dbo.TDADProject P JOIN dbo.TDADProjectMenu PM ON PM.ProjectID=P.ProjectID AND PM.MenuCode=N'43002' AND PM.IsActive=1 JOIN dbo.TDADMainMenu M ON M.MenuCode=PM.MenuCode AND M.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription S ON S.ProjectID=P.ProjectID AND S.CompanyID=cfg.CompanyID AND S.PartnerID=co.PartnerID AND S.IsCurrent=1 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=S.ProjectID AND PK.IsActive=1 WHERE P.ProjectCode=N'LAOO_INTRANET' AND P.IsActive=1 AND S.StatusCode IN(N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME())) AND (NULLIF(LTRIM(RTRIM(M.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature PF WHERE PF.PackageID=PK.PackageID AND PF.FeatureCode=M.FeatureCode AND PF.IsEnabled=1)))
) AS ranked WHERE __rank<=__limit ORDER BY __rank;
SELECT * FROM (
SELECT c.ContentID id,c.Title title,c.SummaryText summary,c.BodyText body,c.SourceUrl sourceUrl,c.ImageData imageData,c.PublishAt publishAt,co.Name companyName, ROW_NUMBER() OVER (PARTITION BY c.CompanyID ORDER BY c.PublishAt DESC,c.ContentID DESC) AS __rank, COALESCE(TRY_CONVERT(int,JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END, N'$.DOCUMENT.limit')),10) AS __limit
FROM dbo.TDINContent c JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=c.CompanyID
CROSS APPLY (SELECT TOP(1) s.Name,s.PartnerID FROM dbo.TDSTCompanySetUp s WHERE s.CompanyID=c.CompanyID AND s.OwnerType='C' AND s.IsActive=1 ORDER BY s.CompanyID) co
WHERE EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)))=1 THEN COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)) ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') B WHERE B.BlockType=N'DOCUMENT') AND c.IsActive=1 AND c.IsDisplayed=1 AND c.TargetMode=N'ALL' AND c.ContentTypeCode=N'DOCUMENT' AND c.StatusCode=N'PUBLISHED' AND c.PublishAt<=SYSUTCDATETIME() AND (c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME()) AND EXISTS(SELECT 1 FROM dbo.TDADProject P JOIN dbo.TDADProjectMenu PM ON PM.ProjectID=P.ProjectID AND PM.MenuCode=N'43002' AND PM.IsActive=1 JOIN dbo.TDADMainMenu M ON M.MenuCode=PM.MenuCode AND M.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription S ON S.ProjectID=P.ProjectID AND S.CompanyID=cfg.CompanyID AND S.PartnerID=co.PartnerID AND S.IsCurrent=1 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=S.ProjectID AND PK.IsActive=1 WHERE P.ProjectCode=N'LAOO_INTRANET' AND P.IsActive=1 AND S.StatusCode IN(N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME())) AND (NULLIF(LTRIM(RTRIM(M.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature PF WHERE PF.PackageID=PK.PackageID AND PF.FeatureCode=M.FeatureCode AND PF.IsEnabled=1)))
) AS ranked WHERE __rank<=__limit ORDER BY __rank;
SELECT h.HolidayName holidayName,h.HolidayDate holidayDate,b.BranchNameTH branchName,co.Name companyName,h.CompanyID,h.BranchID,
 (SELECT COUNT(*) FROM dbo.TDADBranch branches WHERE branches.CompanyID=h.CompanyID AND branches.IsActive=1) branchCount
FROM dbo.TDINAnnualHoliday h JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=h.CompanyID
CROSS APPLY (SELECT TOP(1) s.Name,s.PartnerID FROM dbo.TDSTCompanySetUp s WHERE s.CompanyID=h.CompanyID AND s.OwnerType='C' AND s.IsActive=1 ORDER BY s.CompanyID) co
LEFT JOIN dbo.TDADBranch b ON b.CompanyID=h.CompanyID AND b.BranchID=h.BranchID
WHERE EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)))=1 THEN COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)) ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') B WHERE B.BlockType=N'HOLIDAYS') AND h.IsActive=1 AND h.HolidayDate>=CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'SE Asia Standard Time') AND EXISTS(SELECT 1 FROM dbo.TDADProject P JOIN dbo.TDADProjectMenu PM ON PM.ProjectID=P.ProjectID AND PM.MenuCode=N'43006' AND PM.IsActive=1 JOIN dbo.TDADMainMenu M ON M.MenuCode=PM.MenuCode AND M.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription S ON S.ProjectID=P.ProjectID AND S.CompanyID=cfg.CompanyID AND S.PartnerID=co.PartnerID AND S.IsCurrent=1 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=S.ProjectID AND PK.IsActive=1 WHERE P.ProjectCode=N'LAOO_INTRANET' AND P.IsActive=1 AND S.StatusCode IN(N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME())) AND (EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature PF WHERE PF.PackageID=PK.PackageID AND PF.FeatureCode=N'INTRANET_SETTINGS' AND PF.IsEnabled=1)))
ORDER BY h.HolidayDate,h.AnnualHolidayID;
SELECT * FROM (
SELECT c.ContentID,c.Title,c.BodyText,c.ImageData,c.PublishAt,co.Name, ROW_NUMBER() OVER (PARTITION BY c.CompanyID ORDER BY c.PublishAt DESC,c.ContentID DESC) AS __rank, COALESCE(TRY_CONVERT(int,JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END, N'$.ACTIVITY.limit')),10) AS __limit, COALESCE(TRY_CONVERT(int,JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END, N'$.ACTIVITY.cardWidth')),280) cardWidth, COALESCE(TRY_CONVERT(int,JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END, N'$.ACTIVITY.cardHeight')),260) cardHeight, COALESCE(JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END, N'$.ACTIVITY.titlePosition'),N'TOP') titlePosition, COALESCE(c.UpdateDate,c.CreateDate) updatedAt, (SELECT COUNT(*) FROM dbo.TDINActivityAlbumImage album WHERE album.CompanyID=c.CompanyID AND album.ContentID=c.ContentID) albumCount
FROM dbo.TDINContent c JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=c.CompanyID
CROSS APPLY (SELECT TOP(1) s.Name,s.PartnerID FROM dbo.TDSTCompanySetUp s WHERE s.CompanyID=c.CompanyID AND s.OwnerType='C' AND s.IsActive=1) co
WHERE EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)))=1 THEN COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)) ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') B WHERE B.BlockType=N'ACTIVITY') AND c.IsActive=1 AND c.IsDisplayed=1 AND c.TargetMode=N'ALL' AND c.ContentTypeCode=N'ACTIVITY' AND c.StatusCode=N'PUBLISHED' AND c.PublishAt<=SYSUTCDATETIME() AND (c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME()) AND EXISTS(SELECT 1 FROM dbo.TDADProject P JOIN dbo.TDADProjectMenu PM ON PM.ProjectID=P.ProjectID AND PM.MenuCode=N'43002' AND PM.IsActive=1 JOIN dbo.TDADMainMenu M ON M.MenuCode=PM.MenuCode AND M.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription S ON S.ProjectID=P.ProjectID AND S.CompanyID=cfg.CompanyID AND S.PartnerID=co.PartnerID AND S.IsCurrent=1 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=S.ProjectID AND PK.IsActive=1 WHERE P.ProjectCode=N'LAOO_INTRANET' AND P.IsActive=1 AND S.StatusCode IN(N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME())) AND (NULLIF(LTRIM(RTRIM(M.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature PF WHERE PF.PackageID=PK.PackageID AND PF.FeatureCode=M.FeatureCode AND PF.IsEnabled=1)))
) AS ranked ORDER BY __rank;
SELECT s.ServiceName,s.ServiceLink,co.Name FROM dbo.TDINOtherService s JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=s.CompanyID CROSS APPLY (SELECT TOP(1) c.Name,c.PartnerID FROM dbo.TDSTCompanySetUp c WHERE c.CompanyID=s.CompanyID AND c.OwnerType='C' AND c.IsActive=1) co WHERE EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)))=1 THEN COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)) ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') B WHERE B.BlockType=N'SERVICES') AND s.IsEnabled=1 AND EXISTS(SELECT 1 FROM dbo.TDADProject P JOIN dbo.TDADProjectMenu PM ON PM.ProjectID=P.ProjectID AND PM.MenuCode=N'43001' AND PM.IsActive=1 JOIN dbo.TDADMainMenu M ON M.MenuCode=PM.MenuCode AND M.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription S ON S.ProjectID=P.ProjectID AND S.CompanyID=cfg.CompanyID AND S.PartnerID=co.PartnerID AND S.IsCurrent=1 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=S.ProjectID AND PK.IsActive=1 WHERE P.ProjectCode=N'LAOO_INTRANET' AND P.IsActive=1 AND S.StatusCode IN(N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME())) AND (NULLIF(LTRIM(RTRIM(M.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature PF WHERE PF.PackageID=PK.PackageID AND PF.FeatureCode=M.FeatureCode AND PF.IsEnabled=1))) ORDER BY s.DisplayOrder,s.OtherServiceID;
SELECT * FROM (
SELECT c.ContentID,c.Title,c.BodyText,c.SourceUrl,c.PublishAt,co.Name,c.CompanyID, ROW_NUMBER() OVER (PARTITION BY c.CompanyID ORDER BY COALESCE(c.UpdateDate,c.CreateDate) DESC,c.ContentID DESC) AS __rank, COALESCE(TRY_CONVERT(int,JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END, N'$.VIDEO.limit')),3) AS __limit, COALESCE(c.UpdateDate,c.CreateDate) AS updatedAt, COALESCE(TRY_CONVERT(int,JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END, N'$.VIDEO.sliderSeconds')),5) sliderSeconds, COALESCE(JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END, N'$.VIDEO.displayMode'),N'SLIDER') displayMode,c.ImageData
FROM dbo.TDINContent c JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=c.CompanyID
CROSS APPLY (SELECT TOP(1) s.Name,s.PartnerID FROM dbo.TDSTCompanySetUp s WHERE s.CompanyID=c.CompanyID AND s.OwnerType='C' AND s.IsActive=1) co
WHERE EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)))=1 THEN COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)) ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') B WHERE B.BlockType=N'VIDEO') AND c.IsActive=1 AND c.IsDisplayed=1 AND c.TargetMode=N'ALL' AND c.ContentTypeCode=N'VIDEO' AND c.StatusCode=N'PUBLISHED' AND c.PublishAt<=SYSUTCDATETIME() AND (c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME()) AND EXISTS(SELECT 1 FROM dbo.TDADProject P JOIN dbo.TDADProjectMenu PM ON PM.ProjectID=P.ProjectID AND PM.MenuCode=N'43002' AND PM.IsActive=1 JOIN dbo.TDADMainMenu M ON M.MenuCode=PM.MenuCode AND M.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription S ON S.ProjectID=P.ProjectID AND S.CompanyID=cfg.CompanyID AND S.PartnerID=co.PartnerID AND S.IsCurrent=1 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=S.ProjectID AND PK.IsActive=1 WHERE P.ProjectCode=N'LAOO_INTRANET' AND P.IsActive=1 AND S.StatusCode IN(N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME())) AND (NULLIF(LTRIM(RTRIM(M.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature PF WHERE PF.PackageID=PK.PackageID AND PF.FeatureCode=M.FeatureCode AND PF.IsEnabled=1)))
) AS ranked ORDER BY updatedAt DESC,ContentID DESC;
DECLARE @today date=CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'SE Asia Standard Time');
SELECT TOP(100) * FROM (SELECT N'BIRTHDAY' eventType,e.EmployeeCode,e.FullName,e.NickName,dv.NameTH divisionName,dp.NameTH departmentName,pos.Name positionName,d.EventDate,co.Name companyName,cfg.CompanyID,l.Template,l.Orientation,l.FieldsJson,l.BackgroundData,(SELECT TOP(1) img.ImageData FROM dbo.TDADEmployeeImage img WHERE img.EmployeeID=e.EmployeeID AND img.ImageType=N'FORMAL' AND ISNULL(img.IsActive,1)=1 AND DATALENGTH(img.ImageData)>0) AS PhotoData,cfg.GreetingPhotoWidthPercent,cfg.GreetingPhotoHeightPercent,e.EmployeeID,CASE WHEN l.CompanyID IS NULL THEN 0 ELSE 1 END AS HasLayout,cfg.BirthdayAllowLike,cfg.BirthdayAllowMessage,cfg.BirthdayAllowImage,card.PhotoData AS ManualPhotoData,cfg.BirthdayCardDisplayMode AS CardDisplayMode FROM dbo.TDSTCompanySetupSystemIntranet cfg
JOIN dbo.TDADEmployee e ON e.CompanyID=cfg.CompanyID AND e.IsActive=1
CROSS APPLY (SELECT TOP(1) c.Name,c.PartnerID FROM dbo.TDSTCompanySetUp c WHERE c.CompanyID=cfg.CompanyID AND c.OwnerType='C' AND c.IsActive=1) co
LEFT JOIN dbo.TDADOrganizationUnit dv ON dv.CompanyID=e.CompanyID AND dv.OrgUnitID=e.DivisionOrgUnitID
LEFT JOIN dbo.TDADOrganizationUnit dp ON dp.CompanyID=e.CompanyID AND dp.OrgUnitID=e.DepartmentOrgUnitID
LEFT JOIN dbo.TDSTMaster pos ON pos.OwnerType=N'C' AND ISNULL(pos.OwnerPartnerID,0)=0 AND pos.OwnerCompanyID=e.CompanyID AND pos.MasterGroupCode=N'008' AND pos.MasterCode=e.PositionCode
 LEFT JOIN dbo.TDINBirthdayCard card ON card.CompanyID=e.CompanyID AND card.EmployeeID=e.EmployeeID
 LEFT JOIN dbo.TDINBirthdayLayout l ON l.CompanyID=cfg.CompanyID CROSS APPLY dbo.TDINBirthdayOccurrence(CASE WHEN cfg.BirthdayCardDisplayMode=N'MANUAL' AND card.BirthMonth IS NOT NULL AND card.BirthDay IS NOT NULL THEN DATEFROMPARTS(2000,card.BirthMonth,card.BirthDay) WHEN cfg.BirthdayCardDisplayMode=N'AUTO' THEN e.BirthDate ELSE NULL END,@today,cfg.BirthdayDisplayMode,cfg.BirthdayDaysBefore,cfg.BirthdayDaysAfter) d WHERE (cfg.BirthdayCardDisplayMode=N'AUTO' OR (card.PhotoData IS NOT NULL AND card.BirthMonth IS NOT NULL AND card.BirthDay IS NOT NULL)) AND EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)))=1 THEN COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)) ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') B WHERE B.BlockType=N'BIRTHDAY') AND EXISTS(SELECT 1 FROM dbo.TDADProject P JOIN dbo.TDADProjectMenu PM ON PM.ProjectID=P.ProjectID AND PM.MenuCode=N'43004' AND PM.IsActive=1 JOIN dbo.TDADMainMenu M ON M.MenuCode=PM.MenuCode AND M.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription S ON S.ProjectID=P.ProjectID AND S.CompanyID=cfg.CompanyID AND S.PartnerID=co.PartnerID AND S.IsCurrent=1 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=S.ProjectID AND PK.IsActive=1 WHERE P.ProjectCode=N'LAOO_INTRANET' AND P.IsActive=1 AND S.StatusCode IN(N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME())) AND (NULLIF(LTRIM(RTRIM(M.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature PF WHERE PF.PackageID=PK.PackageID AND PF.FeatureCode=M.FeatureCode AND PF.IsEnabled=1))) UNION ALL SELECT N'WELCOME' eventType,e.EmployeeCode,e.FullName,e.NickName,dv.NameTH divisionName,dp.NameTH departmentName,pos.Name positionName,e.StartWorkDate,co.Name companyName,cfg.CompanyID,l.Template,l.Orientation,l.FieldsJson,l.BackgroundData,(SELECT TOP(1) img.ImageData FROM dbo.TDADEmployeeImage img WHERE img.EmployeeID=e.EmployeeID AND img.ImageType=N'FORMAL' AND ISNULL(img.IsActive,1)=1 AND DATALENGTH(img.ImageData)>0) AS PhotoData,cfg.GreetingPhotoWidthPercent,cfg.GreetingPhotoHeightPercent,e.EmployeeID,CASE WHEN l.CompanyID IS NULL THEN 0 ELSE 1 END AS HasLayout,cfg.NewEmployeeWelcomeAllowLike,cfg.NewEmployeeWelcomeAllowMessage,cfg.NewEmployeeWelcomeAllowImage,card.PhotoData AS ManualPhotoData,cfg.WelcomeCardDisplayMode AS CardDisplayMode FROM dbo.TDSTCompanySetupSystemIntranet cfg
JOIN dbo.TDADEmployee e ON e.CompanyID=cfg.CompanyID AND e.IsActive=1
CROSS APPLY (SELECT TOP(1) c.Name,c.PartnerID FROM dbo.TDSTCompanySetUp c WHERE c.CompanyID=cfg.CompanyID AND c.OwnerType='C' AND c.IsActive=1) co
LEFT JOIN dbo.TDADOrganizationUnit dv ON dv.CompanyID=e.CompanyID AND dv.OrgUnitID=e.DivisionOrgUnitID
LEFT JOIN dbo.TDADOrganizationUnit dp ON dp.CompanyID=e.CompanyID AND dp.OrgUnitID=e.DepartmentOrgUnitID
LEFT JOIN dbo.TDSTMaster pos ON pos.OwnerType=N'C' AND ISNULL(pos.OwnerPartnerID,0)=0 AND pos.OwnerCompanyID=e.CompanyID AND pos.MasterGroupCode=N'008' AND pos.MasterCode=e.PositionCode
 LEFT JOIN dbo.TDINWelcomeCard card ON card.CompanyID=e.CompanyID AND card.EmployeeID=e.EmployeeID
 LEFT JOIN dbo.TDINWelcomeLayout l ON l.CompanyID=cfg.CompanyID WHERE (cfg.WelcomeCardDisplayMode=N'AUTO' OR card.PhotoData IS NOT NULL) AND e.StartWorkDate IS NOT NULL AND e.StartWorkDate<=@today AND e.StartWorkDate>=DATEADD(day,1-cfg.NewEmployeeWelcomeDaysAfterStart,@today) AND EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)))=1 THEN COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)) ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') B WHERE B.BlockType=N'WELCOME') AND EXISTS(SELECT 1 FROM dbo.TDADProject P JOIN dbo.TDADProjectMenu PM ON PM.ProjectID=P.ProjectID AND PM.MenuCode=N'43004' AND PM.IsActive=1 JOIN dbo.TDADMainMenu M ON M.MenuCode=PM.MenuCode AND M.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription S ON S.ProjectID=P.ProjectID AND S.CompanyID=cfg.CompanyID AND S.PartnerID=co.PartnerID AND S.IsCurrent=1 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=S.ProjectID AND PK.IsActive=1 WHERE P.ProjectCode=N'LAOO_INTRANET' AND P.IsActive=1 AND S.StatusCode IN(N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME())) AND (NULLIF(LTRIM(RTRIM(M.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature PF WHERE PF.PackageID=PK.PackageID AND PF.FeatureCode=M.FeatureCode AND PF.IsEnabled=1)))) celebrations ORDER BY eventType,FullName;
""",db);
        q.Parameters.Add("@previewJson",SqlDbType.NVarChar,-1).Value=(object?)previewJson ?? DBNull.Value;
        await using var r=await q.ExecuteReaderAsync(t);
        string? layout=null;if(await r.ReadAsync(t) && !r.IsDBNull(0))layout=r.GetString(0);
        string? brandTitle=null,brandVersion=null,brandLogo=null,websiteUrl=null,facebookUrl=null,youtubeUrl=null; int? alertSeconds=null; await r.NextResultAsync(t);
        if(await r.ReadAsync(t)) { brandTitle=r.IsDBNull(0)?null:Convert.ToString(r.GetValue(0)); brandVersion=r.IsDBNull(1)?null:Convert.ToString(r.GetValue(1)); alertSeconds=r.IsDBNull(2)?null:Math.Clamp(Convert.ToInt32(r.GetValue(2)),1,3600); brandLogo=r.IsDBNull(3)?null:Convert.ToBase64String((byte[])r.GetValue(3)); websiteUrl=r.IsDBNull(4)?null:r.GetString(4); facebookUrl=r.IsDBNull(5)?null:r.GetString(5); youtubeUrl=r.IsDBNull(6)?null:r.GetString(6); }
        var news=new List<object>(); await r.NextResultAsync(t);
        while(await r.ReadAsync(t)) news.Add(new { id=r.GetInt64(0),title=r.GetString(1),summary=r.IsDBNull(2)?null:r.GetString(2),body=r.IsDBNull(3)?null:r.GetString(3),sourceUrl=r.IsDBNull(4)?null:r.GetString(4),imageBase64=r.IsDBNull(5)?null:Convert.ToBase64String((byte[])r[5]),publishAt=r.GetDateTime(6),companyName=r.IsDBNull(7)?null:r.GetString(7),sliderSeconds=Math.Clamp(r.GetInt32(10),1,300) });
        var announcements=new List<object>(); await r.NextResultAsync(t);
        while(await r.ReadAsync(t)) announcements.Add(new { id=r.GetInt64(0),title=r.GetString(1),summary=r.IsDBNull(2)?null:r.GetString(2),body=r.IsDBNull(3)?null:r.GetString(3),sourceUrl=r.IsDBNull(4)?null:r.GetString(4),imageBase64=r.IsDBNull(5)?null:Convert.ToBase64String((byte[])r[5]),publishAt=r.GetDateTime(6),companyName=r.IsDBNull(7)?null:r.GetString(7) });
        var documents=new List<object>(); await r.NextResultAsync(t);
        while(await r.ReadAsync(t)) documents.Add(new { id=r.GetInt64(0),title=r.GetString(1),body=r.IsDBNull(3)?null:r.GetString(3),sourceUrl=r.IsDBNull(4)?null:r.GetString(4),publishAt=r.GetDateTime(6),companyName=r.IsDBNull(7)?null:r.GetString(7) });
        var holidays=new List<object>();await r.NextResultAsync(t);
        while(await r.ReadAsync(t))holidays.Add(new { name=r.GetString(0),date=r.GetDateTime(1).ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture),branch=r.IsDBNull(2)?null:r.GetString(2),companyName=r.IsDBNull(3)?null:r.GetString(3),companyId=Convert.ToInt64(r.GetValue(4)),branchId=r.IsDBNull(5)?(long?)null:Convert.ToInt64(r.GetValue(5)),branchCount=r.GetInt32(6) });
        var activities=new List<object>(); var allActivities=new List<object>();await r.NextResultAsync(t);
        while(await r.ReadAsync(t)) { var activity=new {id=r.GetInt64(0),title=r.GetString(1),body=r.IsDBNull(2)?null:r.GetString(2),imageBase64=r.IsDBNull(3)?null:Convert.ToBase64String((byte[])r[3]),publishAt=r.GetDateTime(4),companyName=r.IsDBNull(5)?null:r.GetString(5),cardWidth=Math.Clamp(r.GetInt32(8),160,1000),cardHeight=Math.Clamp(r.GetInt32(9),160,1000),titlePosition=r.GetString(10),updatedAt=r.GetDateTime(11),albumCount=r.GetInt32(12)}; allActivities.Add(activity); if (r.GetInt64(6) <= r.GetInt32(7)) activities.Add(activity); }
        var services=new List<object>();await r.NextResultAsync(t);
        while(await r.ReadAsync(t))services.Add(new {name=r.GetString(0),link=r.IsDBNull(1)?null:r.GetString(1),companyName=r.IsDBNull(2)?null:r.GetString(2)});
        var videos=new List<object>();await r.NextResultAsync(t);
        while(await r.ReadAsync(t)) { var id=r.GetInt64(0); var company=r.GetInt64(6); var path=Path.Combine(AppContext.BaseDirectory,"intranet-video",company.ToString(),id+".mp4"); videos.Add(new {id,title=r.GetString(1),body=r.IsDBNull(2)?null:r.GetString(2),sourceUrl=r.IsDBNull(3)?null:r.GetString(3),publishAt=r.GetDateTime(4),companyName=r.IsDBNull(5)?null:r.GetString(5),companyId=company,displayLimit=r.GetInt32(8),sliderSeconds=Math.Clamp(r.GetInt32(10),1,300),displayMode=r.GetString(11),imageBase64=r.IsDBNull(12)?null:Convert.ToBase64String((byte[])r[12]),videoUrl=System.IO.File.Exists(path)?$"{Request.Scheme}://{Request.Host}{Request.PathBase}/api/intranet-public/video/{id}":null}); }
        var celebrations=new List<Dictionary<string,object?>>(); var celebrationLayouts=new Dictionary<string,object>(); await r.NextResultAsync(t);
        while(await r.ReadAsync(t)) {
            var type=r.GetString(0); var key=$"{type}:{r.GetInt64(9)}"; string[] fields; Dictionary<string,double>? positions=null;
            try { if(r.IsDBNull(12)) fields=type=="BIRTHDAY"?["name","birthday"]:["name","startDate"]; else { using var doc=JsonDocument.Parse(r.GetString(12)); var root=doc.RootElement; fields=root.ValueKind==JsonValueKind.Array ? root.Deserialize<string[]>()??[] : root.GetProperty("fields").Deserialize<string[]>()??[]; if(root.ValueKind==JsonValueKind.Object && root.TryGetProperty("positions",out var p)) positions=p.Deserialize<Dictionary<string,double>>(); } } catch(JsonException) { fields=[]; }
            var allowed=type=="BIRTHDAY"?new[]{"code","name","nickname","division","department","position","birthday"}:new[]{"code","name","nickname","division","department","position","startDate"};
            fields=fields.Where(allowed.Contains).Distinct().ToArray();
            if(!celebrationLayouts.ContainsKey(key))celebrationLayouts[key]=new {fields,positions,photoWidthPercent=r.IsDBNull(15)?22:r.GetInt32(15),photoHeightPercent=r.IsDBNull(16)?55:r.GetInt32(16),template=r.IsDBNull(10)?1:Convert.ToInt32(r.GetValue(10)),orientation=r.IsDBNull(11)?"LANDSCAPE":r.GetString(11),backgroundBase64=r.IsDBNull(13)?null:Convert.ToBase64String((byte[])r[13])};
            var item=new Dictionary<string,object?> { ["type"]=type,["layoutKey"]=key,["companyName"]=r.IsDBNull(8)?null:r.GetString(8),["photoData"]=r.IsDBNull(14)?null:Convert.ToBase64String((byte[])r[14]), ["companyId"]=r.GetInt64(9), ["employeeId"]=Convert.ToInt64(r.GetValue(17)), ["eventDate"]=r.GetDateTime(7).ToString("yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture), ["allowLike"]=r.GetBoolean(19), ["allowMessage"]=r.GetBoolean(20), ["allowImage"]=r.GetBoolean(21), ["manualPhotoData"]=r.IsDBNull(22)?null:Convert.ToBase64String((byte[])r[22]), ["cardDisplayMode"]=r.IsDBNull(23)?"AUTO":r.GetString(23) };
            var indexes=new Dictionary<string,int> { ["code"]=1,["name"]=2,["nickname"]=3,["division"]=4,["department"]=5,["position"]=6 };
            if (type is "WELCOME" or "BIRTHDAY") {
                item["templateName"] = r.IsDBNull(2) ? null : r.GetString(2);
                item["templateNickname"] = r.IsDBNull(3) ? null : r.GetString(3);
                item["templateDivision"] = r.IsDBNull(4) ? null : r.GetString(4);
                item["templateDepartment"] = r.IsDBNull(5) ? null : r.GetString(5);
                item["templatePosition"] = r.IsDBNull(6) ? null : r.GetString(6);
            }
            foreach(var field in fields) {if(indexes.TryGetValue(field,out var col))item[field]=r.IsDBNull(col)?null:r.GetString(col); else if(!r.IsDBNull(7))item[field]=r.GetDateTime(7).ToString(type=="BIRTHDAY"?"dd/MM":"dd/MM/yyyy");}
            celebrations.Add(item);
        }
        var effectiveLayout = previewJson ?? layout;
        var layoutElement=effectiveLayout is null?(JsonElement?)null:JsonSerializer.Deserialize<JsonElement>(effectiveLayout);
        string? templateHtml=null;
        if(layoutElement is { ValueKind: JsonValueKind.Object } element && element.TryGetProperty("templateMode",out var mode) && mode.GetString()=="HTML" && element.TryGetProperty("templateSelection",out var selection) && selection.ValueKind==JsonValueKind.Object && selection.TryGetProperty("revisionId",out var revision) && revision.TryGetInt64(out var revisionId)) {
            await r.DisposeAsync();
            await using var templateQuery=new SqlCommand("SELECT COMPRESS(CONVERT(varbinary(max),HtmlDocument)) FROM dbo.TDINPublicTemplateRevision WHERE RevisionID=@id",db);
            templateQuery.Parameters.Add("@id",SqlDbType.BigInt).Value=revisionId;
            if(await templateQuery.ExecuteScalarAsync(t) is byte[] bytes) {
                using var unzip=new GZipStream(new MemoryStream(bytes),CompressionMode.Decompress);
                using var reader=new StreamReader(unzip,Encoding.Unicode);
                templateHtml=await reader.ReadToEndAsync(t);
            }
        }
        return Ok(new { layout=layoutElement,templateHtml,brand=new { title=brandTitle,version=brandVersion,alertSeconds,logoBase64=brandLogo,websiteUrl,facebookUrl,youtubeUrl },news,announcements,documents,holidays,activities,allActivities,services,videos,celebrations,celebrationLayouts });
    }

    [AllowAnonymous, HttpGet("video/{id:long}"), ResponseCache(NoStore=true, Location=ResponseCacheLocation.None)]
    public async Task<IActionResult> PublicVideo(long id,CancellationToken t)
    {
        await using var db=await Open(t);
        await using var q=new SqlCommand("""
SELECT TOP(1) c.CompanyID
FROM dbo.TDINContent c JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=c.CompanyID
CROSS APPLY (SELECT TOP(1) s.Name,s.PartnerID FROM dbo.TDSTCompanySetUp s WHERE s.CompanyID=c.CompanyID AND s.OwnerType='C' AND s.IsActive=1) co
WHERE c.ContentID=@id AND EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)))=1 THEN COALESCE(@previewJson,(SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1)) ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') B WHERE B.BlockType=N'VIDEO') AND c.IsActive=1 AND c.IsDisplayed=1 AND c.TargetMode=N'ALL' AND c.ContentTypeCode=N'VIDEO' AND c.StatusCode=N'PUBLISHED' AND c.PublishAt<=SYSUTCDATETIME() AND (c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME()) AND EXISTS(SELECT 1 FROM dbo.TDADProject P JOIN dbo.TDADProjectMenu PM ON PM.ProjectID=P.ProjectID AND PM.MenuCode=N'43002' AND PM.IsActive=1 JOIN dbo.TDADMainMenu M ON M.MenuCode=PM.MenuCode AND M.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription S ON S.ProjectID=P.ProjectID AND S.CompanyID=cfg.CompanyID AND S.PartnerID=co.PartnerID AND S.IsCurrent=1 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=S.ProjectID AND PK.IsActive=1 WHERE P.ProjectCode=N'LAOO_INTRANET' AND P.IsActive=1 AND S.StatusCode IN(N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME())) AND (NULLIF(LTRIM(RTRIM(M.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature PF WHERE PF.PackageID=PK.PackageID AND PF.FeatureCode=M.FeatureCode AND PF.IsEnabled=1)))

""",db);
        q.Parameters.Add("@id",SqlDbType.BigInt).Value=id;
        q.Parameters.Add("@previewJson",SqlDbType.NVarChar,-1).Value=DBNull.Value;
        var company=await q.ExecuteScalarAsync(t); if(company is null)return NotFound();
        var path=Path.Combine(AppContext.BaseDirectory,"intranet-video",Convert.ToInt64(company).ToString(),id+".mp4");
        return System.IO.File.Exists(path)?PhysicalFile(path,"video/mp4",enableRangeProcessing:true):NotFound();
    }

    [AllowAnonymous, HttpGet("activity/{id:long}/album"), ResponseCache(NoStore=true, Location=ResponseCacheLocation.None)]
    public async Task<IActionResult> ActivityAlbum(long id, [FromQuery] bool preview, CancellationToken t)
    {
        await using var db=await Open(t);
        if(preview && (!Scope(out _,out _) || !await CompanyMenuAccess.IsAllowedAsync(db,User,"43001","VIEW",t)))return Forbid();
        await using var q=new SqlCommand("""
SELECT a.ImageData
FROM dbo.TDINContent c JOIN dbo.TDINActivityAlbumImage a ON a.CompanyID=c.CompanyID AND a.ContentID=c.ContentID JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=c.CompanyID
CROSS APPLY (SELECT TOP(1) s.Name,s.PartnerID FROM dbo.TDSTCompanySetUp s WHERE s.CompanyID=c.CompanyID AND s.OwnerType='C' AND s.IsActive=1) co
WHERE (@preview=1 OR EXISTS(SELECT 1 FROM dbo.TDINPublicLayout L CROSS APPLY OPENJSON(CASE WHEN ISJSON(L.PublishedJson)=1 THEN L.PublishedJson ELSE N'{}' END,N'$.blocks') WITH (BlockType nvarchar(20) N'$.type') B WHERE L.LayoutID=1 AND B.BlockType=N'ACTIVITY')) AND c.ContentID=@id AND c.IsActive=1 AND c.IsDisplayed=1 AND c.TargetMode=N'ALL' AND c.ContentTypeCode=N'ACTIVITY' AND c.StatusCode=N'PUBLISHED' AND c.PublishAt<=SYSUTCDATETIME() AND (c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME()) AND EXISTS(SELECT 1 FROM dbo.TDADProject P JOIN dbo.TDADProjectMenu PM ON PM.ProjectID=P.ProjectID AND PM.MenuCode=N'43002' AND PM.IsActive=1 JOIN dbo.TDADMainMenu M ON M.MenuCode=PM.MenuCode AND M.IsActive=1 JOIN dbo.TDADCompanyProjectSubscription S ON S.ProjectID=P.ProjectID AND S.CompanyID=cfg.CompanyID AND S.PartnerID=co.PartnerID AND S.IsCurrent=1 JOIN dbo.TDADProjectPackage PK ON PK.PackageID=S.PackageID AND PK.ProjectID=S.ProjectID AND PK.IsActive=1 WHERE P.ProjectCode=N'LAOO_INTRANET' AND P.IsActive=1 AND S.StatusCode IN(N'ACTIVE',N'TRIAL') AND S.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (S.ExpireDate IS NULL OR S.ExpireDate>=CONVERT(date,SYSUTCDATETIME())) AND (NULLIF(LTRIM(RTRIM(M.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature PF WHERE PF.PackageID=PK.PackageID AND PF.FeatureCode=M.FeatureCode AND PF.IsEnabled=1)))
ORDER BY a.ActivityAlbumImageID;
""",db);
        q.Parameters.Add("@id",SqlDbType.BigInt).Value=id;
        q.Parameters.Add("@preview",SqlDbType.Bit).Value=preview;
        var images=new List<string>(); await using var r=await q.ExecuteReaderAsync(t);
        while(await r.ReadAsync(t)) if(!r.IsDBNull(0)) images.Add(Convert.ToBase64String((byte[])r[0]));
        return Ok(images);
    }

    [Authorize, HttpGet("admin")]
    public async Task<IActionResult> Admin(CancellationToken t)
    {
        if(!Scope(out var co,out _))return Forbid();await using var db=await Open(t);
        if(!await CompanyMenuAccess.IsAllowedAsync(db,User,"43001","VIEW",t))return Forbid();
        var canEdit=await CompanyMenuAccess.IsAllowedAsync(db,User,"43001","EDIT",t);
        var newsView=await CompanyMenuAccess.IsAllowedAsync(db,User,"43002","VIEW",t);
        var holidayView=await CompanyMenuAccess.IsAllowedAsync(db,User,"43006","VIEW",t);
        var newsEdit=canEdit && newsView && await CompanyMenuAccess.IsAllowedAsync(db,User,"43002","EDIT",t);
        var holidayEdit=canEdit && holidayView && await CompanyMenuAccess.IsAllowedAsync(db,User,"43006","EDIT",t);
        await using var q=new SqlCommand("""
SELECT DraftJson,PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1;
SELECT ContentID,Title,StatusCode,TargetMode,AllowPublicIntranet FROM dbo.TDINContent WHERE @newsView=1 AND CompanyID=@co AND IsActive=1 AND ContentTypeCode IN(N'NEWS',N'ACTIVITY') ORDER BY PublishAt DESC,ContentID DESC;
SELECT AnnualHolidayID,HolidayName,HolidayDate,AllowPublicIntranet FROM dbo.TDINAnnualHoliday WHERE @holidayView=1 AND CompanyID=@co AND IsActive=1 ORDER BY HolidayDate DESC,AnnualHolidayID DESC;
""",db);q.Parameters.Add("@co",SqlDbType.BigInt).Value=co;q.Parameters.Add("@newsView",SqlDbType.Bit).Value=newsView;q.Parameters.Add("@holidayView",SqlDbType.Bit).Value=holidayView;
        await using var r=await q.ExecuteReaderAsync(t);string? draft=null,published=null;if(await r.ReadAsync(t)){draft=r.IsDBNull(0)?null:r.GetString(0);published=r.IsDBNull(1)?null:r.GetString(1);}
        var news=new List<object>();await r.NextResultAsync(t);while(await r.ReadAsync(t))news.Add(new {id=r.GetInt64(0),title=r.GetString(1),status=r.GetString(2),target=r.GetString(3),isPublic=r.GetBoolean(4)});
        var holidays=new List<object>();await r.NextResultAsync(t);while(await r.ReadAsync(t))holidays.Add(new {id=r.GetInt64(0),title=r.GetString(1),date=r.GetDateTime(2).ToString("yyyy-MM-dd"),isPublic=r.GetBoolean(3)});
        return Ok(new {draft=draft is null?(JsonElement?)null:JsonSerializer.Deserialize<JsonElement>(draft),published=published is null?(JsonElement?)null:JsonSerializer.Deserialize<JsonElement>(published),canEdit,newsEdit,holidayEdit,news,holidays});
    }

    [Authorize, HttpPut("draft")]
    public async Task<IActionResult> Draft(PublicLayoutInput input,CancellationToken t)
    {
        if(!Valid(input))return BadRequest(new {message="รูปแบบ Template ไม่ถูกต้อง"});if(!Scope(out var co,out var user))return Forbid();await using var db=await Open(t);
        if(!await CompanyMenuAccess.IsAllowedAsync(db,User,"43001","EDIT",t))return Forbid();
        if(!await TemplateExists(db,input.TemplateSelection,input.TemplateMode,t))return BadRequest(new {message="ไม่พบรุ่นต้นแบบที่เลือก"});
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(t);
        await using var q=new SqlCommand("""
UPDATE dbo.TDINPublicLayout WITH(UPDLOCK,SERIALIZABLE) SET DraftJson=@json,UpdatedAt=SYSUTCDATETIME(),UpdatedBy=@user,UpdatedCompanyID=@co WHERE LayoutID=1;
IF @@ROWCOUNT=0 INSERT dbo.TDINPublicLayout(LayoutID,DraftJson,UpdatedBy,UpdatedCompanyID) VALUES(1,@json,@user,@co);
""",db,tx);q.Parameters.Add("@json",SqlDbType.NVarChar,-1).Value=JsonSerializer.Serialize(input,new JsonSerializerOptions(JsonSerializerDefaults.Web));q.Parameters.Add("@user",SqlDbType.BigInt).Value=user;q.Parameters.Add("@co",SqlDbType.BigInt).Value=co;await q.ExecuteNonQueryAsync(t);await tx.CommitAsync(t);return NoContent();
    }

    [Authorize, HttpPost("publish")]
    public async Task<IActionResult> Publish(CancellationToken t)
    {
        if(!Scope(out var co,out var user))return Forbid();await using var db=await Open(t);if(!await CompanyMenuAccess.IsAllowedAsync(db,User,"43001","EDIT",t))return Forbid();
        await using var q=new SqlCommand("UPDATE dbo.TDINPublicLayout SET PublishedJson=DraftJson,UpdatedAt=SYSUTCDATETIME(),UpdatedBy=@user,UpdatedCompanyID=@co WHERE LayoutID=1 AND DraftJson IS NOT NULL; SELECT @@ROWCOUNT",db);q.Parameters.Add("@user",SqlDbType.BigInt).Value=user;q.Parameters.Add("@co",SqlDbType.BigInt).Value=co;
        return Convert.ToInt32(await q.ExecuteScalarAsync(t))==1?NoContent():Conflict(new {message="กรุณาบันทึกฉบับร่างก่อนเผยแพร่"});
    }

    [Authorize, HttpPut("visibility/{kind}/{id:long}")]
    public async Task<IActionResult> Visibility(string kind,long id,PublicVisibilityInput input,CancellationToken t)
    {
        if(!Scope(out var co,out var user))return Forbid();await using var db=await Open(t);
        if(!await CompanyMenuAccess.IsAllowedAsync(db,User,"43001","EDIT",t))return Forbid();
        var menu=kind switch {"news"=>"43002","holiday"=>"43006",_=>null};if(menu is null)return NotFound();
        if(!await CompanyMenuAccess.IsAllowedAsync(db,User,menu,"VIEW",t) || !await CompanyMenuAccess.IsAllowedAsync(db,User,menu,"EDIT",t))return Forbid();
        var sql=kind=="news"?"UPDATE dbo.TDINContent SET AllowPublicIntranet=@public,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@co AND ContentID=@id AND ContentTypeCode IN(N'NEWS',N'ACTIVITY') AND IsActive=1 AND (TargetMode=N'ALL' OR @public=0); SELECT @@ROWCOUNT":"UPDATE dbo.TDINAnnualHoliday SET AllowPublicIntranet=@public,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@co AND AnnualHolidayID=@id AND IsActive=1; SELECT @@ROWCOUNT";
        await using var q=new SqlCommand(sql,db);q.Parameters.Add("@public",SqlDbType.Bit).Value=input.IsPublic;q.Parameters.Add("@co",SqlDbType.BigInt).Value=co;q.Parameters.Add("@id",SqlDbType.BigInt).Value=id;q.Parameters.Add("@user",SqlDbType.BigInt).Value=user;
        return Convert.ToInt32(await q.ExecuteScalarAsync(t))==1?NoContent():NotFound();
    }
}
