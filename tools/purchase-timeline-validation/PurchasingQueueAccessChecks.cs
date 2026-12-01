using System.Security.Claims;
using Laoo.Shared.Contracts;
using LaooApi.Controllers;
using LaooPurchasingModule.Controllers;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

internal static class PurchasingQueueAccessChecks
{
    public static async Task Run(IConfiguration config, SqlConnection db)
    {
        using var q = new SqlCommand("""
            SELECT U.CompanyID,U.UserID,C.PartnerID,R.RequestID,R.StatusCode,
                   dbo.LaooMenuDataAccessAllowed(U.CompanyID,U.UserID,R.RequesterUserID,N'69002',N'VIEW'),
                   dbo.LaooMenuDataAccessAllowed(U.CompanyID,U.UserID,R.RequesterUserID,N'69002',N'EDIT'),
                   (SELECT ScreenType FROM dbo.TDADMainMenu WHERE MenuCode='69003' AND IsActive=1)
            FROM dbo.TDADUser U JOIN dbo.TDAPPurchaseRequest R ON R.CompanyID=U.CompanyID
            CROSS APPLY (SELECT TOP(1) PartnerID FROM dbo.TDSTCompanySetUp WHERE CompanyID=U.CompanyID AND IsActive=1) C
            WHERE U.IsActive=1
            """, db);
        var cases = new List<(long Company,long User,long Partner,long Doc,bool Approved,bool View,bool Edit,bool TypeThree)>();
        await using (var r = await q.ExecuteReaderAsync())
            while (await r.ReadAsync())
                cases.Add((r.GetInt64(0),r.GetInt64(1),r.GetInt64(2),r.GetInt64(3),r.GetString(4)=="APPROVED",
                    r.GetBoolean(5),r.GetBoolean(6),Convert.ToInt32(r.GetValue(7))==3));
        var readable=0;
        var editable=0;
        foreach (var c in cases)
        {
            var principal = new ClaimsPrincipal(new ClaimsIdentity(new[] {
                new Claim("user_type","COMPANY_USER"), new Claim("company_id",c.Company.ToString()),
                new Claim("user_id",c.User.ToString()),new Claim("partner_id",c.Partner.ToString())
            },"Validation"));
            var ctx = new ControllerContext { HttpContext=new DefaultHttpContext { User=principal } };
            var member = await PurchasingOrganizationScope.IsMemberAsync(db,null,c.Company,c.User,default);
            var source = await CompanyMenuAccess.IsAllowedAsync(db,principal,"69002","VIEW",default);
            var queue = member && await CompanyMenuAccess.IsAllowedAsync(db,principal,"69003","VIEW",default);
            var queueEdit = queue && (c.TypeThree || await CompanyMenuAccess.IsAllowedAsync(db,principal,"69003","EDIT",default));
            var requests = new PurchasingRequestController(config,null!) { ControllerContext=ctx };
            foreach (var queueMode in new[] {false,true})
            {
                var result = await requests.Get(c.Doc,default,queueMode);
                var allowed = c.View && (queueMode ? queue && c.Approved : source);
                if (allowed != (result is OkObjectResult)) throw new Exception("Detail permission mismatch");
                if (allowed) readable++;
            }
            var workflow = new DocumentWorkflowController(config) {ControllerContext=ctx};
            var read = await workflow.Get("69002",c.Doc,default);
            if ((read is OkObjectResult) != (c.View && (source || (queue && c.Approved))))
                throw new Exception("Workflow view permission mismatch");
            // An impossible revision exercises authorization without writing to a real request.
            var write = await workflow.Act("69002",c.Doc,new("PROGRESS",long.MaxValue,null,null,"test"),default);
            var allowedEdit = c.View && c.Edit && queueEdit;
            if (allowedEdit ? write is not ConflictObjectResult : write is not ForbidResult)
                throw new Exception($"Workflow edit permission mismatch ({write.GetType().Name})");
            if (allowedEdit) editable++;
        }
        if (cases.Count==0) throw new Exception("No purchasing fixtures");
        Console.WriteLine($"Verified {cases.Count} user/document pairs across two detail routes, workflow GET and action authorization; {readable} readable details and {editable} passed worker edit authorization.");
    }
}
