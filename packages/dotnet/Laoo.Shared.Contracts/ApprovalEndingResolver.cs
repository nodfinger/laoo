namespace Laoo.Shared.Contracts;

/// <summary>Chooses the ending for an actual approval sequence.</summary>
public static class ApprovalEndingResolver
{
    public static string Resolve(int stepNo,int totalSteps,string? finalEnding,IReadOnlyDictionary<int,string> endings)
    {
        if(stepNo<1 || totalSteps<1 || stepNo>totalSteps) throw new ArgumentOutOfRangeException(nameof(stepNo));
        if(stepNo==totalSteps && !string.IsNullOrWhiteSpace(finalEnding)) return finalEnding.Trim();
        return endings.TryGetValue(stepNo,out var value) ? value.Trim() : "";
    }
}
