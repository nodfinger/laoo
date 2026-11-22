namespace Laoo.Shared.Contracts;

public static class ImmediateApprovalPolicy
{
    public static bool ShouldApprove(bool approvalEnabled, bool requesterSelected, long ownerUserId, long actingUserId) =>
        approvalEnabled && requesterSelected && ownerUserId > 0 && ownerUserId == actingUserId;
}
