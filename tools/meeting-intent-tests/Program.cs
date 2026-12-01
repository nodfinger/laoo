using LaooApi.Services.Assistant;

var config = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string,string?> {
    ["Assistant:Model"]="qwen3:4b-instruct-2507-q4_K_M", ["Assistant:EmbeddingModel"]="qwen3-embedding:0.6b"
}).Build();
IntentSkill[] skills = [
    new("meeting.availability","ตรวจห้องว่าง","ค้นหาห้องประชุมที่ยังว่าง",["ห้องไหนยังว่าง","เช็กเวลาว่างของห้อง"]),
    new("meeting.book","จองห้อง","สร้างรายการจองใหม่",["ขอใช้ห้องประชุม","จองห้องให้หน่อย","!ห้ามจอง"]),
    new("meeting.reschedule","เปลี่ยนเวลา","เลื่อนการจองเดิม",["ขยับเวลานัด","เลื่อนการประชุม"]),
    new("meeting.cancel","ยกเลิกการจอง","ถอนการจองเดิม",["ยกเลิกการจองห้อง","ถอนนัดประชุม","!ไม่ต้องยกเลิก"])
];
var recognizer = new HybridIntentRecognizer(config);
var cases = new (string Question,string Expected)[] {
    ("ช่วงบ่ายยังมีห้องประชุมเหลือไหม","meeting.availability"),
    ("จองห้องปรชุมทีมให้ที","meeting.book"),
    ("ขอเลื่อนเวลา ปช. ที่จองไว้","meeting.reschedule"),
    ("ห้องที่จองไว้ตอนสิบโมง ขอเป็นบ่ายสองแทนได้ไหม","meeting.reschedule"),
    ("ช่วยกันห้องประชุมให้ทีมขายพรุ่งนี้เช้าที","meeting.book"),
    ("ถอนบุ๊กกิ้งห้องอันเดิมให้ที","meeting.cancel"),
    ("ช่วยจัดการเรื่องห้องให้หน่อย","?"),
    ("อย่ายกเลิกห้องนะ","?"),
    ("ราคาน้ำมันเท่าไหร่","?")
};
var failures=0;
foreach(var (question,expected) in cases)
{
    var result=await recognizer.Recognize(question,skills,[],CancellationToken.None);
    var pass=expected=="?" ? result.Codes.Length!=1 : result.Codes.SequenceEqual([expected]);
    Console.WriteLine($"{(pass?"PASS":"FAIL")} {question} => {string.Join(",",result.Codes)} ({result.Method})");
    if(!pass) failures++;
}
var denied=await recognizer.Recognize("ยกเลิกการจองห้อง",skills[..1],[],CancellationToken.None);
if(denied.Codes.Length!=0) failures++;
Console.WriteLine($"Permission-filtered catalog: {(denied.Codes.Length==0?"PASS":"FAIL")}");
var dated=await recognizer.Recognize("หาห้องประชุมว่าง 8 ธันวาคม 2026 ตั้งแต่ 09:00 ถึง 11:30",skills,[],CancellationToken.None);
bool slotsOk=dated.Codes.SequenceEqual(["meeting.availability"]) && dated.Parameters.GetValueOrDefault("date")=="2026-12-08" &&
    dated.Parameters.GetValueOrDefault("startTime")=="09:00" && dated.Parameters.GetValueOrDefault("endTime")=="11:30";
Console.WriteLine($"Thai slots: {(slotsOk?"PASS":"FAIL")} {System.Text.Json.JsonSerializer.Serialize(dated.Parameters)}");
if(!slotsOk) failures++;
var follow=await recognizer.Recognize("ขอเวลาเดิมอีกวัน",skills,["หาห้องว่างวันที่ 2026-12-08 เวลา 09:00 ถึง 10:00"],CancellationToken.None);
if(follow.Codes.Length==1 && !follow.Codes.Contains("meeting.availability")) failures++;
Console.WriteLine($"Follow-up (availability or clarification): {string.Join(",",follow.Codes)}");
var vectors=await new LocalAssistantModel(config).EmbedAsync(["ขอเลื่อนเวลาจองห้องประชุม","เปลี่ยนเวลานัดประชุม","ยอดค่าเบิกเดินทาง","ประวัติซ่อมเครื่องพิมพ์"],CancellationToken.None);
static double Dot(float[] a,float[] b)=>a.Zip(b,(x,y)=>(double)x*y).Sum()/Math.Sqrt(a.Sum(x=>(double)x*x)*b.Sum(x=>(double)x*x));
var retrieval=vectors!=null && Dot(vectors[0],vectors[1])>Math.Max(Dot(vectors[0],vectors[2]),Dot(vectors[0],vectors[3]));
Console.WriteLine($"Thai embedding retrieval: {(retrieval?"PASS":"FAIL")}");
if(!retrieval) failures++;
var partial=await recognizer.ReadMeetingParameters("meeting.availability","เริ่มบ่ายสองโมง",["กำลังถามเวลาเริ่ม"],CancellationToken.None);
var partialOk=partial.GetValueOrDefault("startTime")=="14:00" && !partial.ContainsKey("endTime") && !partial.ContainsKey("date");
Console.WriteLine($"Missing slots stay missing: {(partialOk?"PASS":"FAIL")} {System.Text.Json.JsonSerializer.Serialize(partial)}");
if(!partialOk) failures++;
Console.WriteLine($"Failures: {failures}");
return failures==0 ? 0 : 1;
