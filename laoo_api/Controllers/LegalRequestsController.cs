using System.Data;
using Laoo.Shared.Contracts;
using LaooApi.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController, Authorize, Route("api/company/legal-requests")]
public sealed class LegalRequestsController(IConfiguration configuration) : ControllerBase
{
    private const string Menu = "70002";
    private long Company => RegistryControllerSupport.ClaimLong(User, "company_id");
    private long Actor => RegistryControllerSupport.ClaimLong(User, "user_id");
    private async Task<bool> Allowed(SqlConnection db, string action, CancellationToken ct) =>
        Company > 0 && Actor > 0 && await CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_MY", Menu, action, ct);

    private SqlCommand Query(SqlConnection db, SqlTransaction? tx, string sql, params (string, object?)[] args)
    {
        var cmd = new SqlCommand(sql, db, tx);
        cmd.Parameters.AddWithValue("@company", Company);
        cmd.Parameters.AddWithValue("@user", Actor);
        foreach (var (key, value) in args) cmd.Parameters.AddWithValue("@"+key, value ?? DBNull.Value);
        return cmd;
    }

    private static async Task<List<Dictionary<string,object?>>> Rows(SqlCommand command, CancellationToken ct)
    {
        await using var reader = await command.ExecuteReaderAsync(ct);
        var result = new List<Dictionary<string,object?>>();
        while (await reader.ReadAsync(ct))
        {
            var row = new Dictionary<string,object?>();
            for (int i=0;i<reader.FieldCount;i++) row[reader.GetName(i)] = reader.IsDBNull(i) ? null : reader.GetValue(i);
            result.Add(row);
        }
        return result;
    }

    private const string Visible = "dbo.LaooMenuDataAccessAllowed(@company,@user,r.UserID,'70002','VIEW')=1";
    private const string Assigned = """
        EXISTS(SELECT 1 FROM dbo.TDSTLegalRequestStep s JOIN dbo.TDADUserEmployee ue
         ON ue.CompanyID=r.CompanyID AND ue.EmployeeID=s.EmployeeID AND ue.IsActive=1 AND ue.UserID=@user
         JOIN dbo.TDADEmployee e ON e.CompanyID=r.CompanyID AND e.EmployeeID=ue.EmployeeID AND e.IsActive=1
         WHERE s.RequestID=r.Id AND s.DecidedAt IS NULL AND s.StepNo=(
           SELECT MIN(StepNo) FROM dbo.TDSTLegalRequestStep WHERE RequestID=r.Id AND DecidedAt IS NULL))
        """;

    [HttpGet]
    public async Task<IActionResult> Screen(CancellationToken ct)
    {
        await using var db = await RegistryControllerSupport.Open(configuration,ct);
        if (!await Allowed(db,"VIEW",ct)) return Forbid();
        await using var catalog = Query(db,null,"""
            SELECT i.ItemID id,i.Name name,m.Name groupName,m.MasterCode groupCode
            FROM dbo.TDSTLegalDocumentItem i JOIN dbo.TDSTMaster m ON m.MasterCode=i.GroupCode
            AND m.MasterGroupCode='017' AND m.OwnerType='C' AND m.OwnerCompanyID=i.CompanyID
            WHERE i.CompanyID=@company ORDER BY m.Seq,m.MasterCode,i.Seq,i.ItemID
            """);
        await using var pattern = Query(db,null,"""
            SELECT c.PatternName FROM dbo.TDSTMenuApprovalAssignment a JOIN dbo.TDSTApprovalPatternCatalog c
            ON c.CompanyID=a.CompanyID AND c.PatternCode=a.PatternCode WHERE a.CompanyID=@company AND a.MenuCode='70002'
            """);
        var create = await Allowed(db,"CREATE",ct);
        var edit = await Allowed(db,"EDIT",ct);
        await using var requests = Query(db,null,$"""
            SELECT r.Id id,r.RequestNo number,r.Status status,CONVERT(char(10),r.RequestDate,23) date,
            CAST(CASE WHEN r.Status='PENDING' AND {Assigned} THEN 1 ELSE 0 END AS bit) assigned,
            CAST(CASE WHEN r.UserID=@user THEN 1 ELSE 0 END AS bit) owned,
            CAST(CASE WHEN r.Status='DRAFT' AND dbo.LaooMenuDataAccessAllowed(@company,@user,r.UserID,'70002','DELETE')=1 THEN 1 ELSE 0 END AS bit) deletable,
            CAST(CASE WHEN r.Status='DRAFT' AND dbo.LaooMenuDataAccessAllowed(@company,@user,r.UserID,'70002','EDIT')=1 THEN 1 ELSE 0 END AS bit) editable
            FROM dbo.TDSTLegalRequest r WHERE r.CompanyID=@company AND ({Visible} OR (r.Status='PENDING' AND {Assigned})) ORDER BY r.Id DESC
            """);
        await using var pref=Query(db,null,"SELECT p.PreferencesJson FROM dbo.TDADUserListDisplayPreference p JOIN dbo.TDADMainMenu m ON m.MenuCode=p.MenuCode AND m.AllowListDisplaySettings=1 WHERE p.UserType='C' AND p.UserID=@user AND p.MenuCode='70002'");
        return Ok(new {items=await Rows(catalog,ct),requests=await Rows(requests,ct),create,edit,delete=await Allowed(db,"DELETE",ct),preferences=await pref.ExecuteScalarAsync(ct) as string,
            approval=await CompanyApprovalAvailability.IsEnabledAsync(db,null,Company,Menu,ct),
            pattern=await pattern.ExecuteScalarAsync(ct)});
    }

    [HttpGet("history/{item:long}")]
    public async Task<IActionResult> History(long item,CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if (!await Allowed(db,"VIEW",ct)) return Forbid();
        await using var q=Query(db,null,$"""
            SELECT CONVERT(char(10),r.RequestDate,23) date,r.RequestNo number,l.Quantity quantity,u.UserName requester,r.Status status
            FROM dbo.TDSTLegalRequest r JOIN dbo.TDSTLegalRequestLine l ON l.RequestID=r.Id
            JOIN dbo.TDADUser u ON u.CompanyID=r.CompanyID AND u.UserID=r.UserID
            WHERE r.CompanyID=@company AND l.ItemID=@item AND {Visible} ORDER BY r.RequestDate DESC,r.Id DESC
            """,("item",item));
        return Ok(await Rows(q,ct));
    }

    [HttpGet("{id:long}")]
    public async Task<IActionResult> Read(long id,CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if (!await Allowed(db,"VIEW",ct)) return Forbid();
        await using var q=Query(db,null,$"""
            SELECT r.RequestNo number,CONVERT(char(10),r.RequestDate,23) date,CONVERT(char(10),r.NeededDate,23) neededDate,
            r.Purpose purpose,r.Stamp stamp,r.Remark remark,r.Status status,
            CASE WHEN r.Status='PENDING' AND {Assigned} THEN (SELECT MIN(StepNo) FROM dbo.TDSTLegalRequestStep WHERE RequestID=r.Id AND DecidedAt IS NULL) END decisionStep FROM dbo.TDSTLegalRequest r
            WHERE r.CompanyID=@company AND r.Id=@id AND ({Visible} OR (r.Status='PENDING' AND {Assigned}))
            """,("id",id));
        var header=(await Rows(q,ct)).SingleOrDefault();
        if(header is null) return NotFound();
        await using var lines=Query(db,null,"SELECT ItemID id,DocumentName name,Quantity quantity,Remark remark FROM dbo.TDSTLegalRequestLine WHERE RequestID=@id",("id",id));
        return Ok(new {header,lines=await Rows(lines,ct)});
    }

    public sealed record Line(long Id,int Quantity,string? Remark);
    public sealed record Input(Guid Key,long? Id,DateOnly Date,DateOnly? NeededDate,string? Purpose,string? Stamp,string? Remark,List<Line> Lines,bool Submit,List<long>? ManualApprovers);

    private const string ManualEmployees = """
        SELECT e.EmployeeID id,e.FullName name FROM dbo.TDADEmployee e WHERE e.CompanyID=@company AND e.IsActive=1
        AND EXISTS(SELECT 1 FROM dbo.TDADUserEmployee ue JOIN dbo.TDADUser u ON u.UserID=ue.UserID AND u.CompanyID=ue.CompanyID AND u.IsActive=1
        WHERE ue.CompanyID=e.CompanyID AND ue.EmployeeID=e.EmployeeID AND ue.IsActive=1)
        AND NOT EXISTS(SELECT 1 FROM dbo.TDADUserEmployee own WHERE own.CompanyID=e.CompanyID AND own.EmployeeID=e.EmployeeID AND own.UserID=@user AND own.IsActive=1)
        ORDER BY e.FullName,e.EmployeeID
        """;
    private sealed class SelectApprovers : Exception {}

    [HttpPost]
    public async Task<IActionResult> Save(Input input,CancellationToken ct)
    {
        if(input.Key==Guid.Empty || input.Date==default || input.Lines is not {Count:>0 and <=1000} ||
           input.Lines.Select(x=>x.Id).Distinct().Count()!=input.Lines.Count ||
           input.Lines.Any(x=>x.Quantity<1 || x.Remark?.Length>2000) ||
           new[]{input.Purpose,input.Stamp,input.Remark}.Any(x=>x?.Length>2000))
            return BadRequest(new {message="ตรวจสอบวันที่ รายการเอกสาร จำนวนชุด และความยาวข้อความ"});
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if (!await Allowed(db,"VIEW",ct) || !await Allowed(db,input.Id.HasValue?"EDIT":"CREATE",ct)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        long id;
        string number;
        if(input.Id is long existing)
        {
            await using var draft=Query(db,tx,"SELECT RequestNo FROM dbo.TDSTLegalRequest WITH(UPDLOCK) WHERE Id=@id AND CompanyID=@company AND (@submit=0 OR UserID=@user) AND Status='DRAFT' AND dbo.LaooMenuDataAccessAllowed(@company,@user,UserID,'70002','VIEW')=1 AND dbo.LaooMenuDataAccessAllowed(@company,@user,UserID,'70002','EDIT')=1",("id",existing),("submit",input.Submit));
            if(await draft.ExecuteScalarAsync(ct) is not string saved) return Conflict(new {message="ไม่สามารถแก้ไขแบบร่างนี้ได้"});
            number=saved; id=existing;
        }
        else
        {
            await using var retry=Query(db,tx,"SELECT Id id,RequestNo number,Status status FROM dbo.TDSTLegalRequest WITH(UPDLOCK) WHERE CompanyID=@company AND UserID=@user AND RequestKey=@key",("key",input.Key));
            var previous=(await Rows(retry,ct)).SingleOrDefault();
            if(previous!=null) return Ok(previous);
            await using var allocate=Query(db,tx,DocumentNumbering.Sql(Menu));
            number=await allocate.ExecuteScalarAsync(ct) as string ?? "";
            if(number==""){
                await using var fallback=Query(db,tx,"SELECT CONCAT(YEAR(GETDATE()),FORMAT(ISNULL(MAX(TRY_CONVERT(bigint,SUBSTRING(RequestNo,5,26))),0)+1,'00000')) FROM dbo.TDSTLegalRequest WITH(TABLOCKX,HOLDLOCK) WHERE CompanyID=@company AND LEFT(RequestNo,4)=CONVERT(char(4),YEAR(GETDATE()))");
                number=(string)(await fallback.ExecuteScalarAsync(ct))!;
            }
            await using var insert=Query(db,tx,"INSERT dbo.TDSTLegalRequest(CompanyID,UserID,RequestKey,RequestNo,RequestDate,Purpose,Stamp,Remark,Status) OUTPUT inserted.Id VALUES(@company,@user,@key,@number,@date,N'',N'',N'','DRAFT')",("key",input.Key),("number",number),("date",input.Date.ToDateTime(TimeOnly.MinValue)));
            id=(long)(await insert.ExecuteScalarAsync(ct))!;
        }
        await using var clear=Query(db,tx,"DELETE dbo.TDSTLegalRequestLine WHERE RequestID=@id",("id",id));
        await clear.ExecuteNonQueryAsync(ct);
        foreach(var line in input.Lines){
            await using var add=Query(db,tx,"INSERT dbo.TDSTLegalRequestLine(RequestID,ItemID,DocumentName,Quantity,Remark) SELECT @id,ItemID,Name,@quantity,@remark FROM dbo.TDSTLegalDocumentItem WHERE CompanyID=@company AND ItemID=@item",("id",id),("item",line.Id),("quantity",line.Quantity),("remark",line.Remark??""));
            if(await add.ExecuteNonQueryAsync(ct)!=1) return Conflict(new {message="รายการเอกสารมีการเปลี่ยนแปลง กรุณาโหลดใหม่"});
        }
        var status="DRAFT";
        if(input.Submit){
            try {status=await Submit(db,tx,id,input.ManualApprovers,ct);}
            catch(SelectApprovers){
                await using var options=Query(db,tx,ManualEmployees);
                return Ok(new {approvers=await Rows(options,ct)});
            }
            catch(InvalidOperationException ex){return Conflict(new {message=ex.Message});}
        }
        await using var update=Query(db,tx,"UPDATE dbo.TDSTLegalRequest SET RequestDate=@date,NeededDate=@needed,Purpose=@purpose,Stamp=@stamp,Remark=@remark,Status=@status WHERE Id=@id AND CompanyID=@company",
            ("id",id),("date",input.Date.ToDateTime(TimeOnly.MinValue)),("needed",input.NeededDate?.ToDateTime(TimeOnly.MinValue)),("purpose",input.Purpose??""),("stamp",input.Stamp??""),("remark",input.Remark??""),("status",status));
        await update.ExecuteNonQueryAsync(ct);
        if(status=="PENDING") await LegalApprovalNotification.EnqueueAsync(db,tx,Company,id,Actor,ct);
        await tx.CommitAsync(ct);
        return Ok(new {id,number,status});
    }

    private async Task<string> Submit(SqlConnection db,SqlTransaction tx,long id,List<long>? manual,CancellationToken ct)
    {
        if(!await CompanyApprovalAvailability.IsEnabledAsync(db,tx,Company,Menu,ct))
            throw new InvalidOperationException("กรุณาเปิดระบบอนุมัติสำหรับขอเอกสารสำคัญ");
        if(await ImmediateApprovalPolicy.IsSelectedAsync(db,tx,Company,Menu,Actor,ct)) return "APPROVED";
        var personal=await PersonalApprovalResolver.ReadAsync(db,tx,Company,Actor,Menu,ct);
        IReadOnlyList<ApprovalPositionResolver.Stage> stages=[];
        if(personal is null){
            await using var q=Query(db,tx,"""
                SELECT c.PatternCode code,c.PatternType type,c.LevelsUp levels,COALESCE(c.LevelOrderMethod,o.OrderMethod,'SEQUENCE') ordering
                FROM dbo.TDSTMenuApprovalAssignment a JOIN dbo.TDSTApprovalPatternCatalog c ON c.CompanyID=a.CompanyID AND c.PatternCode=a.PatternCode
                LEFT JOIN dbo.TDSTCompanyApprovalLevelOrder o ON o.CompanyID=a.CompanyID WHERE a.CompanyID=@company AND a.MenuCode='70002'
                """);
            var pattern=(await Rows(q,ct)).SingleOrDefault() ?? throw new InvalidOperationException("ยังไม่ได้กำหนดสายอนุมัติ");
            if(pattern["type"] as string=="LEVEL")
                personal=await ApprovalLevelResolver.ResolveAsync(db,tx,Company,Actor,Convert.ToInt32(pattern["levels"]),Convert.ToString(pattern["ordering"])!,ct);
            else if(pattern["type"] as string is "SPECIFIC" or "POSITION")
                stages=await ApprovalPositionResolver.ResolveAsync(db,tx,Company,Actor,(string)pattern["code"]!,ct);
            else if(pattern["type"] as string=="MANUAL"){
                if(manual is null) throw new SelectApprovers();
                await using var options=Query(db,tx,ManualEmployees);
                var eligible=(await Rows(options,ct)).Select(x=>(long)x["id"]!).ToHashSet();
                if(manual.Count is <1 or >50 || manual.Distinct().Count()!=manual.Count || manual.Any(x=>!eligible.Contains(x)))
                    throw new InvalidOperationException("กรุณาเลือกผู้อนุมัติที่ใช้งานได้ตามลำดับ");
                personal=manual;
            }
            else if(pattern["type"] as string=="SPECIAL"){
                var segments=await SpecialApprovalConfigurationStore.ReadAsync(db,tx,Company,(string)pattern["code"]!,ct);
                await SpecialApprovalInstanceStore.CreateAsync(db,tx,Company,Menu,id,Actor,segments,(string)pattern["ordering"]!,ct);
                var instance=await SpecialApprovalInstanceStore.LockActiveAsync(db,tx,Company,Menu,id,ct);
                stages=await PurchaseSpecialApprovalResolver.ResolveAsync(db,tx,Company,id,Actor,instance!,1,ct,legalRequest:true);
                await SpecialApprovalInstanceStore.SetSegmentEndAsync(db,tx,Company,Menu,id,instance!,stages.Last().Number,ct);
            }
            else throw new InvalidOperationException("ไม่พบรูปแบบอนุมัติที่รองรับ");
        }
        if(personal is not null)
            stages=personal.Select((employee,index)=>new ApprovalPositionResolver.Stage(index+1,"ANY",[new("employee","",[employee])])).ToList();
        await SaveStages(db,tx,id,stages,ct);
        return "PENDING";
    }

    private async Task SaveStages(SqlConnection db,SqlTransaction tx,long id,IReadOnlyList<ApprovalPositionResolver.Stage> stages,CancellationToken ct){
        if(stages.Count==0 || stages.Any(s=>s.Positions.Count==0 || s.Positions.Any(p=>p.Employees.Count==0)))
            throw new InvalidOperationException("ไม่พบผู้อนุมัติที่ดำเนินการได้");
        foreach(var stage in stages)
            foreach(var position in stage.Positions)
                foreach(var employee in position.Employees.Distinct()){
                    await using var add=Query(db,tx,"INSERT dbo.TDSTLegalRequestStep(RequestID,StepNo,Slot,EmployeeID,AnySlot) VALUES(@id,@step,@slot,@employee,@any)",("id",id),("step",stage.Number),("slot",position.Code),("employee",employee),("any",stage.Condition=="ANY"));
                    await add.ExecuteNonQueryAsync(ct);
                }
    }

    public sealed record Decision(bool Approve,int Step);

    [HttpDelete("{id:long}")]
    public async Task<IActionResult> Delete(long id,CancellationToken ct){
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Allowed(db,"VIEW",ct) || !await Allowed(db,"DELETE",ct)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using var check=Query(db,tx,$"SELECT r.Id FROM dbo.TDSTLegalRequest r WITH(UPDLOCK) WHERE r.Id=@id AND r.CompanyID=@company AND r.Status='DRAFT' AND {Visible} AND dbo.LaooMenuDataAccessAllowed(@company,@user,r.UserID,'70002','DELETE')=1",("id",id));
        if(await check.ExecuteScalarAsync(ct)==null)return NotFound();
        await using var remove=Query(db,tx,"DELETE dbo.TDSTLegalRequestLine WHERE RequestID=@id; DELETE dbo.TDSTLegalRequest WHERE Id=@id AND CompanyID=@company",("id",id));
        await remove.ExecuteNonQueryAsync(ct);
        await tx.CommitAsync(ct);
        return NoContent();
    }
    [HttpPost("{id:long}/decision")]
    public async Task<IActionResult> Decide(long id,Decision decision,CancellationToken ct)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,ct);
        if(!await Allowed(db,"VIEW",ct)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,ct);
        await using var check=Query(db,tx,$"SELECT r.Id FROM dbo.TDSTLegalRequest r WITH(UPDLOCK) WHERE r.CompanyID=@company AND r.Id=@id AND r.Status='PENDING' AND {Assigned}",("id",id));
        if(!await CompanyApprovalAvailability.IsEnabledAsync(db,tx,Company,Menu,ct,includeDisabledMenu:true)) return Forbid();
        if(await check.ExecuteScalarAsync(ct)==null) return Forbid();
        var special=await SpecialApprovalInstanceStore.LockActiveAsync(db,tx,Company,Menu,id,ct);
        await using var actor=Query(db,tx,"""
            SELECT TOP(1) s.StepNo step,s.EmployeeID employee,r.UserID owner FROM dbo.TDSTLegalRequestStep s
            JOIN dbo.TDSTLegalRequest r ON r.Id=s.RequestID AND r.CompanyID=@company
            JOIN dbo.TDADUserEmployee ue ON ue.CompanyID=@company AND ue.EmployeeID=s.EmployeeID AND ue.UserID=@user AND ue.IsActive=1
            JOIN dbo.TDADEmployee e ON e.CompanyID=@company AND e.EmployeeID=ue.EmployeeID AND e.IsActive=1
            WHERE s.RequestID=@id AND s.DecidedAt IS NULL ORDER BY s.StepNo,s.EmployeeID
            """,("id",id));
        var acting=(await Rows(actor,ct)).Single();
        if ((int)acting["step"]! != decision.Step) return Conflict(new {message="ขั้นอนุมัติมีการเปลี่ยนแปลง กรุณาเปิดเอกสารอีกครั้ง"});
        await using var decide=Query(db,tx,"""
            DECLARE @step int=(SELECT MIN(StepNo) FROM dbo.TDSTLegalRequestStep WHERE RequestID=@id AND DecidedAt IS NULL);
            UPDATE s SET DecidedAt=SYSUTCDATETIME(),DecidedBy=@user FROM dbo.TDSTLegalRequestStep s
            WHERE s.RequestID=@id AND s.StepNo=@step AND s.DecidedAt IS NULL AND (s.AnySlot=1 OR EXISTS(
                SELECT 1 FROM dbo.TDSTLegalRequestStep x JOIN dbo.TDADUserEmployee ue ON ue.EmployeeID=x.EmployeeID AND ue.CompanyID=@company AND ue.UserID=@user AND ue.IsActive=1
                JOIN dbo.TDADEmployee e ON e.CompanyID=@company AND e.EmployeeID=ue.EmployeeID AND e.IsActive=1
                WHERE x.RequestID=@id AND x.StepNo=@step AND x.Slot=s.Slot));
            UPDATE dbo.TDSTLegalRequest SET Status=CASE WHEN @approve=0 THEN 'REJECTED'
                WHEN EXISTS(SELECT 1 FROM dbo.TDSTLegalRequestStep WHERE RequestID=@id AND DecidedAt IS NULL) THEN 'PENDING' ELSE 'APPROVED' END
            WHERE Id=@id AND CompanyID=@company;
            """,("id",id),("approve",decision.Approve));
        await decide.ExecuteNonQueryAsync(ct);
        if(special!=null){
            try{
                if(!decision.Approve) await SpecialApprovalInstanceStore.CloseAsync(db,tx,Company,Menu,id,special,"REJECTED",ct);
                else if((int)acting["step"]! ==special.SegmentEndStep){
                    await using var remaining=Query(db,tx,"SELECT COUNT(*) FROM dbo.TDSTLegalRequestStep WHERE RequestID=@id AND DecidedAt IS NULL",("id",id));
                    if((int)(await remaining.ExecuteScalarAsync(ct))! ==0){
                        await SpecialApprovalInstanceStore.AdvanceAsync(db,tx,Company,Menu,id,special,special.SegmentEndStep,(long)acting["employee"]!,ct);
                        var next=await SpecialApprovalInstanceStore.LockActiveAsync(db,tx,Company,Menu,id,ct);
                        if(next!=null){
                            var stages=await PurchaseSpecialApprovalResolver.ResolveAsync(db,tx,Company,id,(long)acting["owner"]!,next,special.SegmentEndStep+1,ct,legalRequest:true);
                            await SaveStages(db,tx,id,stages,ct);
                            await SpecialApprovalInstanceStore.SetSegmentEndAsync(db,tx,Company,Menu,id,next,stages.Last().Number,ct);
                            await using var pending=Query(db,tx,"UPDATE dbo.TDSTLegalRequest SET Status='PENDING' WHERE CompanyID=@company AND Id=@id",("id",id));
                            await pending.ExecuteNonQueryAsync(ct);
                        }
                    }
                }
            }catch(InvalidOperationException ex){return Conflict(new {message=ex.Message});}
        }
        if(decision.Approve) await LegalApprovalNotification.EnqueueAsync(db,tx,Company,id,Actor,ct);
        await tx.CommitAsync(ct);
        return Ok(new {saved=true});
    }
}
