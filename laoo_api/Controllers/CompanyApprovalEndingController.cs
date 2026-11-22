using System.Data;
using LaooApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/approval-assignment/{menuCode}/ending")]
public sealed class CompanyApprovalEndingController(IConfiguration configuration) : ControllerBase
{
    private long CompanyId => RegistryControllerSupport.ClaimLong(User,"company_id");
    private long UserId => RegistryControllerSupport.ClaimLong(User,"user_id");
    public sealed record EndingStep(int StepNo,string? Ending);
    public sealed record EndingInput(string FirstLine,string SecondLine,List<EndingStep>? Steps,string? FinalEnding=null);

    private async Task<bool> Can(SqlConnection db,string menu,bool edit,CancellationToken ct) =>
        CompanyId>0 && UserId>0 && await CompanyProjectPermission.IsAllowedAsync(db,User,"68002","VIEW",ct)
        && await CompanyProjectPermission.IsAllowedAsync(db,User,menu,"VIEW",ct)
        && (!edit || (await CompanyProjectPermission.IsAllowedAsync(db,User,"10011","VIEW",ct)
                      && await CompanyProjectPermission.IsAllowedAsync(db,User,"10011","EDIT",ct)));

    [HttpGet]
    public async Task<IActionResult> Get(string menuCode,CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Can(db,menuCode,false,ct)) return Forbid();
        const string sql="""
SELECT H.FirstLine,H.SecondLine,C.PatternType,C.LevelsUp,
 (SELECT COUNT(*) FROM dbo.TDSTApprovalPatternCatalogStep S WHERE S.CompanyID=@company AND S.PatternCode=A.PatternCode),
 (SELECT COALESCE(MAX(StepNo),0) FROM dbo.TDSTPersonalApprovalStep S WHERE S.CompanyID=@company AND S.MenuCode=M.MenuCode),H.FinalEnding
FROM dbo.TDADMainMenu M
LEFT JOIN dbo.TDSTMenuApprovalEnding H ON H.CompanyID=@company AND H.MenuCode=M.MenuCode
LEFT JOIN dbo.TDSTMenuApprovalAssignment A ON A.CompanyID=@company AND A.MenuCode=M.MenuCode
LEFT JOIN dbo.TDSTApprovalPatternCatalog C ON C.CompanyID=@company AND C.PatternCode=A.PatternCode
WHERE M.MenuCode=@menu AND M.IsActive=1 AND M.IsVisible=1 AND M.RequiresApproval=1;
SELECT StepNo,Ending FROM dbo.TDSTMenuApprovalEndingStep WHERE CompanyID=@company AND MenuCode=@menu ORDER BY StepNo;
""";
        await using var q=new SqlCommand(sql,db);q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@menu",menuCode);
        await using var r=await q.ExecuteReaderAsync(ct);if(!await r.ReadAsync(ct))return NotFound();
        var first=r.IsDBNull(0)?"ENDING":r.GetString(0);var second=r.IsDBNull(1)?"POSITION":r.GetString(1);
        var type=r.IsDBNull(2)?null:r.GetString(2);var count=type=="LEVEL" && !r.IsDBNull(3)?r.GetInt32(3):type is "POSITION" or "SPECIFIC" ? r.GetInt32(4):0;
        count=Math.Max(count,r.GetInt32(5));
        var finalEnding=r.IsDBNull(6)?"":r.GetString(6);
        await r.NextResultAsync(ct);var steps=new List<EndingStep>();while(await r.ReadAsync(ct)) steps.Add(new(r.GetInt32(0),r.GetString(1)));
        return Ok(new {firstLine=first,secondLine=second,patternType=type,configuredSteps=count,steps,finalEnding});
    }

    [HttpPut]
    public async Task<IActionResult> Save(string menuCode,EndingInput input,CancellationToken ct)
    {
        if(input is null || input.FirstLine is not ("ENDING" or "POSITION") || input.SecondLine is not ("ENDING" or "POSITION") || input.FirstLine==input.SecondLine || (input.FinalEnding?.Length ?? 0)>200 || input.Steps is null || input.Steps.Count>100 || input.Steps.Any(s=>s is null || s.StepNo<1 || s.StepNo>100 || (s.Ending?.Length ?? 0)>200) || input.Steps.Select(s=>s.StepNo).Distinct().Count()!=input.Steps.Count)
            return BadRequest(new {message="ข้อมูลคำลงท้ายไม่ถูกต้อง"});
        await using var db=await RegistryControllerSupport.Open(configuration,ct);if(!await Can(db,menuCode,true,ct))return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using(var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WITH(UPDLOCK,HOLDLOCK) WHERE MenuCode=@menu AND IsActive=1 AND IsVisible=1 AND RequiresApproval=1) THROW 54231,N'Invalid approval menu.',1;
UPDATE dbo.TDSTMenuApprovalEnding WITH(UPDLOCK,HOLDLOCK) SET FirstLine=@first,SecondLine=@second,FinalEnding=COALESCE(@final,FinalEnding),UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND MenuCode=@menu;
IF @@ROWCOUNT=0 INSERT dbo.TDSTMenuApprovalEnding(CompanyID,MenuCode,FirstLine,SecondLine,FinalEnding,UpdateBy) VALUES(@company,@menu,@first,@second,COALESCE(@final,N''),@user);
DELETE dbo.TDSTMenuApprovalEndingStep WHERE CompanyID=@company AND MenuCode=@menu;
""",db,tx)) {
            q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@menu",menuCode);q.Parameters.AddWithValue("@first",input.FirstLine);q.Parameters.AddWithValue("@second",input.SecondLine);q.Parameters.AddWithValue("@user",UserId);
            q.Parameters.Add("@final",SqlDbType.NVarChar,200).Value=input.FinalEnding is null ? DBNull.Value : input.FinalEnding.Trim();
            try { await q.ExecuteNonQueryAsync(ct); } catch(SqlException ex) when(ex.Number==54231) {return BadRequest(new {message="เมนูนี้ไม่รองรับการกำหนดอนุมัติ"});}
        }
        foreach(var step in input.Steps) {
            await using var q=new SqlCommand("INSERT dbo.TDSTMenuApprovalEndingStep(CompanyID,MenuCode,StepNo,Ending) VALUES(@company,@menu,@step,@ending)",db,tx);
            q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@menu",menuCode);q.Parameters.AddWithValue("@step",step.StepNo);q.Parameters.AddWithValue("@ending",step.Ending?.Trim() ?? "");await q.ExecuteNonQueryAsync(ct);
        }
        await tx.CommitAsync(ct);return Ok(new {saved=true});
    }
}
