using System.Data.Common;

namespace Laoo.Shared.Contracts;

/// <summary>Shared post-approval rules. Approval and work status are independent.</summary>
public static class PostApprovalWorkflow
{
    public const string SendEvaluation = "SEND_EVALUATION";
    public const string CloseOnSave = "CLOSE_ON_ASSIGN_SAVE";
    public static readonly IReadOnlyList<string> Events = Array.AsReadOnly(new[] {
        "RECEIVE_WORK", "ASSIGN_RESPONSIBILITY", "START_WORK", "RETURNED", "PAUSED",
        SendEvaluation, "COMPLETED", "ACKNOWLEDGED", CloseOnSave, "FINISH_WORK","REQUESTER_CLOSE","EVALUATE_LATER"
    });

    public static string[] Normalize(IEnumerable<string> values)
    {
        var selected = values.Select(x => (x ?? "").Trim().ToUpperInvariant()).ToArray();
        if (selected.Any(x => !Events.Contains(x)) || selected.Distinct().Count() != selected.Length)
            throw new InvalidOperationException("เหตุการณ์หลังอนุมัติไม่ถูกต้องหรือซ้ำกัน");
        if (selected.Contains(CloseOnSave) && selected.Any(x => x is "RECEIVE_WORK" or "ASSIGN_RESPONSIBILITY" or "START_WORK"))
            throw new InvalidOperationException("บันทึกพร้อมปิดงานไม่ใช้ขั้นรับงาน กำหนดผู้รับผิดชอบ และเริ่มงาน");
        return Events.Where(selected.Contains).ToArray();
    }

    // Called on every read/transition, scoped by company and document type. An empty
    // result is a valid no-follow-up policy; a database failure must never mean empty.
    public static async Task<string[]> ReadPolicyAsync(DbConnection db, DbTransaction? tx,
        long companyId, string menuCode, CancellationToken ct)
    {
        if (companyId <= 0 || string.IsNullOrWhiteSpace(menuCode)) throw new ArgumentException("Document scope is required.");
        await using var command = db.CreateCommand();
        command.Transaction = tx;
        command.CommandText = "SELECT EventCode FROM dbo.TDSTCompanyNotificationPostApprovalEvent WHERE CompanyID=@company AND MenuCode=@menu ORDER BY SortOrder,EventCode";
        Add(command, "@company", companyId); Add(command, "@menu", menuCode);
        var result = new List<string>();
        await using var reader = await command.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct)) result.Add(reader.GetString(0));
        return Normalize(result);
    }

    public sealed record State(string Status, string[] Done, long? ResponsibleUserId = null,
        string? ResumeStatus = null, bool EvaluationCompleted = false,
        Dictionary<long, State>? Tasks = null);

    public static State Initial(IReadOnlyCollection<string> policy, long? responsible = null) =>
        new(policy.Count == 0 || policy.All(x => x == "ACKNOWLEDGED") ? "COMPLETED" : "NEW", [], responsible);

    /// <summary>Call inside the source document's final approval transaction, including immediate approval.</summary>
    public static async Task BeginAsync(DbConnection db, DbTransaction tx, long companyId, string menuCode,
        long documentId, long actorUserId, long? responsibleUserId, CancellationToken ct)
    {
        var policy = await ReadPolicyAsync(db, tx, companyId, menuCode, ct);
        await using var command = db.CreateCommand();
        command.Transaction = tx;
        command.CommandText = """
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTDocumentWork WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=@id)
BEGIN
 INSERT dbo.TDSTDocumentWork(CompanyID,MenuCode,DocumentID,StateJson,Revision,UpdatedBy) VALUES(@company,@menu,@id,@state,0,@user);
 INSERT dbo.TDSTDocumentWorkHistory(CompanyID,MenuCode,DocumentID,Revision,EventCode,ActorUserID,StateJson,PolicyJson)
 VALUES(@company,@menu,@id,0,'APPROVED',@user,@state,@policy);
 IF @menu='69002'
 UPDATE dbo.TDSTDocumentWorkHistory
 SET StateJson=JSON_MODIFY(JSON_MODIFY(JSON_MODIFY(StateJson,'$.TimingVersion',1),'$.StageStandards',
   JSON_QUERY((SELECT JSON_QUERY(SettingsJson,'$.stages') FROM dbo.TDAPPurchaseStandardTime WHERE CompanyID=@company))),
   '$.TimeSettings',JSON_QUERY((SELECT SettingsJson FROM dbo.TDAPPurchaseStandardTime WHERE CompanyID=@company)))
 WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=@id AND Revision=0;
END;
""";
        Add(command, "@company", companyId); Add(command, "@menu", menuCode); Add(command, "@id", documentId);
        Add(command, "@user", actorUserId); Add(command, "@state", System.Text.Json.JsonSerializer.Serialize(Initial(policy, responsibleUserId)));
        Add(command, "@policy", System.Text.Json.JsonSerializer.Serialize(policy));
        await command.ExecuteNonQueryAsync(ct);
    }

    public static State Apply(State state, IReadOnlyCollection<string> policy, string action,
        long requesterUserId, long actorUserId, long? assigneeUserId = null, int? score = null, bool teamAssignment = false, bool requesterProxy = false, bool workerProxy = false, bool evaluationAfterClose = false)
    {
        if (requesterUserId <= 0 || actorUserId <= 0) throw new InvalidOperationException("ไม่พบผู้ทำรายการ");
        action = action.Trim().ToUpperInvariant();
        if (evaluationAfterClose && action == "EVALUATE")
        {
            if ((actorUserId != requesterUserId && !requesterProxy) || state.Status != "COMPLETED" ||
                (!policy.Contains(SendEvaluation) && !policy.Contains("EVALUATE_LATER")) ||
                (policy.Contains("ACKNOWLEDGED") && !state.Done.Contains("ACKNOWLEDGED")) ||
                state.EvaluationCompleted || score is < 1 or > 5 or null)
                throw new InvalidOperationException("ประเมินได้หลังปิดงานและรับทราบตามขั้นตอนที่กำหนด");
            return state with { EvaluationCompleted = true, Done = [..state.Done, "EVALUATE"] };
        }
        if (evaluationAfterClose && action == "REQUESTER_RETURN" && state.Status == "COMPLETED" &&
            policy.Contains("ACKNOWLEDGED") && !state.Done.Contains("ACKNOWLEDGED") &&
            state.ResponsibleUserId is > 0 && (actorUserId == requesterUserId || requesterProxy))
            return state with {
                Status = "RETURNED", ResumeStatus = "IN_PROGRESS", EvaluationCompleted = false,
                Done = state.Done.Where(step => step is not ("FINISH_WORK" or "COMPLETED" or "REQUESTER_CLOSE" or "ACKNOWLEDGED" or "EVALUATE" or "SAVE_WORK")).ToArray()
            };
        if (policy.Contains("FINISH_WORK"))
        {
            bool ready = state.Done.Contains("FINISH_WORK");
            bool closed = state.Status == "COMPLETED";
            bool requesterCloses = policy.Contains("REQUESTER_CLOSE");
            bool evaluation = policy.Contains(SendEvaluation) || policy.Contains("EVALUATE_LATER");
            if (action == "REQUESTER_RETURN" && ready && !closed && (actorUserId == requesterUserId || requesterProxy))
                return state with { Status = "RETURNED", ResumeStatus = "IN_PROGRESS", EvaluationCompleted = false,
                    Done = state.Done.Where(step => step is not ("FINISH_WORK" or "EVALUATE")).ToArray() };
            if ((action == "REQUESTER_CLOSE" && requesterCloses && (actorUserId == requesterUserId || requesterProxy) ||
                 action == "COMPLETED" && !requesterCloses && (actorUserId == state.ResponsibleUserId || workerProxy)) &&
                ready && !closed && !evaluationAfterClose && policy.Contains(SendEvaluation) && !state.EvaluationCompleted)
                throw new InvalidOperationException("กรุณาประเมินผลก่อนปิดงาน");
            if (action=="EVALUATE" && evaluation && ready && (!evaluationAfterClose || (closed && (!policy.Contains("ACKNOWLEDGED") || state.Done.Contains("ACKNOWLEDGED")))) && (actorUserId==requesterUserId || requesterProxy) && !state.EvaluationCompleted && score is >=1 and <=5)
                return state with {Status=closed?"COMPLETED":"EVALUATED",EvaluationCompleted=true,Done=[..state.Done,action]};
            if ((action=="REQUESTER_CLOSE" && requesterCloses && (actorUserId==requesterUserId || requesterProxy) ||
                 action=="COMPLETED" && !requesterCloses && (actorUserId==state.ResponsibleUserId || workerProxy)) &&
                 ready && !closed && (evaluationAfterClose || !policy.Contains(SendEvaluation) || state.EvaluationCompleted))
                return state with {Status="COMPLETED",Done=[..state.Done,action]};
            if (action=="FINISH_WORK" && !ready && !closed && state.Status is not ("PAUSED" or "RETURNED") &&
                (state.ResponsibleUserId==null || state.ResponsibleUserId==actorUserId || workerProxy) &&
                new[]{"RECEIVE_WORK","ASSIGN_RESPONSIBILITY","START_WORK"}.All(step=>!policy.Contains(step)||state.Done.Contains(step)))
                return state with {Status=evaluation && !evaluationAfterClose?"WAITING_EVALUATION":"WORK_FINISHED",ResponsibleUserId=state.ResponsibleUserId??actorUserId,Done=[..state.Done,action]};
            if (action is "FINISH_WORK" or "COMPLETED" or "REQUESTER_CLOSE" or "EVALUATE" or "SEND_EVALUATION" or "EVALUATE_LATER" || ready && action!="ACKNOWLEDGED")
                throw new InvalidOperationException("ไม่สามารถดำเนินการในขั้นตอนนี้");
        }
        if (action == "EVALUATE")
        {
            if ((!requesterProxy && actorUserId != requesterUserId) || state.Status != "WAITING_EVALUATION" ||
                !policy.Contains(SendEvaluation) || score is < 1 or > 5 or null)
                throw new InvalidOperationException("เฉพาะผู้ขอประเมินงานที่รอประเมิน โดยให้คะแนน 1–5");
            return state with { Status = policy.Contains(CloseOnSave) || !policy.Contains("COMPLETED") ? "COMPLETED" : "EVALUATED",
                EvaluationCompleted = true, Done = [..state.Done, "EVALUATE"] };
        }
        if (action == "ACKNOWLEDGED")
        {
            if ((!requesterProxy && actorUserId != requesterUserId) || state.Status != "COMPLETED" || !policy.Contains(action) || policy.Contains("REQUESTER_CLOSE") || state.Done.Contains(action))
                throw new InvalidOperationException("รับทราบได้โดยผู้ขอหลังปิดงานเท่านั้น");
            return state with { Done = [..state.Done, action] };
        }
        if (state.Status == "COMPLETED") throw new InvalidOperationException("งานปิดแล้ว ไม่สามารถดำเนินการซ้ำ");
        var assigning = teamAssignment && action == "ASSIGN_RESPONSIBILITY" && policy.Contains(action);
        if (assigning && assigneeUserId is null or <= 0) throw new InvalidOperationException("กรุณาเลือกผู้รับผิดชอบ");
        if (assigning && state.Done.Contains(action) && state.Status != "WAITING_EVALUATION")
            return state with { ResponsibleUserId = assigneeUserId };
        if (!assigning && !workerProxy && state.ResponsibleUserId is not null && state.ResponsibleUserId != actorUserId)
            throw new InvalidOperationException("เฉพาะผู้รับผิดชอบเท่านั้นที่ดำเนินงานได้");
        if (state.Status == "WAITING_EVALUATION") throw new InvalidOperationException("ต้องรอผู้ขอประเมินก่อน");
        if (action == "RESUME")
        {
            if (state.Status is not ("PAUSED" or "RETURNED")) throw new InvalidOperationException("งานไม่ได้หยุดชั่วคราวหรือตีกลับ");
            return state with { Status = state.ResumeStatus ?? "NEW", ResumeStatus = null };
        }
        if (state.Status is "PAUSED" or "RETURNED") throw new InvalidOperationException("กรุณาดำเนินงานต่อก่อน");
        if (action == "SAVE_WORK")
        {
            if (!policy.Contains(CloseOnSave)) throw new InvalidOperationException("ไม่ได้กำหนดบันทึกพร้อมปิดงาน");
            return state with { Status = policy.Contains(SendEvaluation) && !evaluationAfterClose ? "WAITING_EVALUATION" : "COMPLETED",
                ResponsibleUserId = state.ResponsibleUserId ?? actorUserId,
                EvaluationCompleted = false, Done = [..state.Done, action] };
        }
        if (!policy.Contains(action)) throw new InvalidOperationException("ไม่ได้เลือกขั้นตอนนี้ในกำหนดหลังอนุมัติ");
        if (action is "PAUSED" or "RETURNED")
            return state with { Status = action, ResumeStatus = state.Status };
        if (state.Done.Contains(action)) throw new InvalidOperationException("ขั้นตอนนี้ดำเนินการแล้ว");
        var sequence = new[] { "RECEIVE_WORK", "ASSIGN_RESPONSIBILITY", "START_WORK", SendEvaluation, "COMPLETED" };
        var index = Array.IndexOf(sequence, action);
        if (index < 0 || sequence.Take(index).Any(x => policy.Contains(x) && !state.Done.Contains(x)))
            throw new InvalidOperationException("กรุณาดำเนินการตามลำดับที่กำหนดก่อน");
        if (action == "COMPLETED" && policy.Contains(SendEvaluation) && !state.EvaluationCompleted)
            throw new InvalidOperationException("ต้องให้ผู้ขอประเมินก่อนปิดงาน");
        if (action == "ASSIGN_RESPONSIBILITY" && (assigneeUserId is null or <= 0))
            throw new InvalidOperationException("กรุณาเลือกผู้รับผิดชอบ");
        var status = action switch {
            "RECEIVE_WORK" => "RECEIVED", "ASSIGN_RESPONSIBILITY" => "ASSIGNED", "START_WORK" => "IN_PROGRESS",
            SendEvaluation => "WAITING_EVALUATION", "COMPLETED" => "COMPLETED", _ => state.Status
        };
        return state with { Status = status, Done = [..state.Done, action],
            ResponsibleUserId = action == "ASSIGN_RESPONSIBILITY" ? assigneeUserId : action == "RECEIVE_WORK" && policy.Contains("ASSIGN_RESPONSIBILITY") ? state.ResponsibleUserId : action == "RECEIVE_WORK" ? assigneeUserId ?? state.ResponsibleUserId ?? actorUserId : state.ResponsibleUserId ?? actorUserId };
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter(); parameter.ParameterName = name; parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}
