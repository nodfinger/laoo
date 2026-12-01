namespace LaooApi.Services;

/// <summary>Rules shared by document adapters for a mixed approval route.</summary>
public static class SpecialApprovalPlan
{
    public enum Kind { Level, Position, Employee }

    public sealed record Segment(Kind Type, int? LevelsUp, string Condition,
        IReadOnlyList<string> Positions, IReadOnlyList<long> Employees);

    public static void Validate(IReadOnlyList<Segment> segments)
    {
        if (segments.Count is 0 or > 100)
            throw new ArgumentException("กรุณากำหนดลำดับอนุมัติอย่างน้อยหนึ่งลำดับ");
        var employees = new HashSet<long>();
        foreach (var segment in segments)
        {
            if (segment.Condition is not ("ANY" or "ALL"))
                throw new ArgumentException("เงื่อนไขการอนุมัติไม่ถูกต้อง");
            switch (segment.Type)
            {
                case Kind.Level when segment.Condition == "ANY" && segment.LevelsUp is > 0 and <= 50 && segment.Positions.Count == 0 && segment.Employees.Count == 0:
                    break;
                case Kind.Position when segment.LevelsUp is null && segment.Positions.Count > 0 && segment.Employees.Count == 0:
                    if (segment.Positions.Any(p => string.IsNullOrWhiteSpace(p) || p.Trim().Length > 20 || p.Trim().StartsWith('#') || p.Trim().StartsWith("employee:", StringComparison.OrdinalIgnoreCase)) ||
                        segment.Positions.Select(p => p.Trim()).Distinct(StringComparer.OrdinalIgnoreCase).Count() != segment.Positions.Count)
                        throw new ArgumentException("กรุณาเลือกตำแหน่งในลำดับเดียวกันไม่ซ้ำกัน");
                    break;
                case Kind.Employee when segment.LevelsUp is null && segment.Positions.Count == 0 && segment.Employees.Count > 0:
                    foreach (var employee in segment.Employees)
                        if (employee <= 0 || !employees.Add(employee))
                            throw new ArgumentException("กรุณาเลือกพนักงานไม่ซ้ำกัน");
                    break;
                default:
                    throw new ArgumentException("กรุณาระบุข้อมูลแต่ละลำดับให้ครบถ้วน");
            }
        }
    }

    /// <summary>For the first segment use the owner; later segments use the actual final approver.</summary>
    public static long LevelAnchor(int segmentIndex, long ownerEmployeeId, long? finalApproverEmployeeId)
    {
        if (segmentIndex < 0 || ownerEmployeeId <= 0)
            throw new ArgumentException("ข้อมูลผู้จัดทำหรือลำดับไม่ถูกต้อง");
        if (segmentIndex == 0) return ownerEmployeeId;
        if (finalApproverEmployeeId is not > 0)
            throw new InvalidOperationException("ยังไม่พบผู้อนุมัติคนสุดท้ายของลำดับก่อนหน้า");
        return finalApproverEmployeeId.Value;
    }

    /// <summary>Validate resolved candidates before changing any document state.</summary>
    public static void ValidateCandidates(IEnumerable<long> candidates, IEnumerable<long> earlierEmployees)
    {
        var previous = earlierEmployees.ToHashSet();
        var seen = new HashSet<long>();
        var count = 0;
        foreach (var candidate in candidates)
        {
            count++;
            if (candidate <= 0 || !seen.Add(candidate) || previous.Contains(candidate))
                throw new InvalidOperationException("พบผู้อนุมัติซ้ำ กรุณาตรวจสอบและแก้ไขรูปแบบการอนุมัติ");
        }
        if (count == 0) throw new InvalidOperationException("ไม่พบผู้อนุมัติในลำดับนี้ กรุณาตรวจสอบการตั้งค่า");
    }

    public sealed record CandidateGroup(string Key, IReadOnlyList<long> EmployeeIds);
    public sealed record ResolvedStep(string Condition, IReadOnlyList<CandidateGroup> Groups);

    /// <summary>
    /// Resolve only the segment that is ready to start. A later level segment
    /// cannot be resolved until its predecessor completes and supplies the
    /// actual last approver. The caller persists the result and decision in the
    /// same transaction and must not mark the document approved while another
    /// segment remains.
    /// </summary>
    public static async Task<IReadOnlyList<ResolvedStep>> ResolveNextAsync(
        IReadOnlyList<Segment> segments, int segmentIndex, long ownerEmployeeId,
        long? finalApproverEmployeeId, IReadOnlyCollection<long> earlierEmployees,
        Func<long, int, CancellationToken, Task<IReadOnlyList<long>>> resolveLevels,
        Func<string, CancellationToken, Task<IReadOnlyList<long>>> resolvePosition,
        Func<long, CancellationToken, Task<bool>> employeeAvailable,
        CancellationToken cancellationToken)
    {
        Validate(segments);
        if (segmentIndex < 0 || segmentIndex >= segments.Count)
            throw new ArgumentOutOfRangeException(nameof(segmentIndex));
        var segment = segments[segmentIndex];
        var prior = earlierEmployees.ToHashSet();
        prior.Add(ownerEmployeeId);
        var steps = new List<ResolvedStep>();
        if (segment.Type == Kind.Level)
        {
            var anchor = LevelAnchor(segmentIndex, ownerEmployeeId, finalApproverEmployeeId);
            var levels = await resolveLevels(anchor, segment.LevelsUp!.Value, cancellationToken);
            if (levels.Count != segment.LevelsUp.Value)
                throw new InvalidOperationException("สายผู้บังคับบัญชามีจำนวนระดับไม่ครบ กรุณาตรวจสอบการตั้งค่า");
            ValidateCandidates(levels, prior);
            foreach (var employee in levels)
            {
                if (!await employeeAvailable(employee, cancellationToken))
                    throw new InvalidOperationException("ผู้อนุมัติไม่พร้อมใช้งาน กรุณาตรวจสอบการตั้งค่า");
                steps.Add(new("ANY", [new CandidateGroup("employee:" + employee, [employee])]));
            }
            return steps;
        }
        var groups = new List<CandidateGroup>();
        if (segment.Type == Kind.Position)
        {
            foreach (var position in segment.Positions)
            {
                var employees = await resolvePosition(position.Trim(), cancellationToken);
                ValidateCandidates(employees, prior);
                foreach (var employee in employees)
                {
                    if (!await employeeAvailable(employee, cancellationToken))
                        throw new InvalidOperationException("ผู้อนุมัติไม่พร้อมใช้งาน กรุณาตรวจสอบการตั้งค่า");
                    if (!prior.Add(employee)) throw new InvalidOperationException("พบผู้อนุมัติซ้ำ กรุณาตรวจสอบและแก้ไขรูปแบบการอนุมัติ");
                }
                groups.Add(new(position.Trim(), employees.ToArray()));
            }
        }
        else
        {
            ValidateCandidates(segment.Employees, prior);
            foreach (var employee in segment.Employees)
            {
                if (!await employeeAvailable(employee, cancellationToken))
                    throw new InvalidOperationException("ผู้อนุมัติไม่พร้อมใช้งาน กรุณาตรวจสอบการตั้งค่า");
                groups.Add(new("employee:" + employee, [employee]));
            }
        }
        steps.Add(new(segment.Condition, groups));
        return steps;
    }
}
