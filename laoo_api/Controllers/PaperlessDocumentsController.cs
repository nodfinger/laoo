using System.Data;
using System.Text.Json;
using Laoo.Shared.Contracts;
using LaooApi.Security;
using LaooApi.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/paperless/documents")]
public sealed class PaperlessDocumentsController(IConfiguration configuration) : ControllerBase
{
    long Company => RegistryControllerSupport.ClaimLong(User,"company_id");
    long Actor => RegistryControllerSupport.ClaimLong(User,"user_id");
    Task<bool> Can(SqlConnection db,string menu,string action,CancellationToken ct) =>
        CompanyMenuAccess.IsAllowedForProjectAsync(db,User,"LAOO_PAPERLESS",menu,action,ct);
    SqlCommand Query(SqlConnection db, SqlTransaction? tx,string sql,params (string,object)[] args)
    {
        var q=new SqlCommand(sql,db,tx);
        q.Parameters.AddWithValue("@company",Company);
        q.Parameters.AddWithValue("@user",Actor);
        foreach(var (key,value) in args) q.Parameters.AddWithValue("@"+key,value);
        return q;
    }
    public sealed record Draft(long FormId,int VersionNo,JsonElement Answers);
    [HttpGet("forms")]
    public async Task<IActionResult> PublishedForms(CancellationToken ct)
    {
        using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Can(db,"82002","VIEW",ct)) return Forbid();
        using var q=Query(db,null,"""
            SELECT V.FormID,V.VersionNo,V.Title,V.LayoutJson FROM dbo.TDPLFormVersion V
            JOIN dbo.TDPLForm F ON F.CompanyID=V.CompanyID AND F.FormID=V.FormID AND F.VersionNo=V.VersionNo
            WHERE F.CompanyID=@company AND F.IsDeleted=0 ORDER BY V.Title,V.FormID
            """);
        var forms=new List<object>();
        using var r=await q.ExecuteReaderAsync(ct);
        while(await r.ReadAsync(ct)) forms.Add(new {formId=r.GetInt64(0),versionNo=r.GetInt32(1),title=r.GetString(2),layout=JsonSerializer.Deserialize<JsonElement>(r.GetString(3))});
        return Ok(forms);
    }
    [HttpGet]
    public async Task<IActionResult> Register(CancellationToken ct)
    {
        using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Can(db,"82003","VIEW",ct)) return Forbid();
        using var query=Query(db,null,"""
            SELECT D.DocumentID,D.FormID,D.OwnerUserID,V.Title,D.StatusCode,D.CreatedAt
            FROM dbo.TDPLDocument D JOIN dbo.TDPLFormVersion V ON V.CompanyID=D.CompanyID
              AND V.FormID=D.FormID AND V.VersionNo=D.VersionNo
            WHERE D.CompanyID=@company ORDER BY D.DocumentID DESC
            """);
        var documents=new List<(long Id,long Form,long Owner,string Title,string Status,DateTime Created)>();
        using(var r=await query.ExecuteReaderAsync(ct))
            while(await r.ReadAsync(ct))
                documents.Add((r.GetInt64(0),r.GetInt64(1),r.GetInt64(2),r.GetString(3),r.GetString(4),r.GetDateTime(5)));
        var rules=new Dictionary<long,PaperlessFormRules.Effective?>();
        var owners=new Dictionary<long,MenuDataAccessContext>();
        var visible=new List<object>();
        foreach(var d in documents)
        {
            if(!rules.TryGetValue(d.Form,out var rule))
                rules[d.Form]=rule=await PaperlessFormRules.ReadAsync(db,null,Company,d.Form,"VIEW",ct);
            if(rule is null) continue;
            if(!owners.TryGetValue(d.Owner,out var owner))
                owners[d.Owner]=owner=await MenuDataAccessResolver.ReadContextAsync(db,null,Company,Actor,d.Owner,ct);
            if(MenuDataAccessPolicy.Allows(rule.Access,owner))
                visible.Add(new {documentId=d.Id,formId=d.Form,title=d.Title,status=d.Status,createdAt=d.Created});
        }
        return Ok(visible);
    }
    [HttpPost]
    public async Task<IActionResult> Create(Draft draft,CancellationToken ct)
    {
        if(draft.Answers.ValueKind!=JsonValueKind.Object) return BadRequest();
        using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Can(db,"82002","CREATE",ct)) return Forbid();
        using var q=Query(db,null,"""
            INSERT dbo.TDPLDocument(CompanyID,FormID,VersionNo,OwnerUserID,AnswersJson)
            OUTPUT INSERTED.DocumentID
            SELECT F.CompanyID,F.FormID,V.VersionNo,@user,@answers FROM dbo.TDPLForm F
            JOIN dbo.TDPLFormVersion V ON V.CompanyID=F.CompanyID AND V.FormID=F.FormID AND V.VersionNo=F.VersionNo
            WHERE F.CompanyID=@company AND F.FormID=@form AND V.VersionNo=@version AND F.IsDeleted=0
            """,("form",draft.FormId),("version",draft.VersionNo),("answers",draft.Answers.GetRawText()));
        var id=await q.ExecuteScalarAsync(ct);
        return id is null ? NotFound() : Ok(new {documentId=id});
    }

    [HttpPost("{id:long}/submit")]
    public async Task<IActionResult> Submit(long id,CancellationToken ct)
    {
        using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Can(db,"82002","EDIT",ct)) return Forbid();
        using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        using var document=Query(db,tx,"SELECT FormID FROM dbo.TDPLDocument WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND DocumentID=@id AND OwnerUserID=@user AND StatusCode='DRAFT'",("id",id));
        if(await document.ExecuteScalarAsync(ct) is not long form) return NotFound();
        using(var validate=Query(db,tx,"""
            SELECT D.AnswersJson,V.LayoutJson FROM dbo.TDPLDocument D JOIN dbo.TDPLFormVersion V
                ON V.CompanyID=D.CompanyID AND V.FormID=D.FormID AND V.VersionNo=D.VersionNo
            WHERE D.CompanyID=@company AND D.DocumentID=@id
            """,("id",id)))
        using(var row=await validate.ExecuteReaderAsync(ct))
        {
            if(!await row.ReadAsync(ct)) return NotFound();
            using var answers=JsonDocument.Parse(row.GetString(0));
            using var layout=JsonDocument.Parse(row.GetString(1));
            var missing=MissingRequired(layout.RootElement,answers.RootElement);
            if(missing is not null) return BadRequest(new {message="กรุณากรอก "+missing});
        }
        var rules=await PaperlessFormRules.ReadAsync(db,tx,Company,form,"EDIT",ct);
        if(rules is null) return NotFound();
        var context=await MenuDataAccessResolver.ReadContextAsync(db,tx,Company,Actor,Actor,ct);
        if(!MenuDataAccessPolicy.Allows(rules.Access,context)) return Forbid();
        using var mandatory=Query(db,tx,"SELECT RequiresApproval FROM dbo.TDADMainMenu WHERE MenuCode='82002' AND IsActive=1");
        if(!rules.ApprovalEnabled && Convert.ToBoolean(await mandatory.ExecuteScalarAsync(ct)))
            return Conflict(new {message="กรุณาตรวจการเปิดใช้งานระบบอนุมัติ"});
        if(rules.ApprovalEnabled)
        {
            using var pattern=Query(db,tx,"""
                SELECT C.PatternType,C.LevelsUp,COALESCE(C.LevelOrderMethod,O.OrderMethod,'SEQUENCE')
                FROM dbo.TDSTApprovalPatternCatalog C LEFT JOIN dbo.TDSTCompanyApprovalLevelOrder O ON O.CompanyID=C.CompanyID
                WHERE C.CompanyID=@company AND C.PatternCode=@code
                """,("code",rules.PatternCode??""));
            using var reader=await pattern.ExecuteReaderAsync(ct);
            if(!await reader.ReadAsync(ct)) return Conflict(new {message="กรุณากำหนดสายอนุมัติ"});
            var type=reader.GetString(0);
            var levels=reader.IsDBNull(1)?0:Convert.ToInt32(reader.GetValue(1));
            var order=reader.GetString(2);
            await reader.CloseAsync();
            IReadOnlyList<ApprovalPositionResolver.Stage> stages;
            if(type=="LEVEL")
            {
                var employees=await ApprovalLevelResolver.ResolveAsync(db,tx,Company,Actor,levels,order,ct);
                stages=employees.Select((e,i)=>new ApprovalPositionResolver.Stage(i+1,"ANY",[new("employee","",[e])])).ToList();
            }
            else if(type is "POSITION" or "SPECIFIC")
                stages=await ApprovalPositionResolver.ResolveAsync(db,tx,Company,Actor,rules.PatternCode!,ct);
            else return Conflict(new {message="รูปแบบสายอนุมัตินี้ยังใช้ส่งเอกสารไม่ได้"});
            if(stages.Count==0 || stages.Any(s=>s.Positions.Count==0 || s.Positions.Any(p=>p.Employees.Count==0)))
                return Conflict(new {message="ไม่พบผู้อนุมัติ"});
            using var snapshot=Query(db,tx,"""
                INSERT dbo.TDPLDocumentApproval(CompanyID,DocumentID,RoundNo,PatternCode,StagesJson,SubmittedBy)
                SELECT @company,@id,COALESCE(MAX(RoundNo),0)+1,@code,@stages,@user
                FROM dbo.TDPLDocumentApproval WHERE CompanyID=@company AND DocumentID=@id
                """,("id",id),("code",rules.PatternCode!),("stages",JsonSerializer.Serialize(stages)));
            await snapshot.ExecuteNonQueryAsync(ct);
        }
        using var update=Query(db,tx,"UPDATE dbo.TDPLDocument SET StatusCode=@status WHERE CompanyID=@company AND DocumentID=@id",("id",id),("status",rules.ApprovalEnabled?"PENDING":"SUBMITTED"));
        await update.ExecuteNonQueryAsync(ct);
        await tx.CommitAsync(ct);
        return NoContent();
    }

    private static string? MissingRequired(JsonElement layout,JsonElement answers)
    {
        foreach(var card in layout.GetProperty("cards").EnumerateArray())
        foreach(var row in card.GetProperty("rows").EnumerateArray())
        foreach(var field in row.GetProperty("fields").EnumerateArray())
        {
            var type=field.GetProperty("type").GetString();
            if(type=="tabs")
            {
                foreach(var tab in field.GetProperty("tabs").EnumerateArray())
                    if(MissingRequired(tab,answers) is string missing) return missing;
            }
            else if(type is not ("heading" or "note" or "sum") &&
                field.TryGetProperty("required",out var required) && required.ValueKind==JsonValueKind.True &&
                (!answers.TryGetProperty(field.GetProperty("id").GetString()!,out var answer) ||
                 answer.ValueKind==JsonValueKind.Null || string.IsNullOrWhiteSpace(answer.ToString()) ||
                 (answer.ValueKind==JsonValueKind.Array && answer.GetArrayLength()==0)))
                return field.GetProperty("name").GetString();
        }
        return null;
    }

    [HttpPut("{id:long}")]
    public async Task<IActionResult> Update(long id,Draft draft,CancellationToken ct)
    {
        if(draft.Answers.ValueKind!=JsonValueKind.Object) return BadRequest();
        using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Can(db,"82002","EDIT",ct)) return Forbid();
        using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        var rule=await PaperlessFormRules.ReadAsync(db,tx,Company,draft.FormId,"EDIT",ct);
        if(rule is null) return NotFound();
        var context=await MenuDataAccessResolver.ReadContextAsync(db,tx,Company,Actor,Actor,ct);
        if(!MenuDataAccessPolicy.Allows(rule.Access,context)) return Forbid();
        using var update=Query(db,tx,"UPDATE dbo.TDPLDocument SET AnswersJson=@answers WHERE CompanyID=@company AND OwnerUserID=@user AND DocumentID=@id AND FormID=@form AND VersionNo=@version AND StatusCode='DRAFT'",
            ("id",id),("form",draft.FormId),("version",draft.VersionNo),("answers",draft.Answers.GetRawText()));
        if(await update.ExecuteNonQueryAsync(ct)!=1) return NotFound();
        await tx.CommitAsync(ct);
        return NoContent();
    }

    [HttpGet("{id:long}/history")]
    public async Task<IActionResult> History(long id,CancellationToken ct)
    {
        using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Can(db,"82003","VIEW",ct)) return Forbid();
        using var document=Query(db,null,"SELECT FormID,OwnerUserID FROM dbo.TDPLDocument WHERE CompanyID=@company AND DocumentID=@id",("id",id));
        long formId,ownerId;
        using(var row=await document.ExecuteReaderAsync(ct))
        {
            if(!await row.ReadAsync(ct)) return NotFound();
            formId=row.GetInt64(0);
            ownerId=row.GetInt64(1);
        }
        var rule=await PaperlessFormRules.ReadAsync(db,null,Company,formId,"VIEW",ct);
        var context=await MenuDataAccessResolver.ReadContextAsync(db,null,Company,Actor,ownerId,ct);
        if(rule is null || !MenuDataAccessPolicy.Allows(rule.Access,context)) return NotFound();
        using var rounds=Query(db,null,"SELECT RoundNo,PatternCode,StagesJson,SubmittedAt FROM dbo.TDPLDocumentApproval WHERE CompanyID=@company AND DocumentID=@id ORDER BY RoundNo",("id",id));
        using var r=await rounds.ExecuteReaderAsync(ct);
        var history=new List<object>();
        while(await r.ReadAsync(ct))
            history.Add(new { round=r.GetInt32(0),patternCode=r.GetString(1),stages=JsonSerializer.Deserialize<JsonElement>(r.GetString(2)),submittedAt=r.GetDateTime(3) });
        return Ok(new { documentId=id,formId,history });
    }
}
