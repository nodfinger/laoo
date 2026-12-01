namespace Laoo.Shared.Contracts;

public static class ApprovalDocumentActions
{
    public static string? Resolve(string action,string status,string? prior,bool ownerCanEdit,bool currentApprover,bool allowReturn,bool allowCancel,bool allowHold) => action switch {
        "RETURN" when allowReturn && status=="PENDING" && currentApprover => "RETURNED",
        "CANCEL" when allowCancel && ownerCanEdit && status is ("DRAFT" or "RETURNED" or "HOLD" or "PENDING") => "CANCELLED",
        "HOLD" when allowHold && ((ownerCanEdit && status is ("DRAFT" or "RETURNED" or "PENDING")) || (status=="PENDING" && currentApprover)) => "HOLD",
        "RESUME" when ownerCanEdit && status=="HOLD" && prior is ("DRAFT" or "RETURNED" or "PENDING") => prior,
        _ => null
    };
}
