using Laoo.Shared.Contracts;

if (!ImmediateApprovalPolicy.ShouldApprove(true,true,10,10)) throw new Exception("Selected document owner must be approved immediately.");
if (ImmediateApprovalPolicy.ShouldApprove(false,true,10,10) || ImmediateApprovalPolicy.ShouldApprove(true,false,10,10) || ImmediateApprovalPolicy.ShouldApprove(true,true,10,11) || ImmediateApprovalPolicy.ShouldApprove(true,true,0,0)) throw new Exception("Immediate approval must not bypass scope or ownership.");

static void Check(string action,string status,string? prior,bool owner,bool approver,bool returns,bool cancels,bool hold,string? expected)
{
    var actual=ApprovalDocumentActions.Resolve(action,status,prior,owner,approver,returns,cancels,hold);
    if(actual!=expected) throw new Exception($"{action}/{status}: expected {expected}, got {actual}");
}
foreach(var state in new[]{"DRAFT","RETURNED","PENDING"}) {
    Check("HOLD",state,null,true,false,true,true,true,"HOLD");
    Check("HOLD",state,null,false,true,true,true,true,state=="PENDING" ? "HOLD" : null);
    Check("HOLD",state,null,true,false,true,true,false,null);
    Check("RESUME","HOLD",state,true,false,false,false,false,state);
}
foreach(var state in new[]{"DRAFT","RETURNED","HOLD","PENDING"}) {
    Check("CANCEL",state,null,true,false,true,true,true,"CANCELLED");
    Check("CANCEL",state,null,true,false,true,false,true,null);
}
Check("RETURN","PENDING",null,false,true,true,true,true,"RETURNED");
Check("RETURN","PENDING",null,true,false,true,true,true,null);
Check("RETURN","PENDING",null,false,true,false,true,true,null);
Check("CANCEL","PENDING",null,false,true,true,true,true,null);
Check("CANCEL","DRAFT",null,false,true,true,true,true,null);
foreach(var action in new[]{"RETURN","CANCEL","HOLD","RESUME"}) {
    Check(action,"CANCELLED","PENDING",true,true,true,true,true,null);
    Check(action,"APPROVED","PENDING",true,true,true,true,true,null);
}
Console.WriteLine("Approval document status and permission matrix passed.");
