using Laoo.Shared.Contracts;
using Microsoft.Data.SqlClient;

internal static class MenuPolicyChecks
{
    internal static async Task Run(SqlConnection db)
    {
        var candidates=new List<(long Company,long User,long Employee)>();
        await using(var q=new SqlCommand("SELECT TOP(100) UE.CompanyID,UE.UserID,UE.EmployeeID FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID WHERE UE.IsActive=1 AND E.IsActive=1",db)) {
            await using var r=await q.ExecuteReaderAsync();while(await r.ReadAsync()) candidates.Add((r.GetInt64(0),r.GetInt64(1),r.GetInt64(2)));
        }
        foreach(var c in candidates) {
            if(!await CompanyApprovalAvailability.IsEnabledAsync(db,null,c.Company,"66001",default,true) || !await CompanyApprovalAvailability.IsEnabledAsync(db,null,c.Company,"69002",default,true)) continue;
            await using var tx=(SqlTransaction)await db.BeginTransactionAsync();
            async Task Exec(string sql) {await using var q=new SqlCommand(sql,db,tx);q.Parameters.AddWithValue("@company",c.Company);q.Parameters.AddWithValue("@user",c.User);q.Parameters.AddWithValue("@employee",c.Employee);await q.ExecuteNonQueryAsync();}
            async Task Expect(string menu,bool expected,string name) {var actual=await ImmediateApprovalPolicy.IsSelectedAsync(db,tx,c.Company,menu,c.User,default);if(actual!=expected)throw new Exception(name);Console.WriteLine("PASS "+name);}
            try {
                await Exec("DELETE FROM dbo.TDSTMenuImmediateApprovalEmployee WHERE CompanyID=@company; UPDATE dbo.TDSTMenuApprovalSwitch SET IsEnabled=1 WHERE CompanyID=@company AND MenuCode IN('66001','69002');");
                await Expect("66001",false,"unselected requester");
                await Exec("INSERT dbo.TDSTMenuImmediateApprovalEmployee(CompanyID,MenuCode,EmployeeID,UpdateBy) VALUES(@company,'66001',@employee,@user)");
                await Expect("66001",true,"selected travel requester");
                await Expect("69002",false,"no rights leaked to purchasing");
                if(await ImmediateApprovalPolicy.IsSelectedAsync(db,tx,-1,"66001",c.User,default))throw new Exception("company isolation");
                await Exec("UPDATE dbo.TDSTMenuApprovalSwitch SET IsEnabled=0 WHERE CompanyID=@company AND MenuCode='66001'; IF @@ROWCOUNT=0 INSERT dbo.TDSTMenuApprovalSwitch(CompanyID,MenuCode,IsEnabled,UpdateBy) VALUES(@company,'66001',0,@user);");
                await Expect("66001",false,"disabled menu");
                await Exec("UPDATE dbo.TDSTMenuApprovalSwitch SET IsEnabled=1 WHERE CompanyID=@company AND MenuCode='66001'; UPDATE dbo.TDADEmployee SET IsActive=0 WHERE CompanyID=@company AND EmployeeID=@employee;");
                await Expect("66001",false,"inactive employee");
                await Exec("UPDATE dbo.TDADEmployee SET IsActive=1 WHERE CompanyID=@company AND EmployeeID=@employee; INSERT dbo.TDSTMenuImmediateApprovalEmployee(CompanyID,MenuCode,EmployeeID,UpdateBy) VALUES(@company,'69002',@employee,@user)");
                await Expect("69002",true,"selected purchasing requester");
                await Exec("DELETE FROM dbo.TDSTMenuImmediateApprovalEmployee WHERE CompanyID=@company AND MenuCode='69002'");
                await Expect("69002",false,"revoked rights");
                if(ImmediateApprovalPolicy.ShouldApprove(true,true,1,2))throw new Exception("delegated save bypass");
                Console.WriteLine("PASS owner-only approval; all database changes rolled back");
            } finally {await tx.RollbackAsync();}
            return;
        }
        throw new Exception("No active company with both approval menus available for integration checks");
    }
}
