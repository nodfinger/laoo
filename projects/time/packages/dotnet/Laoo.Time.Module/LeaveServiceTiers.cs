using System.Text.Json;

namespace LaooTimeModule;

public sealed record LeaveServiceTier(int Months, decimal Quantity);

public static class LeaveServiceTiers
{
    public static List<LeaveServiceTier>? Parse(string? json)
    {
        if (string.IsNullOrWhiteSpace(json)) return null;
        using var document = JsonDocument.Parse(json);
        if (document.RootElement.ValueKind != JsonValueKind.Object) return null;
        if (!document.RootElement.TryGetProperty("serviceTiers", out var tiers)) return null;
        if (tiers.ValueKind != JsonValueKind.Array) throw new InvalidOperationException("ขั้นอายุงานไม่ถูกต้อง");
        var result = new List<LeaveServiceTier>();
        foreach (var tier in tiers.EnumerateArray())
        {
            if (!tier.TryGetProperty("months", out var months) || !months.TryGetInt32(out var monthCount) ||
                monthCount < 0 || monthCount > 1200 || !tier.TryGetProperty("quantity", out var quantity) ||
                !quantity.TryGetDecimal(out var amount) || amount < 0 || amount > 1000000)
                throw new InvalidOperationException("ขั้นอายุงานหรือจำนวนสิทธิ์ไม่ถูกต้อง");
            result.Add(new LeaveServiceTier(monthCount, amount));
        }
        if (result.Count == 0 || result.Select(t => t.Months).Distinct().Count() != result.Count)
            throw new InvalidOperationException("กรุณากำหนดขั้นอายุงานและตรวจสอบขั้นที่ซ้ำกัน");
        return result.OrderBy(t => t.Months).ToList();
    }

    public static decimal AnnualQuantity(DateOnly start, int year, IReadOnlyList<LeaveServiceTier> tiers)
    {
        decimal total = 0;
        for (var month = 1; month <= 12; month++)
        {
            var monthEnd = new DateOnly(year, month, DateTime.DaysInMonth(year, month));
            if (monthEnd < start) continue;
            decimal quantity = 0;
            foreach (var tier in tiers)
                if (start.AddMonths(tier.Months) <= monthEnd) quantity = tier.Quantity;
            total += quantity;
        }
        return Math.Ceiling(total / 6m) / 2m;
    }
}
