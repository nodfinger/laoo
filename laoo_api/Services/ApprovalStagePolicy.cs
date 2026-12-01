namespace LaooApi.Services;

/// <summary>
/// Pure policy for a stage whose configured positions may each have several
/// eligible employees. A position is complete when one of its employees has
/// approved; the configured condition applies across positions.
/// </summary>
public static class ApprovalStagePolicy
{
    public sealed record Position(string Code, IReadOnlySet<long> EligibleEmployees);

    public sealed record Decision(long EmployeeId, IReadOnlySet<string> PositionCodes);

    public sealed record Evaluation(bool Complete, IReadOnlySet<string> ApprovedPositions,
        IReadOnlySet<long> EligibleEmployees);

    public static Evaluation Evaluate(
        string condition,
        IReadOnlyList<Position> positions,
        IReadOnlyList<Decision> approvals)
    {
        if (condition is not ("ANY" or "ALL"))
            throw new ArgumentException("Unknown approval condition.", nameof(condition));
        if (positions.Count == 0 || positions.Any(p => string.IsNullOrWhiteSpace(p.Code) || p.EligibleEmployees.Count == 0))
            throw new ArgumentException("Every approval position must have eligible employees.", nameof(positions));
        if (positions.Select(p => p.Code).Distinct(StringComparer.Ordinal).Count() != positions.Count)
            throw new ArgumentException("Duplicate positions in approval stage.", nameof(positions));

        var approved = new HashSet<string>(StringComparer.Ordinal);
        foreach (var decision in approvals)
            foreach (var position in positions)
                if (decision.PositionCodes.Contains(position.Code) && position.EligibleEmployees.Contains(decision.EmployeeId))
                    approved.Add(position.Code);

        var complete = condition == "ANY" ? approved.Count > 0 : approved.Count == positions.Count;
        var eligible = complete
            ? new HashSet<long>()
            : positions.Where(p => !approved.Contains(p.Code)).SelectMany(p => p.EligibleEmployees).ToHashSet();
        return new Evaluation(complete, approved, eligible);
    }
}
