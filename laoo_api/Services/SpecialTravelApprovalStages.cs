using Microsoft.Data.SqlClient;

namespace LaooApi.Services;

/// <summary>Adapts a resolved segment to the travel document's stage store.</summary>
public static class SpecialTravelApprovalStages
{
    public static async Task<int> AppendAsync(SqlConnection db, SqlTransaction tx, long companyId,
        long claimId, int firstStep, IReadOnlyList<SpecialApprovalPlan.ResolvedStep> steps,
        CancellationToken token)
    {
        var converted = Convert(firstStep, steps);
        await TravelApprovalStageStore.AppendAsync(db, tx, companyId, claimId, converted, token);
        return firstStep + steps.Count - 1;
    }

    public static IReadOnlyList<ApprovalPositionResolver.Stage> Convert(int firstStep,
        IReadOnlyList<SpecialApprovalPlan.ResolvedStep> steps)
    {
        if (firstStep <= 0 || steps.Count == 0) throw new ArgumentException("ไม่พบลำดับอนุมัติ");
        var converted = new List<ApprovalPositionResolver.Stage>();
        for (var i = 0; i < steps.Count; i++)
        {
            var positions = new List<ApprovalPositionResolver.Position>();
            foreach (var group in steps[i].Groups)
            {
                // The stage store needs a key even for explicitly named staff.
                // The reserved prefix distinguishes those slots from job codes.
                var code = group.Key.StartsWith("employee:", StringComparison.Ordinal)
                    ? "#" + group.Key[9..] : group.Key;
                if (string.IsNullOrWhiteSpace(code) || code.Length > 20 ||
                    (code.StartsWith('#') && !group.Key.StartsWith("employee:", StringComparison.Ordinal)))
                    throw new InvalidOperationException("รหัสตำแหน่งสำหรับลำดับอนุมัติไม่ถูกต้อง");
                positions.Add(new(code, "ANY", group.EmployeeIds));
            }
            converted.Add(new(firstStep + i, steps[i].Condition, positions));
        }
        return converted;
    }
}
