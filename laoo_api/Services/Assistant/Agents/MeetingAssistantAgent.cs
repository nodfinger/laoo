namespace LaooApi.Services.Assistant;

/// <summary>Meeting agent configuration; permitted actions are registered explicitly.</summary>
public static class MeetingAssistantAgent
{
    public static string[] RequiredParameters(string code) => code switch
    {
        "meeting.availability" => ["date","startTime","endTime"],
        "meeting.book" => ["room","date","startTime","endTime","subject"],
        "meeting.reschedule" => ["booking","date","startTime","endTime"],
        "meeting.cancel" => ["booking"],
        _ => []
    };

    public static readonly AssistantAgent Definition = new(
        "meeting", "น้องห้องประชุม", "น้องห้องประชุม พร้อมช่วยเหลือเรื่องห้องประชุม",
        [AssistantCapabilities.MeetingAvailability.Id, AssistantCapabilities.MeetingBook.Id, AssistantCapabilities.MeetingReschedule.Id, AssistantCapabilities.MeetingCancel.Id, AssistantCapabilities.MeetingOwnBookings.Id, AssistantCapabilities.MeetingInvitations.Id]);
}
