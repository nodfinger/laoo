using System.Security.Claims;
using System.Text.Json;
using LaooApi.Controllers;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

var config = new ConfigurationBuilder().AddJsonFile(Path.GetFullPath("laoo_api/local.json")).Build();
await using var db = new SqlConnection(config.GetConnectionString("LaooDatabase"));
await db.OpenAsync();
if (args.Contains("--queue-access"))
{
    await PurchasingQueueAccessChecks.Run(config,db);
    return;
}
await using var query = new SqlCommand("""
SELECT R.RequestID,R.CompanyID,R.RequesterUserID,C.PartnerID,R.StatusCode
FROM dbo.TDAPPurchaseRequest R JOIN dbo.TDSTCompanySetUp C ON C.CompanyID=R.CompanyID AND C.IsActive=1
WHERE R.RequestNo=N'PR26110001' AND R.StatusCode=N'DRAFT'
AND EXISTS(SELECT 1 FROM dbo.TDSTMenuApprovalAssignment A WHERE A.CompanyID=R.CompanyID AND A.MenuCode=N'69002')
""",db);
await using var reader = await query.ExecuteReaderAsync();
if (!await reader.ReadAsync()) throw new Exception("ไม่พบเอกสารแบบร่างและการกำหนดสายสำหรับ reproducer");
var id=reader.GetInt64(0);var company=reader.GetInt64(1);var user=reader.GetInt64(2);var partner=reader.GetInt64(3);
await reader.CloseAsync();
var controller=new PurchaseApprovalController(config,null!) {ControllerContext=new ControllerContext {HttpContext=new DefaultHttpContext {User=new ClaimsPrincipal(new ClaimsIdentity(new[] {
 new Claim("user_type","COMPANY_USER"),new Claim("user_id",user.ToString()),new Claim("company_id",company.ToString()),new Claim("partner_id",partner.ToString())},"Test"))}}};
var result=await controller.Timeline(id,default);
if(result is not OkObjectResult ok) throw new Exception($"Timeline returned {result.GetType().Name}");
var data=JsonSerializer.SerializeToElement(ok.Value);
var steps=data.GetProperty("steps");var future=data.GetProperty("futureSegments");
await using var patternQuery = new SqlCommand("SELECT C.PatternName FROM dbo.TDSTMenuApprovalAssignment A JOIN dbo.TDSTApprovalPatternCatalog C ON C.CompanyID=A.CompanyID AND C.PatternCode=A.PatternCode WHERE A.CompanyID=@company AND A.MenuCode=N'69002'", db);
patternQuery.Parameters.AddWithValue("@company", company);
var expectedPattern = (string?)await patternQuery.ExecuteScalarAsync();
if (data.GetProperty("patternName").GetString() != expectedPattern) throw new Exception("Timeline approval pattern does not match configured pattern.");
Console.WriteLine("Approval pattern matches menu configuration.");
Console.WriteLine($"DRAFT timeline: steps={steps.GetArrayLength()}, future={future.GetArrayLength()}");
var preview=await controller.Preview(id,null,default);
Console.WriteLine($"Preview result: {JsonSerializer.Serialize(preview is ObjectResult o ? o.Value : preview.GetType().Name)}");
if(steps.GetArrayLength()+future.GetArrayLength()==0) throw new Exception("Draft with configured approval shows no approval route.");
