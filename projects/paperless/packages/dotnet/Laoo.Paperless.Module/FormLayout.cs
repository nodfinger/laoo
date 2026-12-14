using System.Text.Json;
using System.Globalization;

namespace LaooPaperlessModule;

public static class FormLayout
{
    static readonly HashSet<string> Types = ["heading", "note", "text", "textarea", "number", "boundedNumber", "date", "time", "select", "checklist", "checkbox", "file", "tabs", "sum"];

    static bool OptionalBound(JsonElement f, string key, out double? value)
    {
        value = null;
        if (!f.TryGetProperty(key, out var element)) return true;
        if (element.ValueKind != JsonValueKind.String) return false;
        if (string.IsNullOrWhiteSpace(element.GetString())) return true;
        if (!double.TryParse(element.GetString(), NumberStyles.Float, CultureInfo.InvariantCulture, out var n) || !double.IsFinite(n)) return false;
        value = n;
        return true;
    }

    static bool ValidSelect(JsonElement field)
    {
        static string? Text(JsonElement node, string key) =>
            node.ValueKind == JsonValueKind.Object && node.TryGetProperty(key, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
        if (!field.TryGetProperty("source", out var source))
            return field.TryGetProperty("options", out var options) && options.ValueKind == JsonValueKind.Array && options.GetArrayLength() > 0
                && options.EnumerateArray().All(v => v.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(v.GetString()));
        if (Text(source, "mode") == "lookup")
            return (Text(source, "dataset"), Text(source, "column")) is ("items", "itemCode" or "itemName") or ("units", "code" or "name") or ("departments", "id" or "name");
        if (Text(source, "mode") != "fixed" || !source.TryGetProperty("items", out var items) || items.ValueKind != JsonValueKind.Array || items.GetArrayLength() == 0) return false;
        var ids = new HashSet<string>();
        return items.EnumerateArray().All(i => Text(i, "id") is string id && !string.IsNullOrWhiteSpace(id) && ids.Add(id) && !string.IsNullOrWhiteSpace(Text(i, "label")));
    }
    public static bool IsValid(JsonElement layout, bool publish)
    {
        var ids = new HashSet<string>();
        bool hasInput = false;
        bool Items(JsonElement node, string key, out JsonElement items)
        {
            items = default;
            return node.ValueKind == JsonValueKind.Object && node.TryGetProperty(key, out items) && items.ValueKind == JsonValueKind.Array;
        }
        bool Named(JsonElement node) => node.ValueKind == JsonValueKind.Object && node.TryGetProperty("name", out var name)
            && name.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(name.GetString()) && name.GetString()!.Length <= 200;
        bool Cards(JsonElement parent, int depth)
        {
            if (depth > 8 || !Items(parent, "cards", out var cards)) return false;
            var numeric = new HashSet<string>();
            var references = new List<string>();
            foreach (var card in cards.EnumerateArray())
            {
                if (card.ValueKind != JsonValueKind.Object || !card.TryGetProperty("name", out var name) || name.ValueKind != JsonValueKind.String
                    || name.GetString()!.Length > 200 || !Items(card, "rows", out var rows)) return false;
                foreach (var row in rows.EnumerateArray())
                {
                    if (!Items(row, "fields", out var fields) || !row.TryGetProperty("columns", out var count)
                        || count.ValueKind != JsonValueKind.Number || !count.TryGetInt32(out var cols) || cols is < 1 or > 4 || fields.GetArrayLength() > cols) return false;
                    foreach (var f in fields.EnumerateArray())
                    {
                        if (!Named(f) || !f.TryGetProperty("id", out var id) || id.ValueKind != JsonValueKind.String || string.IsNullOrWhiteSpace(id.GetString())
                           || !ids.Add(id.GetString()!) || !f.TryGetProperty("type", out var kind) || kind.ValueKind != JsonValueKind.String || !Types.Contains(kind.GetString()!)) return false;
                        var type = kind.GetString();
                        if (type == "tabs")
                        {
                            if (!Items(f,"tabs",out var tabs) || tabs.GetArrayLength()==0) return false;
                            foreach (var tab in tabs.EnumerateArray()) if (!Named(tab) || !Cards(tab,depth+1)) return false;
                        }
                        else if (type == "sum")
                        {
                            if (!Items(f,"sources",out var sources) || (publish && sources.GetArrayLength()==0)) return false;
                            var unique = new HashSet<string>();
                            foreach (var src in sources.EnumerateArray())
                            {
                                if (src.ValueKind != JsonValueKind.String || !unique.Add(src.GetString()!)) return false;
                                references.Add(src.GetString()!);
                            }
                            if (f.TryGetProperty("operators",out var ops) && (ops.ValueKind != JsonValueKind.Object ||
                                ops.EnumerateObject().Any(o=>o.Value.ValueKind != JsonValueKind.String || o.Value.GetString() is not ("+" or "−" or "×" or "÷")))) return false;
                        }
                        else if (type is not ("heading" or "note"))
                        {
                            hasInput = true;
                            if (type is "number" or "boundedNumber") numeric.Add(id.GetString()!);
                            if (type == "boundedNumber" && (!OptionalBound(f,"min",out var min) || !OptionalBound(f,"max",out var max)
                                || (f.TryGetProperty("checkBounds",out var check) && check.ValueKind == JsonValueKind.True && min > max))) return false;
                            if (type == "checklist" && (!f.TryGetProperty("visibleRows", out var height) || height.ValueKind != JsonValueKind.Number || !height.TryGetInt32(out int rowsVisible) || rowsVisible < 1)) return false;
                            if ((type is "select" or "checklist") && !ValidSelect(f)) return false;
                        }
                    }
                }
            }
            return !publish || references.All(numeric.Contains);
        }
        return Cards(layout,0) && (!publish || hasInput);
    }
}
