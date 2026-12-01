using Laoo.Shared.Contracts;

namespace LaooApi.Services;

public static class SeniorSupervisorChain
{
    public sealed record Supervisor(long Id, string Level, bool Available);

    public static IReadOnlyList<long> Resolve(
        long ownerId, string ownerLevel, int count, IReadOnlyList<string> sortedLevels,
        IReadOnlyList<ApprovalLevel> levels, IReadOnlyList<(long Id, string Level)> unitSupervisors,
        IReadOnlyDictionary<long, Supervisor> seniorTree)
    {
        var position = sortedLevels.ToList().FindIndex(x => string.Equals(x, ownerLevel, StringComparison.OrdinalIgnoreCase));
        if (position < 0) throw new InvalidOperationException("ไม่พบระดับตำแหน่งของผู้ขอในรายการระดับ");
        var result = new List<long>();
        var currentEmployee = ownerId;
        var currentLevel = ownerLevel;
        for (var i = position - 1; i >= 0 && result.Count < count; i--)
        {
            if (seniorTree.TryGetValue(currentEmployee, out var assigned))
            {
                if (!assigned.Available || !string.Equals(assigned.Level, sortedLevels[i], StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException("ผู้บังคับบัญชาในสายระดับสูงไม่พร้อมใช้งานหรือระดับไม่ตรง กรุณาตรวจสอบการตั้งค่า");
                if (result.Contains(assigned.Id) || assigned.Id == ownerId)
                    throw new InvalidOperationException("สายผู้บังคับบัญชามีข้อมูลซ้ำ กรุณาตรวจสอบการตั้งค่า");
                result.Add(assigned.Id);
                currentEmployee = assigned.Id;
                currentLevel = assigned.Level;
                continue;
            }
            var level = levels.FirstOrDefault(x => string.Equals(x.Code, currentLevel, StringComparison.OrdinalIgnoreCase));
            var label = (string.IsNullOrWhiteSpace(level?.ShortCode) ? level?.Name : level.ShortCode)?.Trim() ?? "";
            if (seniorTree.Count > 0 && (label.Equals("R2", StringComparison.OrdinalIgnoreCase) || label.Equals("R3", StringComparison.OrdinalIgnoreCase)))
                throw new InvalidOperationException("ไม่พบผู้บังคับบัญชาระดับสูงในสาย กรุณาตรวจสอบการตั้งค่า");
            var matches = unitSupervisors.Where(x => string.Equals(x.Level, sortedLevels[i], StringComparison.OrdinalIgnoreCase)).Select(x => x.Id).Distinct().ToArray();
            if (matches.Length > 1) throw new InvalidOperationException("พบผู้บังคับบัญชาหลายคนในระดับเดียวกัน กรุณาตรวจการตั้งค่า");
            var targetLevel = levels.FirstOrDefault(x => string.Equals(x.Code, sortedLevels[i], StringComparison.OrdinalIgnoreCase));
            var targetLabel = (string.IsNullOrWhiteSpace(targetLevel?.ShortCode) ? targetLevel?.Name : targetLevel.ShortCode)?.Trim() ?? "";
            if (seniorTree.Count > 0 && matches.Length == 0 && targetLabel.Equals("R3", StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("ไม่พบผู้บังคับบัญชาระดับ R3 ของผู้จัดทำ กรุณาตรวจสอบการตั้งค่า");
            if (matches.Length == 1) { result.Add(matches[0]); currentEmployee = matches[0]; currentLevel = sortedLevels[i]; }
        }
        if (result.Count != count) throw new InvalidOperationException("ไม่พบผู้บังคับบัญชาที่มีระดับสูงกว่าครบตามจำนวนที่กำหนด");
        return result;
    }
}
