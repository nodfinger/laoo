using System.Reflection;
using LaooIntranetModule.Controllers;
using System.Security.Claims;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

var validator=typeof(IntranetPublicLayoutController).GetMethod("Valid",BindingFlags.NonPublic|BindingFlags.Static)!;
bool Valid(PublicLayoutInput input)=>(bool)validator.Invoke(null,[input])!;
void Check(bool actual,bool expected,string name){if(actual!=expected)throw new Exception($"Layout validation failed: {name}");}
Check(Valid(new(1,[new("NEWS","MAIN","CARD")])),true,"single column");
Check(Valid(new(2,[new("NEWS","MAIN","SLIDER"),new("HOLIDAYS","SIDE",null)])),true,"two columns");
Check(Valid(new(3,[new("HOLIDAYS","SIDE",null)])),true,"sidebar left");
Check(Valid(new(1,[new("NEWS","SIDE","CARD")])),false,"sidebar in single column");
Check(Valid(new(2,[new("NEWS","MAIN","CARD"),new("NEWS","SIDE","SLIDER")])),false,"duplicate type");
Check(Valid(new(2,[new("NEWS","MAIN","SCRIPT")])),false,"unknown mode");
Check(Valid(new(4,[])),false,"unknown template");
Check(Valid(new(2,[null!])),false,"null block");
Console.WriteLine("Public Intranet layout validation passed.");

if(args.Length>0)
{
    var config=new ConfigurationBuilder().AddJsonFile(Path.Combine(args[0],"laoo_api","local.json")).Build();
    await using var db=new SqlConnection(config.GetConnectionString("LaooDatabase"));await db.OpenAsync();
    await using var lookup=new SqlCommand("SELECT TOP(1) u.UserID,u.CompanyID,c.PartnerID FROM dbo.TDADUser u JOIN dbo.TDSTCompanySetUp c ON c.CompanyID=u.CompanyID AND c.IsActive=1 AND c.OwnerType='C' WHERE u.Username=N'p' AND u.IsActive=1",db);
    await using var reader=await lookup.ExecuteReaderAsync();
    if(!await reader.ReadAsync()) throw new Exception("Test user or company is unavailable.");
    var user=Convert.ToInt64(reader[0]);var company=Convert.ToInt64(reader[1]);var partner=Convert.ToInt64(reader[2]);
    var controller=new IntranetPublicLayoutController(config){ControllerContext=new ControllerContext{HttpContext=new DefaultHttpContext()}};
    controller.HttpContext.User=new ClaimsPrincipal(new ClaimsIdentity([
        new Claim("user_type","COMPANY_USER"),new Claim("user_id",user.ToString()),
        new Claim("company_id",company.ToString()),new Claim("partner_id",partner.ToString())],"test"));
    var admin=await controller.Admin(CancellationToken.None);
    if(admin is not OkObjectResult)throw new Exception($"Admin read returned {admin.GetType().Name}; check user permissions.");
    var adminData=((OkObjectResult)admin).Value!;
    foreach(var name in new[]{"canEdit","newsEdit","holidayEdit"})
        Console.WriteLine($"{name}={adminData.GetType().GetProperty(name)!.GetValue(adminData)}");
    var existingSettings=new IntranetController(config){ControllerContext=new ControllerContext{HttpContext=new DefaultHttpContext()}};
    existingSettings.HttpContext.User=controller.HttpContext.User;
    if(await existingSettings.Settings(CancellationToken.None) is not OkObjectResult)throw new Exception("Existing Intranet settings read failed.");
    if(await existingSettings.Options(CancellationToken.None) is not OkObjectResult)throw new Exception("Existing Intranet settings options read failed.");
    var invalid=await controller.Draft(new PublicLayoutInput(1,[new("NEWS","SIDE","CARD")]),CancellationToken.None);
    if(invalid is not BadRequestObjectResult)throw new Exception("Invalid draft must be rejected.");
    var publicResult=await controller.Public(CancellationToken.None);
    if(publicResult is not OkObjectResult)throw new Exception("Public layout read failed.");
    controller.HttpContext.User=new ClaimsPrincipal(new ClaimsIdentity([
        new Claim("user_type","COMPANY_USER"),new Claim("user_id",user.ToString()),
        new Claim("company_id",long.MaxValue.ToString()),new Claim("partner_id",partner.ToString())],"test"));
    if(await controller.Admin(CancellationToken.None) is not ForbidResult)throw new Exception("Cross-company admin must be forbidden.");
    Console.WriteLine("Authorized admin and public reads passed without changing application data.");
}
