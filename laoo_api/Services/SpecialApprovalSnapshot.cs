using System.Text.Json;
using System.Text.Json.Serialization;

namespace LaooApi.Services;

/// <summary>
/// A submitted document owns its route definition. Later edits to a catalogue
/// pattern must not change the route of a document already in progress.
/// </summary>
public static class SpecialApprovalSnapshot
{
    public sealed record Snapshot(int Version, IReadOnlyList<SpecialApprovalPlan.Segment> Segments, string LevelOrderMethod = "SEQUENCE");

    private static readonly JsonSerializerOptions Options = new(JsonSerializerDefaults.Web)
    {
        Converters = { new JsonStringEnumConverter() }
    };

    public static string Create(IReadOnlyList<SpecialApprovalPlan.Segment> segments, string levelOrderMethod = "SEQUENCE")
    {
        SpecialApprovalPlan.Validate(segments);
        if (levelOrderMethod is not ("NAME" or "SHORTCODE" or "SEQUENCE"))
            throw new ArgumentException("ลำดับระดับตำแหน่งไม่ถูกต้อง");
        // JSON is an immutable deep copy, including selected employees and positions.
        return JsonSerializer.Serialize(new Snapshot(1, segments, levelOrderMethod), Options);
    }

    public static Snapshot Read(string json)
    {
        Snapshot? snapshot;
        try { snapshot = JsonSerializer.Deserialize<Snapshot>(json, Options); }
        catch (JsonException) { throw new InvalidOperationException("ข้อมูลสายอนุมัติที่บันทึกไว้ไม่ถูกต้อง"); }
        if (snapshot is null || snapshot.Version != 1 || snapshot.LevelOrderMethod is not ("NAME" or "SHORTCODE" or "SEQUENCE") || snapshot.Segments is null || snapshot.Segments.Any(s => s is null || s.Positions is null || s.Employees is null))
            throw new InvalidOperationException("ข้อมูลสายอนุมัติที่บันทึกไว้ไม่ถูกต้อง");
        try { SpecialApprovalPlan.Validate(snapshot.Segments); }
        catch (ArgumentException) { throw new InvalidOperationException("ข้อมูลสายอนุมัติที่บันทึกไว้ไม่ถูกต้อง"); }
        return snapshot;
    }
}
