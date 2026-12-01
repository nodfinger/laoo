namespace LaooTimeModule;

internal static class ShiftIntervals
{
    // Overlapping punches must not earn the same minute twice.
    internal static int NetMinutes(DateTime start, DateTime end,
        IEnumerable<(DateTime Start, DateTime End)> exclusions)
    {
        var cursor = start;
        var duration = TimeSpan.Zero;
        foreach (var range in exclusions.OrderBy(x => x.Start))
        {
            if (range.Start >= end) break;
            if (range.End <= cursor || range.End <= range.Start) continue;
            if (range.Start > cursor) duration += range.Start - cursor;
            cursor = range.End;
        }
        if (end > cursor) duration += end - cursor;
        return (int)duration.TotalMinutes;
    }
}
