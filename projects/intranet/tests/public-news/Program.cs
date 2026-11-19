using System.Security.Claims;
using System.Text.Json;
using System.Reflection;
using LaooIntranetModule.Controllers;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

if (args.Length != 1) throw new ArgumentException("Pass the directory containing laoo_api/local.json.");
var validLayout = typeof(IntranetPublicLayoutController).GetMethod("Valid", BindingFlags.Static | BindingFlags.NonPublic)!;
foreach (var type in new[] { "DOCUMENT", "HOLIDAYS", "ANNOUNCEMENT", "SERVICES" })
    foreach (var mode in new string?[] { null, "LIST", "CARD" })
        if (!(bool)validLayout.Invoke(null, [new PublicLayoutInput(1, [new PublicBlock(type, "MAIN", mode)])])!)
            throw new Exception($"Layout rejected {type}/{mode}.");
if ((bool)validLayout.Invoke(null, [new PublicLayoutInput(1, [new PublicBlock("DOCUMENT", "MAIN", "SLIDER")])])!)
    throw new Exception("Invalid document layout mode accepted.");
var resolveStatus = typeof(IntranetController).GetMethod("ResolveSavedContentStatus", BindingFlags.Static | BindingFlags.NonPublic)!;
string SavedStatus(string? previous, string? oldType, string type, bool approval, bool videoPending, bool submit) => (string)resolveStatus.Invoke(null, [previous, oldType, type, approval, videoPending, submit])!;
if (SavedStatus("PUBLISHED", "NEWS", "NEWS", true, false, false) != "PUBLISHED") throw new Exception("Editing a published item lost its status.");
if (SavedStatus("PUBLISHED", "NEWS", "DOCUMENT", true, false, false) != "DRAFT") throw new Exception("Changing type must require approval again.");
if (SavedStatus("PENDING_APPROVAL", "NEWS", "NEWS", true, false, false) != "PENDING_APPROVAL") throw new Exception("Pending item lost its status.");
if (SavedStatus(null, null, "NEWS", true, false, false) != "DRAFT" || SavedStatus("DRAFT", "NEWS", "NEWS", true, false, true) != "PENDING_APPROVAL") throw new Exception("Draft submission status is incorrect.");
var config = new ConfigurationBuilder().AddJsonFile(Path.Combine(args[0], "laoo_api", "local.json")).Build();
await using var db = new SqlConnection(config.GetConnectionString("LaooDatabase"));
await db.OpenAsync();
await using var userQuery = new SqlCommand("SELECT TOP(1) u.UserID,u.CompanyID,c.PartnerID FROM dbo.TDADUser u JOIN dbo.TDSTCompanySetUp c ON c.CompanyID=u.CompanyID AND c.OwnerType='C' AND c.IsActive=1 WHERE u.Username=N'p' AND u.IsActive=1", db);
await using var userReader = await userQuery.ExecuteReaderAsync();
if (!await userReader.ReadAsync()) throw new Exception("Test user is unavailable.");
var user = Convert.ToInt64(userReader[0]); var company = Convert.ToInt64(userReader[1]); var partner = Convert.ToInt64(userReader[2]);
await userReader.DisposeAsync();
var controller = new IntranetPublicLayoutController(config) { ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() } };
controller.HttpContext.User = new ClaimsPrincipal(new ClaimsIdentity([
    new Claim("user_type", "COMPANY_USER"), new Claim("user_id", user.ToString()),
    new Claim("company_id", company.ToString()), new Claim("partner_id", partner.ToString())], "test"));
if (await controller.Admin(CancellationToken.None) is not OkObjectResult) throw new Exception("Layout editor could not load existing data.");
var contentController = new IntranetController(config) { ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext { User = controller.HttpContext.User } } };
await using (var adminQuery = new SqlCommand("SELECT TOP(1) UserID FROM dbo.TDADUser WHERE CompanyID=@co AND IsActive=1 AND IsCompanyAdmin=1", db)) {
    adminQuery.Parameters.AddWithValue("@co",company);
    var admin=await adminQuery.ExecuteScalarAsync();
    if(admin is not null) {
        contentController.HttpContext.User = new ClaimsPrincipal(new ClaimsIdentity([new Claim("user_type", "COMPANY_USER"), new Claim("user_id", admin.ToString()!), new Claim("company_id", company.ToString()), new Claim("partner_id", partner.ToString())], "test"));
        var result=await contentController.BirthdayCards(null,null,null,null,1,10,CancellationToken.None);
        if(result is not OkObjectResult birthdayOk) throw new Exception("Birthday card list unavailable for company admin");
        var birthdayData=JsonSerializer.SerializeToElement(birthdayOk.Value);
        foreach(var item in birthdayData.GetProperty("items").EnumerateArray())
            if(!item.TryGetProperty("position",out _)) throw new Exception("Birthday card position missing");
        var welcomeResult=await contentController.WelcomeCards(null,"11",2026,null,null,1,10,CancellationToken.None);
        if(welcomeResult is not OkObjectResult welcomeOk) throw new Exception("Welcome card list unavailable for company admin");
        foreach(var item in JsonSerializer.SerializeToElement(welcomeOk.Value).GetProperty("items").EnumerateArray()) {
            var date=item.GetProperty("startDate").GetString();
            if(date is null || !date.StartsWith("2026-11-")) throw new Exception("Welcome start date filter failed");
        }
        Console.WriteLine("Birthday card list available to company admin.");
    }
}
contentController.HttpContext.User = controller.HttpContext.User;
foreach (var contentType in new[] { "ANNOUNCEMENT", "DOCUMENT", "NEWS", "ACTIVITY", "VIDEO" }) {
    var contentResult = await contentController.Contents(null, null, null, 1, 2, contentType, CancellationToken.None);
    if (contentResult is not OkObjectResult contentOk) throw new Exception("Content type filter request failed.");
    var contentData = JsonSerializer.SerializeToElement(contentOk.Value);
    foreach (var item in contentData.GetProperty("items").EnumerateArray())
        if (item.GetProperty("type").GetString() != contentType) throw new Exception("Content type filter returned a different type.");
    await using var countQuery = new SqlCommand("SELECT COUNT(*) FROM dbo.TDINContent WHERE CompanyID=@co AND IsActive=1 AND ContentTypeCode=@type", db);
    countQuery.Parameters.AddWithValue("@co", company); countQuery.Parameters.AddWithValue("@type", contentType);
    if (contentData.GetProperty("total").GetInt32() != Convert.ToInt32(await countQuery.ExecuteScalarAsync())) throw new Exception("Content type filter count was incorrect.");
}
async Task<JsonElement> Preview(List<PublicBlock> blocks)
{
    var result = await controller.Preview(new PublicLayoutInput(1, blocks), CancellationToken.None);
    if (result is not OkObjectResult ok) throw new Exception($"Preview failed: {result.GetType().Name}");
    return JsonSerializer.SerializeToElement(ok.Value);
}
var withoutNews = await Preview([new("HOLIDAYS", "MAIN", null, 1, 4)]);
await using (var expectedHoliday = new SqlCommand("SELECT COUNT(*) FROM dbo.TDINAnnualHoliday WHERE CompanyID=@co AND IsActive=1 AND HolidayDate>=CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'SE Asia Standard Time')", db)) {
    expectedHoliday.Parameters.AddWithValue("@co", company);
    var expected = Convert.ToInt32(await expectedHoliday.ExecuteScalarAsync());
    var actual = withoutNews.GetProperty("holidays").EnumerateArray().Count(h => h.GetProperty("companyId").GetInt64() == company);
    if (expected > 0 && actual != expected) throw new Exception($"Expected {expected} upcoming holidays, got {actual}.");
}
if (withoutNews.GetProperty("news").GetArrayLength() != 0) throw new Exception("News leaked when the preview has no news block.");
var thaiToday = DateOnly.FromDateTime(DateTime.UtcNow.AddHours(7));
foreach (var holiday in withoutNews.GetProperty("holidays").EnumerateArray())
{
    if (!DateOnly.TryParseExact(holiday.GetProperty("date").GetString(), "yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out var parsedHoliday) || parsedHoliday.Year > thaiToday.Year + 100) throw new Exception("Holiday date must use the Gregorian year.");
    if (parsedHoliday < thaiToday) throw new Exception("A past holiday was returned.");
    if (!holiday.TryGetProperty("companyId", out _) || !holiday.TryGetProperty("branchCount", out _)) throw new Exception("Holiday grouping metadata is missing.");
}
var activityPreview = await Preview([new("ACTIVITY", "MAIN", "ALBUM", 2, 1)]);
foreach (var activity in activityPreview.GetProperty("activities").EnumerateArray()) {
    if (activity.GetProperty("cardWidth").GetInt32() is < 160 or > 1000 || activity.GetProperty("cardHeight").GetInt32() is < 160 or > 1000 || activity.GetProperty("titlePosition").GetString() is not ("TOP" or "BOTTOM" or "NONE"))
        throw new Exception("Invalid activity card configuration.");
}
var withNews = await Preview([new("NEWS", "MAIN", "CARD", 3, 1)]);
var slider = await Preview([new("NEWS", "MAIN", "SLIDER", 3, 1, Height: 360, HeaderEnabled: true, HeaderText: "Plus-News", HeaderBackground: "#E42D44", HeaderForeground: "#FFFFFF", ShowTextOverlay: true), new("LOGIN", "MAIN", null, 1, null, "TOP")]);
var draftBlock = slider.GetProperty("layout").GetProperty("blocks")[0];
if (draftBlock.GetProperty("type").GetString() != "NEWS" || draftBlock.GetProperty("mode").GetString() != "SLIDER" || draftBlock.GetProperty("width").GetInt32() != 3 || draftBlock.GetProperty("column").GetInt32() != 1)
    throw new Exception("Preview did not return the requested draft layout.");
if (draftBlock.GetProperty("height").GetInt32() != 360 || slider.GetProperty("layout").GetProperty("blocks")[1].GetProperty("position").GetString() != "TOP") throw new Exception("Layout settings were not retained.");
if (!draftBlock.GetProperty("headerEnabled").GetBoolean() || draftBlock.GetProperty("headerText").GetString() != "Plus-News" || draftBlock.GetProperty("headerBackground").GetString() != "#E42D44" || draftBlock.GetProperty("headerForeground").GetString() != "#FFFFFF") throw new Exception("Header settings were not retained.");
if (!draftBlock.GetProperty("showTextOverlay").GetBoolean()) throw new Exception("Overlay setting was not retained.");
var settings = new PublicPageSettings(true, true, [new("One", 15), new("Two", 24), new("Three", 16)], "#F5F8F6", "#20312B", "#147955", "#FFFFFF", "IT Help", 18, "#ABCDEF", "#123456", 100);
var settingsResult = await controller.Preview(new PublicLayoutInput(1, [new("NEWS", "MAIN", "CARD", 3, 1)], settings), CancellationToken.None);
if (settingsResult is not OkObjectResult settingsOk) throw new Exception("Page settings preview failed.");
var settingsJson = JsonSerializer.SerializeToElement(settingsOk.Value).GetProperty("layout").GetProperty("settings");
if (!settingsJson.GetProperty("showTopBar").GetBoolean() || !settingsJson.GetProperty("showMessage").GetBoolean() || settingsJson.GetProperty("messageLines")[1].GetProperty("size").GetInt32() != 24 || settingsJson.GetProperty("buttonColor").GetString() != "#147955") throw new Exception("Page settings were not retained.");
if (settingsJson.GetProperty("topText").GetString() != "IT Help" || settingsJson.GetProperty("topTextSize").GetInt32() != 18 || settingsJson.GetProperty("topBackgroundColor").GetString() != "#ABCDEF" || settingsJson.GetProperty("topTextColor").GetString() != "#123456") throw new Exception("Top bar settings were not retained.");
if (settingsJson.GetProperty("topBarHeight").GetInt32() != 100) throw new Exception("Top bar height was not retained.");
var invalidSettings = settings with { ButtonColor = "red" };
if (await controller.Preview(new PublicLayoutInput(1, [new("NEWS", "MAIN", "CARD", 3, 1)], invalidSettings), CancellationToken.None) is not BadRequestResult) throw new Exception("Invalid page color was accepted.");
var firstIds = withNews.GetProperty("news").EnumerateArray().Select(x => x.GetProperty("id").GetInt64()).ToArray();
foreach (var newsItem in withNews.GetProperty("news").EnumerateArray())
    if (newsItem.GetProperty("sliderSeconds").GetInt32() is < 1 or > 300) throw new Exception("Invalid news interval.");
var sliderIds = slider.GetProperty("news").EnumerateArray().Select(x => x.GetProperty("id").GetInt64()).ToArray();
if (!firstIds.SequenceEqual(sliderIds)) throw new Exception("Changing presentation changed the news selection.");
var companyCounts = new Dictionary<long, (int Count, int Limit)>();
foreach (var id in firstIds)
{
    await using var check = new SqlCommand("""
SELECT c.CompanyID,
 COALESCE(TRY_CONVERT(int,JSON_VALUE(CASE WHEN ISJSON(cfg.ContentTypeSettingsJson)=1 THEN cfg.ContentTypeSettingsJson ELSE N'{}' END,N'$.NEWS.limit')),10),
 (SELECT COUNT_BIG(*) FROM dbo.TDINContent newer WHERE newer.CompanyID=c.CompanyID AND newer.ContentTypeCode=N'NEWS'
  AND newer.IsActive=1 AND newer.IsDisplayed=1 AND newer.TargetMode=N'ALL' AND newer.StatusCode=N'PUBLISHED'
  AND newer.PublishAt<=SYSUTCDATETIME() AND (newer.ExpireAt IS NULL OR newer.ExpireAt>SYSUTCDATETIME())
  AND (newer.PublishAt>c.PublishAt OR (newer.PublishAt=c.PublishAt AND newer.ContentID>c.ContentID)))
FROM dbo.TDINContent c
JOIN dbo.TDSTCompanySetUp co ON co.CompanyID=c.CompanyID AND co.OwnerType='C' AND co.IsActive=1
JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=c.CompanyID
WHERE c.ContentID=@id AND c.ContentTypeCode=N'NEWS' AND c.IsActive=1 AND c.IsDisplayed=1
 AND c.TargetMode=N'ALL' AND c.StatusCode=N'PUBLISHED' AND c.PublishAt<=SYSUTCDATETIME()
 AND (c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME())
 AND EXISTS(SELECT 1 FROM dbo.TDADProject p JOIN dbo.TDADProjectMenu pm ON pm.ProjectID=p.ProjectID AND pm.MenuCode=N'43002' AND pm.IsActive=1
 JOIN dbo.TDADMainMenu m ON m.MenuCode=pm.MenuCode AND m.IsActive=1
 JOIN dbo.TDADCompanyProjectSubscription s ON s.ProjectID=p.ProjectID AND s.CompanyID=c.CompanyID AND s.PartnerID=co.PartnerID AND s.IsCurrent=1
 JOIN dbo.TDADProjectPackage pk ON pk.PackageID=s.PackageID AND pk.ProjectID=s.ProjectID AND pk.IsActive=1
 WHERE p.ProjectCode=N'LAOO_INTRANET' AND p.IsActive=1 AND s.StatusCode IN(N'ACTIVE',N'TRIAL')
 AND s.StartDate<=CONVERT(date,SYSUTCDATETIME()) AND (s.ExpireDate IS NULL OR s.ExpireDate>=CONVERT(date,SYSUTCDATETIME()))
 AND (NULLIF(LTRIM(RTRIM(m.FeatureCode)),N'') IS NULL OR EXISTS(SELECT 1 FROM dbo.TDADProjectPackageFeature f WHERE f.PackageID=pk.PackageID AND f.FeatureCode=m.FeatureCode AND f.IsEnabled=1)))
""", db);
    check.Parameters.AddWithValue("@id", id);
    await using var item = await check.ExecuteReaderAsync();
    if (!await item.ReadAsync()) throw new Exception("A returned news item did not pass the public eligibility rules.");
    var itemCompany = item.GetInt64(0); var limit = item.GetInt32(1); var newerCount = item.GetInt64(2);
    if (newerCount >= limit) throw new Exception("A news item fell outside its company's latest-item limit.");
    var count = companyCounts.GetValueOrDefault(itemCompany).Count + 1;
    companyCounts[itemCompany] = (count, limit);
    if (count > limit) throw new Exception("A company's news exceeded its configured limit.");
}
var published = await controller.Public(CancellationToken.None);
if (published is not OkObjectResult publicOk) throw new Exception("Public layout failed.");
var publicData = JsonSerializer.SerializeToElement(publicOk.Value);
await using var logoQuery = new SqlCommand("SELECT TOP(1) L.ImageData FROM dbo.TDSTCompanySetUp S LEFT JOIN dbo.TDSTCompanyLogo L ON L.CompanyID=S.CompanyID WHERE S.OwnerType='C' AND S.IsActive=1 ORDER BY S.CompanyID", db);
var logoValue = await logoQuery.ExecuteScalarAsync();
var actualLogo = publicData.GetProperty("brand").GetProperty("logoBase64");
if (logoValue is byte[] bytes ? actualLogo.GetString() != Convert.ToBase64String(bytes) : actualLogo.ValueKind != JsonValueKind.Null) throw new Exception("Company logo does not match setup.");
await using var alertQuery = new SqlCommand("SELECT TOP(1) TimeAlert FROM dbo.TDSTCompanySetUp WHERE OwnerType='C' AND IsActive=1 ORDER BY CompanyID", db);
var alertValue = await alertQuery.ExecuteScalarAsync();
if (alertValue is not null and not DBNull && publicData.GetProperty("brand").GetProperty("alertSeconds").GetInt32() != Math.Clamp(Convert.ToInt32(alertValue), 1, 3600)) throw new Exception("Alert duration does not match setup.");
await using var layoutQuery = new SqlCommand("SELECT PublishedJson FROM dbo.TDINPublicLayout WHERE LayoutID=1", db);
var publishedJson = await layoutQuery.ExecuteScalarAsync();
var actualLayout = publicData.GetProperty("layout");
if (publishedJson is null or DBNull) { if (actualLayout.ValueKind != JsonValueKind.Null) throw new Exception("Unexpected published layout."); }
else if (actualLayout.GetRawText() != JsonDocument.Parse((string)publishedJson).RootElement.GetRawText()) throw new Exception("Public page did not use the published layout.");
var publishedNews = publicData.GetProperty("news").EnumerateArray().Select(x => x.GetProperty("id").GetInt64()).ToArray();
var includesNews = actualLayout.ValueKind == JsonValueKind.Object && actualLayout.GetProperty("blocks").EnumerateArray().Any(x => x.GetProperty("type").GetString() == "NEWS");
if (includesNews ? !publishedNews.SequenceEqual(firstIds) : publishedNews.Length != 0)
    throw new Exception("Public news did not follow the published layout.");
Console.WriteLine($"Public news checks passed; {firstIds.Length} eligible item(s) in the preview. No data changed.");
