using System.Data;
using System.Security.Claims;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
namespace LaooTimeModule.Controllers;

[ApiController,Authorize,Route("api/time/rotation-patterns")]
public sealed partial class RotationPatternsController(IConfiguration configuration):ControllerBase
{
 private const string MenuCode="27003";
 public sealed record DayRequest(int DayNo,bool IsDayOff,long? ShiftTemplateId);
 public sealed record RenameRequest(string? Name,string? RowVersion);
 public sealed record RotationPatternSaveRequest(string PatternCode,string PatternName,string? DescriptionText,bool IsActive,DateOnly EffectiveFrom,int CycleDays,List<DayRequest> Days,string? RowVersion,string? RuleCode=null,DateOnly? RuleAnchor=null,int? RuleInterval=null,string? RuleBoundaries=null,long[]? ShiftSequence=null);
 [HttpGet("actions")]public async Task<IActionResult>Actions(CancellationToken t){if(!Scope(out _,out _))return Forbid();await using var c=await Open(t);var crud=await CrudScreen(c,t);return Ok(new{menuCode=MenuCode,caption=await Caption(c,t),screenType=crud?1:0,view=await Can(c,"VIEW",t),create=crud&&await Can(c,"CREATE",t),edit=crud&&await Can(c,"EDIT",t),delete=crud&&await Can(c,"DELETE",t)});}
 [HttpGet("shift-options")]public async Task<IActionResult>Shifts(CancellationToken t){if(!Scope(out var co,out _))return Forbid();await using var c=await Open(t);if(!await Can(c,"VIEW",t))return Forbid();await using var q=new SqlCommand("SELECT ShiftTemplateID,ShiftCode,ShiftName FROM dbo.TDTMShiftTemplate WHERE CompanyID=@C AND IsActive=1 ORDER BY ShiftCode",c);Add(q,"@C",SqlDbType.BigInt,co);await using var r=await q.ExecuteReaderAsync(t);var x=new List<object>();while(await r.ReadAsync(t))x.Add(new{id=r.GetInt64(0),code=r.GetString(1),name=r.GetString(2)});return Ok(x);}
 [HttpGet("{id:long}/annual-years")]
 public async Task<IActionResult> AnnualYears(long id,CancellationToken t)
 {
  if(!Scope(out var co,out _))return Forbid();
  await using var c=await Open(t);if(!await Can(c,"VIEW",t))return Forbid();
  await using var q=new SqlCommand("""
SELECT P.RotationPatternID,V.FirstDate,P.AnnualBatchID
FROM dbo.TDTMRotationPattern P
OUTER APPLY (SELECT MIN(EffectiveFrom) AS FirstDate FROM dbo.TDTMRotationPatternVersion WHERE CompanyID=P.CompanyID AND RotationPatternID=P.RotationPatternID) V
WHERE P.CompanyID=@C AND (P.RotationPatternID=@ID OR P.AnnualBatchID=(SELECT AnnualBatchID FROM dbo.TDTMRotationPattern WHERE CompanyID=@C AND RotationPatternID=@ID))
AND V.FirstDate IS NOT NULL
ORDER BY V.FirstDate,P.RotationPatternID
""",c);
  Add(q,"@C",SqlDbType.BigInt,co);Add(q,"@ID",SqlDbType.BigInt,id);
  await using var r=await q.ExecuteReaderAsync(t);var years=new List<object>();
  while(await r.ReadAsync(t))years.Add(new{id=r.GetInt64(0),year=r.GetDateTime(1).Year,firstDate=DateOnly.FromDateTime(r.GetDateTime(1)),isAnnual=!r.IsDBNull(2)});
  return Ok(years);
 }
 [HttpGet]public async Task<IActionResult>List([FromQuery]string?search,[FromQuery]bool?isActive,[FromQuery]string?ruleCode,[FromQuery]int page=1,[FromQuery]int pageSize=30,CancellationToken t=default,[FromQuery]int? year=null){if(!Scope(out var co,out _))return Forbid();if(page<1||pageSize is<1 or>100||year is<1 or>9999)return BadRequest(new{message="หน้าหรือจำนวนรายการต่อหน้าไม่ถูกต้อง"});await using var c=await Open(t);if(!await Can(c,"VIEW",t))return Forbid();search=Clean(search);const string w="FROM dbo.TDTMRotationPattern P OUTER APPLY(SELECT TOP(1) V.RotationPatternVersionID,V.EffectiveFrom,V.CycleDays FROM dbo.TDTMRotationPatternVersion V WHERE V.CompanyID=P.CompanyID AND V.RotationPatternID=P.RotationPatternID AND V.IsActive=1 AND V.EffectiveTo IS NULL ORDER BY V.EffectiveFrom DESC)V OUTER APPLY (SELECT YEAR(MIN(F.EffectiveFrom)) AS ScheduleYear FROM dbo.TDTMRotationPatternVersion F WHERE F.CompanyID=P.CompanyID AND F.RotationPatternID=P.RotationPatternID) Y WHERE P.CompanyID=@C AND (@Year IS NULL OR Y.ScheduleYear=@Year) AND (@A IS NULL OR P.IsActive=@A) AND (@R IS NULL OR P.RuleCode=@R) AND (@S IS NULL OR P.PatternCode LIKE N'%'+@S+N'%' OR P.PatternName LIKE N'%'+@S+N'%')";await using var count=new SqlCommand($"SELECT COUNT_BIG(1) {w}",c);Bind(count,co,search,isActive);Add(count,"@R",SqlDbType.VarChar,Clean(ruleCode),12);Add(count,"@Year",SqlDbType.Int,year);var total=Convert.ToInt64(await count.ExecuteScalarAsync(t));await using var q=new SqlCommand($"SELECT P.RotationPatternID,P.PatternCode,P.PatternName,P.DescriptionText,P.IsActive,V.EffectiveFrom,V.CycleDays,CONVERT(varchar(32),CONVERT(binary(8),P.RowVersion),2),P.RuleCode,P.RuleAnchorDate,P.RuleIntervalDays,P.RuleBoundaries,P.UpdateDate,COALESCE((SELECT TOP(1) E.FullName FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID WHERE UE.CompanyID=P.CompanyID AND UE.UserID=P.UpdateBy AND UE.IsActive=1 ORDER BY E.EmployeeID),(SELECT TOP(1) COALESCE(NULLIF(U.DisplayName,''),U.Username) FROM dbo.TDADUser U WHERE U.CompanyID=P.CompanyID AND U.UserID=P.UpdateBy)),Y.ScheduleYear {w} ORDER BY P.PatternCode OFFSET @O ROWS FETCH NEXT @N ROWS ONLY",c);Bind(q,co,search,isActive);Add(q,"@R",SqlDbType.VarChar,Clean(ruleCode),12);Add(q,"@Year",SqlDbType.Int,year);Add(q,"@O",SqlDbType.Int,(page-1)*pageSize);Add(q,"@N",SqlDbType.Int,pageSize);await using var r=await q.ExecuteReaderAsync(t);var items=new List<object>();while(await r.ReadAsync(t))items.Add(new{rotationPatternId=r.GetInt64(0),patternCode=r.GetString(1),patternName=r.GetString(2),descriptionText=r.IsDBNull(3)?null:r.GetString(3),isActive=r.GetBoolean(4),effectiveFrom=r.IsDBNull(5)?null:(DateOnly?)DateOnly.FromDateTime(r.GetDateTime(5)),cycleDays=r.IsDBNull(6)?0:r.GetInt32(6),rowVersion=r.GetString(7),ruleCode=r.IsDBNull(8)?null:r.GetString(8),ruleAnchor=r.IsDBNull(9)?null:(DateOnly?)DateOnly.FromDateTime(r.GetDateTime(9)),ruleInterval=r.IsDBNull(10)?null:(int?)r.GetInt32(10),ruleBoundaries=r.IsDBNull(11)?null:r.GetString(11),updatedAt=r.IsDBNull(12)?null:(DateTime?)r.GetDateTime(12),updatedBy=r.IsDBNull(13)?null:r.GetString(13),scheduleYear=r.IsDBNull(14)?null:(int?)r.GetInt32(14)});return Ok(new{total,page,pageSize,items});}
 [HttpGet("{id:long}")]public async Task<IActionResult>Get(long id,CancellationToken t){if(!Scope(out var co,out _))return Forbid();await using var c=await Open(t);if(!await Can(c,"VIEW",t))return Forbid();await using var q=new SqlCommand("SELECT P.PatternCode,P.PatternName,P.DescriptionText,P.IsActive,V.RotationPatternVersionID,V.EffectiveFrom,V.CycleDays,CONVERT(varchar(32),CONVERT(binary(8),P.RowVersion),2),P.RuleCode,P.RuleAnchorDate,P.RuleIntervalDays,P.RuleBoundaries,V.ShiftSequence FROM dbo.TDTMRotationPattern P JOIN dbo.TDTMRotationPatternVersion V ON V.CompanyID=P.CompanyID AND V.RotationPatternID=P.RotationPatternID WHERE P.CompanyID=@C AND P.RotationPatternID=@ID AND V.IsActive=1 AND V.EffectiveTo IS NULL",c);Add(q,"@C",SqlDbType.BigInt,co);Add(q,"@ID",SqlDbType.BigInt,id);await using var r=await q.ExecuteReaderAsync(t);if(!await r.ReadAsync(t))return NotFound();var code=r.GetString(0);var name=r.GetString(1);var desc=r.IsDBNull(2)?null:r.GetString(2);var active=r.GetBoolean(3);var vid=r.GetInt64(4);var date=DateOnly.FromDateTime(r.GetDateTime(5));var cycle=r.GetInt32(6);var rv=r.GetString(7);var ruleCode=r.IsDBNull(8)?null:r.GetString(8);var ruleAnchor=r.IsDBNull(9)?null:(DateOnly?)DateOnly.FromDateTime(r.GetDateTime(9));var ruleInterval=r.IsDBNull(10)?null:(int?)r.GetInt32(10);var ruleBoundaries=r.IsDBNull(11)?null:r.GetString(11);var shiftSequence=r.IsDBNull(12)?null:System.Text.Json.JsonSerializer.Deserialize<long[]>(r.GetString(12));await r.CloseAsync();await using var d=new SqlCommand("SELECT D.DayNo,D.IsDayOff,D.ShiftTemplateID,S.ShiftCode,S.ShiftName FROM dbo.TDTMRotationDay D LEFT JOIN dbo.TDTMShiftTemplate S ON S.CompanyID=D.CompanyID AND S.ShiftTemplateID=D.ShiftTemplateID WHERE D.CompanyID=@C AND D.RotationPatternVersionID=@V ORDER BY D.DayNo",c);Add(d,"@C",SqlDbType.BigInt,co);Add(d,"@V",SqlDbType.BigInt,vid);await using var dr=await d.ExecuteReaderAsync(t);var days=new List<object>();while(await dr.ReadAsync(t))days.Add(new{dayNo=dr.GetInt32(0),isDayOff=dr.GetBoolean(1),shiftTemplateId=dr.IsDBNull(2)?null:(long?)dr.GetInt64(2),shiftCode=dr.IsDBNull(3)?null:dr.GetString(3),shiftName=dr.IsDBNull(4)?null:dr.GetString(4)});return Ok(new{rotationPatternId=id,patternCode=code,patternName=name,descriptionText=desc,isActive=active,effectiveFrom=date,cycleDays=cycle,days,rowVersion=rv,ruleCode,ruleAnchor,ruleInterval,ruleBoundaries,shiftSequence});}
 [HttpPost]public async Task<IActionResult>Create(RotationPatternSaveRequest x,CancellationToken t)=>await Save(null,x,t);
 [HttpPut("{id:long}/name")]
 public async Task<IActionResult> Rename(long id,RenameRequest request,CancellationToken t)
 {
  if(!Scope(out var co,out var user))return Forbid();
  var name=Clean(request.Name);
  if(name is null || name.Length>150)return BadRequest(new{message="กรุณาระบุชื่อรอบไม่เกิน 150 ตัวอักษร"});
  if(request.RowVersion is not {Length:16} || !request.RowVersion.All(Uri.IsHexDigit))return BadRequest(new{message="ไม่พบ Version ของข้อมูล กรุณาโหลดรายการใหม่"});
  await using var c=await Open(t);if(!await CrudScreen(c,t)||!await Can(c,"EDIT",t))return Forbid();
  await using var q=new SqlCommand("UPDATE dbo.TDTMRotationPattern SET PatternName=@Name,UpdateDate=SYSDATETIME(),UpdateBy=@U WHERE CompanyID=@C AND RotationPatternID=@ID AND RowVersion=CONVERT(binary(8),@RV,2)",c);
  Add(q,"@Name",SqlDbType.NVarChar,name,150);Add(q,"@U",SqlDbType.BigInt,user);Add(q,"@C",SqlDbType.BigInt,co);Add(q,"@ID",SqlDbType.BigInt,id);Add(q,"@RV",SqlDbType.VarChar,request.RowVersion,16);
  return await q.ExecuteNonQueryAsync(t)==1 ? NoContent() : Conflict(new{message="ข้อมูลถูกแก้ไขหรือไม่พบ กรุณาโหลดรายการใหม่แล้วลองอีกครั้ง"});
 }
 [HttpPut("{id:long}")]public async Task<IActionResult>Update(long id,RotationPatternSaveRequest x,CancellationToken t)=>await Save(id,x,t);
 private async Task<IActionResult>Save(long?id,RotationPatternSaveRequest x,CancellationToken t){if(!Scope(out var co,out var user))return Forbid();var error=Validate(x);if(error!=null)return BadRequest(new{message=error});await using var c=await Open(t);if(!await Can(c,id==null?"CREATE":"EDIT",t))return Forbid();await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,t);try{long patternId;if(id==null){await using var q=new SqlCommand("INSERT dbo.TDTMRotationPattern(CompanyID,PatternCode,PatternName,DescriptionText,IsActive,CreateBy) OUTPUT INSERTED.RotationPatternID VALUES(@C,@Code,@Name,@D,@A,@U)",c,tx);Header(q,co,user,x);patternId=Convert.ToInt64(await q.ExecuteScalarAsync(t));}else{if(x.RowVersion is not {Length:16}||!x.RowVersion.All(Uri.IsHexDigit))return BadRequest(new{message="ไม่พบ Version ของข้อมูล"});patternId=id.Value;await using var q=new SqlCommand("UPDATE dbo.TDTMRotationPattern SET PatternCode=@Code,PatternName=@Name,DescriptionText=@D,IsActive=@A,RuleCode=COALESCE(@RuleCode,RuleCode),RuleAnchorDate=COALESCE(@RuleAnchor,RuleAnchorDate),RuleIntervalDays=CASE WHEN @RuleCode IS NULL THEN RuleIntervalDays ELSE @RuleInterval END,RuleBoundaries=CASE WHEN @RuleCode IS NULL THEN RuleBoundaries ELSE @RuleBoundaries END,UpdateDate=SYSDATETIME(),UpdateBy=@U WHERE CompanyID=@C AND RotationPatternID=@ID AND RowVersion=CONVERT(binary(8),@RV,2)",c,tx);Header(q,co,user,x);Add(q,"@ID",SqlDbType.BigInt,patternId);Add(q,"@RV",SqlDbType.VarChar,x.RowVersion,32);if(await q.ExecuteNonQueryAsync(t)!=1){await tx.RollbackAsync(t);return Conflict(new{message="ข้อมูลถูกแก้ไขแล้ว กรุณาโหลดใหม่"});}}
 long versionId;await using(var find=new SqlCommand("SELECT TOP(1) RotationPatternVersionID,EffectiveFrom FROM dbo.TDTMRotationPatternVersion WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND RotationPatternID=@ID AND IsActive=1 AND EffectiveTo IS NULL",c,tx)){Add(find,"@C",SqlDbType.BigInt,co);Add(find,"@ID",SqlDbType.BigInt,patternId);await using var r=await find.ExecuteReaderAsync(t);if(await r.ReadAsync(t)){versionId=r.GetInt64(0);var start=DateOnly.FromDateTime(r.GetDateTime(1));await r.CloseAsync();if(start>x.EffectiveFrom)throw new InvalidOperationException("วันที่เริ่มใช้ต้องไม่ก่อน Version ที่บันทึกไว้");if(start==x.EffectiveFrom){await using var q=new SqlCommand("DELETE dbo.TDTMRotationDay WHERE CompanyID=@C AND RotationPatternVersionID=@V;UPDATE dbo.TDTMRotationPatternVersion SET CycleDays=@Days WHERE CompanyID=@C AND RotationPatternVersionID=@V",c,tx);Add(q,"@C",SqlDbType.BigInt,co);Add(q,"@V",SqlDbType.BigInt,versionId);Add(q,"@Days",SqlDbType.Int,x.CycleDays);await q.ExecuteNonQueryAsync(t);}else{await using var close=new SqlCommand("UPDATE dbo.TDTMRotationPatternVersion SET EffectiveTo=DATEADD(day,-1,@Date) WHERE CompanyID=@C AND RotationPatternVersionID=@V",c,tx);Add(close,"@Date",SqlDbType.Date,x.EffectiveFrom.ToDateTime(TimeOnly.MinValue));Add(close,"@C",SqlDbType.BigInt,co);Add(close,"@V",SqlDbType.BigInt,versionId);await close.ExecuteNonQueryAsync(t);versionId=await NewVersion(c,tx,co,patternId,user,x,t);}}else{await r.CloseAsync();versionId=await NewVersion(c,tx,co,patternId,user,x,t);}}
 if(x.ShiftSequence is {} slots){
 if(slots.Length>4 || slots.Any(v=>v<=0))return BadRequest(new{message="ลำดับกะไม่ถูกต้อง"});
 foreach(var shift in slots.Distinct()) if(!await OwnShift(c,tx,co,shift,t))throw new InvalidOperationException("กะที่เลือกไม่อยู่ในบริษัทหรือปิดใช้งานแล้ว");
 await using var setSequence=new SqlCommand("UPDATE dbo.TDTMRotationPatternVersion SET ShiftSequence=@S WHERE CompanyID=@C AND RotationPatternVersionID=@V",c,tx);
 Add(setSequence,"@S",SqlDbType.NVarChar,slots.Length==0?null:System.Text.Json.JsonSerializer.Serialize(slots),200);
 Add(setSequence,"@C",SqlDbType.BigInt,co);Add(setSequence,"@V",SqlDbType.BigInt,versionId);await setSequence.ExecuteNonQueryAsync(t);}
 foreach(var day in x.Days){if(day.ShiftTemplateId!=null&&!await OwnShift(c,tx,co,day.ShiftTemplateId.Value,t))throw new InvalidOperationException("พบกะที่ไม่ได้อยู่ในบริษัทหรือปิดใช้งานแล้ว");await using var q=new SqlCommand("INSERT dbo.TDTMRotationDay(CompanyID,RotationPatternVersionID,DayNo,IsDayOff,ShiftTemplateID,CreateBy)VALUES(@C,@V,@Day,@Off,@Shift,@U)",c,tx);Add(q,"@C",SqlDbType.BigInt,co);Add(q,"@V",SqlDbType.BigInt,versionId);Add(q,"@Day",SqlDbType.Int,day.DayNo);Add(q,"@Off",SqlDbType.Bit,day.IsDayOff);Add(q,"@Shift",SqlDbType.BigInt,day.ShiftTemplateId);Add(q,"@U",SqlDbType.BigInt,user);await q.ExecuteNonQueryAsync(t);}await tx.CommitAsync(t);return id==null?Created(string.Empty,new{rotationPatternId=patternId}):NoContent();}catch(InvalidOperationException e){await tx.RollbackAsync(t);return Conflict(new{message=e.Message});}catch(SqlException e)when(e.Number is 2601 or 2627){await tx.RollbackAsync(t);return Conflict(new{message="รหัสรูปแบบหรือวันที่เริ่มใช้ซ้ำกับข้อมูลเดิม"});}}
 [HttpDelete("{id:long}/annual-batch")]
 public async Task<IActionResult> DeleteAnnualBatch(long id,[FromQuery]int? year,CancellationToken t)
 {
  if(!Scope(out var co,out _))return Forbid();
  if(year is < 1 or > 9999)return BadRequest(new{message="ปีไม่ถูกต้อง"});
  await using var c=await Open(t);
  if(!await CrudScreen(c,t)||!await Can(c,"DELETE",t))return Forbid();
  await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,t);
  await using var q=new SqlCommand("""
DECLARE @Batch uniqueidentifier;
SELECT @Batch=AnnualBatchID FROM dbo.TDTMRotationPattern WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND RotationPatternID=@ID;
IF @Batch IS NULL THROW 52335,N'รอบนี้ไม่มีข้อมูลเชื่อมชุดรายปี กรุณาลบทีละรายการ',1;
DECLARE @Targets TABLE(ID bigint PRIMARY KEY);
INSERT @Targets
 SELECT P.RotationPatternID FROM dbo.TDTMRotationPattern P WITH(UPDLOCK,HOLDLOCK)
 WHERE P.CompanyID=@C AND P.AnnualBatchID=@Batch
 AND EXISTS(SELECT 1 FROM dbo.TDTMRotationPatternVersion V WHERE V.CompanyID=@C AND V.RotationPatternID=P.RotationPatternID)
 AND NOT EXISTS(SELECT 1 FROM dbo.TDTMRotationPatternVersion V WHERE V.CompanyID=@C AND V.RotationPatternID=P.RotationPatternID AND (V.EffectiveFrom<=CONVERT(date,GETDATE()) OR (@Year IS NOT NULL AND YEAR(V.EffectiveFrom)<>@Year)))
 AND NOT EXISTS(SELECT 1 FROM dbo.TDTMPeriodGroupShift G WITH(UPDLOCK,HOLDLOCK) WHERE G.CompanyID=@C AND G.RotationPatternID=P.RotationPatternID)
 AND NOT EXISTS(SELECT 1 FROM dbo.TDTMGroupShiftRotation G WITH(UPDLOCK,HOLDLOCK) WHERE G.CompanyID=@C AND G.RotationPatternID=P.RotationPatternID);
DELETE D FROM dbo.TDTMRotationDay D JOIN dbo.TDTMRotationPatternVersion V ON V.CompanyID=D.CompanyID AND V.RotationPatternVersionID=D.RotationPatternVersionID JOIN @Targets T ON T.ID=V.RotationPatternID WHERE D.CompanyID=@C;
DELETE V FROM dbo.TDTMRotationPatternVersion V JOIN @Targets T ON T.ID=V.RotationPatternID WHERE V.CompanyID=@C;
DELETE P FROM dbo.TDTMRotationPattern P JOIN @Targets T ON T.ID=P.RotationPatternID WHERE P.CompanyID=@C;
SELECT COUNT(*) FROM @Targets;
""",c,tx);
  Add(q,"@C",SqlDbType.BigInt,co); Add(q,"@ID",SqlDbType.BigInt,id); Add(q,"@Year",SqlDbType.Int,year);
  try{var count=Convert.ToInt32(await q.ExecuteScalarAsync(t));await tx.CommitAsync(t);return Ok(new{deleted=count});}
  catch(SqlException e) when(e.Number is 52335 or 547){await tx.RollbackAsync(t);return Conflict(new{message=e.Number==52335?e.Message:"รอบมีข้อมูลอ้างอิง ไม่สามารถลบได้"});}
 }
 [HttpDelete("{id:long}")]
 public async Task<IActionResult> Delete(long id,[FromQuery]string rowVersion,CancellationToken t)
 {
  if(!Scope(out var co,out _))return Forbid();
  await using var c=await Open(t);
  if(!await CrudScreen(c,t)||!await Can(c,"DELETE",t))return Forbid();
  if(rowVersion is not {Length:16}||!rowVersion.All(Uri.IsHexDigit))
   return BadRequest(new{message="ไม่พบ Version ของข้อมูล กรุณาโหลดใหม่"});
  await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,t);
  await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDTMRotationPattern WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND RotationPatternID=@ID)
 THROW 52333,N'ไม่พบรูปแบบในบริษัทนี้',1;
IF NOT EXISTS(SELECT 1 FROM dbo.TDTMRotationPattern WHERE CompanyID=@C AND RotationPatternID=@ID AND RowVersion=CONVERT(binary(8),@RV,2))
 THROW 52334,N'ข้อมูลถูกแก้ไขแล้ว กรุณาโหลดใหม่',1;
IF EXISTS(SELECT 1 FROM dbo.TDTMGroupShiftRotation WHERE CompanyID=@C AND RotationPatternID=@ID) OR EXISTS(SELECT 1 FROM dbo.TDTMPeriodGroupShift WHERE CompanyID=@C AND RotationPatternID=@ID)
 THROW 52332,N'รูปแบบนี้ถูกใช้กับกลุ่มแล้ว ไม่สามารถลบได้',1;
DELETE D FROM dbo.TDTMRotationDay D
 JOIN dbo.TDTMRotationPatternVersion V ON V.CompanyID=D.CompanyID AND V.RotationPatternVersionID=D.RotationPatternVersionID
 WHERE V.CompanyID=@C AND V.RotationPatternID=@ID;
DELETE FROM dbo.TDTMRotationPatternVersion WHERE CompanyID=@C AND RotationPatternID=@ID;
DELETE FROM dbo.TDTMRotationPattern WHERE CompanyID=@C AND RotationPatternID=@ID AND RowVersion=CONVERT(binary(8),@RV,2);
SELECT @@ROWCOUNT;
""",c,tx);
  Add(q,"@C",SqlDbType.BigInt,co);
  Add(q,"@ID",SqlDbType.BigInt,id);
  Add(q,"@RV",SqlDbType.VarChar,rowVersion,32);
  try{
   if(Convert.ToInt32(await q.ExecuteScalarAsync(t))!=1){await tx.RollbackAsync(t);return Conflict(new{message="ข้อมูลถูกแก้ไขแล้ว กรุณาโหลดใหม่"});}
   await tx.CommitAsync(t);return NoContent();
  }
  catch(SqlException e)when(e.Number is 52332 or 52334 or 547){await tx.RollbackAsync(t);return Conflict(new{message="ลบรูปแบบไม่ได้",description=e.Number==547?"รูปแบบนี้มีข้อมูลอื่นอ้างอิงอยู่":e.Message});}
  catch(SqlException e)when(e.Number==52333){await tx.RollbackAsync(t);return Forbid();}
 }
 private static async Task<bool> CrudScreen(SqlConnection c,CancellationToken t)
 {
  await using var q=new SqlCommand("SELECT COUNT(1) FROM dbo.TDADMainMenu WHERE MenuCode=@M AND ScreenType=1 AND IsActive=1",c);
  Add(q,"@M",SqlDbType.Char,MenuCode,5);
  return Convert.ToInt32(await q.ExecuteScalarAsync(t))==1;
 }
 private static string?Validate(RotationPatternSaveRequest x){if(x.RuleCode!=null&&(x.RuleCode is not ("WEEKLY" or "INTERVAL" or "MONTHLY")||x.RuleAnchor==null||(x.RuleCode=="INTERVAL"&&x.RuleInterval is not (>=1 and <=366))||(x.RuleCode=="MONTHLY"&&(string.IsNullOrWhiteSpace(x.RuleBoundaries)||!x.RuleBoundaries.Split(',').All(v=>int.TryParse(v.Trim(),out var n)&&n>=1&&n<=28)))))return "กรุณาตรวจรูปแบบและวันที่เริ่มนับรอบ";if(Clean(x.PatternCode)is null||x.PatternCode.Trim().Length>30)return"กรุณาระบุรหัสรูปแบบไม่เกิน 30 ตัวอักษร";if(Clean(x.PatternName)is null||x.PatternName.Trim().Length>150)return"กรุณาระบุชื่อรูปแบบไม่เกิน 150 ตัวอักษร";if(x.EffectiveFrom<DateOnly.FromDateTime(DateTime.Today))return"วันที่เริ่มใช้ต้องไม่ย้อนหลัง";if(x.CycleDays is<1 or>366||x.Days.Count!=x.CycleDays||!Enumerable.Range(1,x.CycleDays).SequenceEqual(x.Days.Select(d=>d.DayNo).Order()))return"ต้องกำหนดวันในวงรอบให้ครบและไม่ซ้ำ";if(x.Days.Any(d=>(d.IsDayOff&&d.ShiftTemplateId!=null)||(!d.IsDayOff&&d.ShiftTemplateId==null)))return"แต่ละวันต้องเลือกวันหยุดหรือกะทำงานอย่างใดอย่างหนึ่ง";return null;}
 private static async Task<long>NewVersion(SqlConnection c,SqlTransaction tx,long co,long id,long user,RotationPatternSaveRequest x,CancellationToken t){await using var q=new SqlCommand("INSERT dbo.TDTMRotationPatternVersion(CompanyID,RotationPatternID,EffectiveFrom,CycleDays,IsActive,CreateBy)OUTPUT INSERTED.RotationPatternVersionID VALUES(@C,@ID,@Date,@Days,1,@U)",c,tx);Add(q,"@C",SqlDbType.BigInt,co);Add(q,"@ID",SqlDbType.BigInt,id);Add(q,"@Date",SqlDbType.Date,x.EffectiveFrom.ToDateTime(TimeOnly.MinValue));Add(q,"@Days",SqlDbType.Int,x.CycleDays);Add(q,"@U",SqlDbType.BigInt,user);return Convert.ToInt64(await q.ExecuteScalarAsync(t));}
 private static async Task<bool>OwnShift(SqlConnection c,SqlTransaction tx,long co,long id,CancellationToken t){await using var q=new SqlCommand("SELECT COUNT(1) FROM dbo.TDTMShiftTemplate WHERE CompanyID=@C AND ShiftTemplateID=@ID AND IsActive=1",c,tx);Add(q,"@C",SqlDbType.BigInt,co);Add(q,"@ID",SqlDbType.BigInt,id);return Convert.ToInt32(await q.ExecuteScalarAsync(t))==1;}
 private static void Header(SqlCommand q,long co,long u,RotationPatternSaveRequest x){Add(q,"@RuleCode",SqlDbType.VarChar,x.RuleCode,12);Add(q,"@RuleAnchor",SqlDbType.Date,x.RuleAnchor?.ToDateTime(TimeOnly.MinValue));Add(q,"@RuleInterval",SqlDbType.Int,x.RuleInterval);Add(q,"@RuleBoundaries",SqlDbType.VarChar,x.RuleBoundaries,100);Add(q,"@C",SqlDbType.BigInt,co);Add(q,"@Code",SqlDbType.NVarChar,x.PatternCode.Trim().ToUpperInvariant(),30);Add(q,"@Name",SqlDbType.NVarChar,x.PatternName.Trim(),150);Add(q,"@D",SqlDbType.NVarChar,Clean(x.DescriptionText),500);Add(q,"@A",SqlDbType.Bit,x.IsActive);Add(q,"@U",SqlDbType.BigInt,u);}
 private static void Bind(SqlCommand q,long co,string?s,bool?a){Add(q,"@C",SqlDbType.BigInt,co);Add(q,"@S",SqlDbType.NVarChar,s,150);Add(q,"@A",SqlDbType.Bit,a);}
 private async Task<bool>Can(SqlConnection c,string a,CancellationToken t)
  => (a=="VIEW"||await CrudScreen(c,t))&&await CompanyMenuAccess.IsAllowedAsync(c,User,MenuCode,a,t);
 private async Task<SqlConnection>Open(CancellationToken t){var c=new SqlConnection(configuration.GetConnectionString("LaooDatabase"));await c.OpenAsync(t);return c;}
 private bool Scope(out long c,out long u){c=0;u=0;return string.Equals(User.FindFirstValue("user_type"),"COMPANY_USER",StringComparison.OrdinalIgnoreCase)&&long.TryParse(User.FindFirstValue("company_id"),out c)&&long.TryParse(User.FindFirstValue("user_id"),out u)&&c>0&&u>0;}
 private static async Task<string>Caption(SqlConnection c,CancellationToken t){await using var q=new SqlCommand("SELECT TOP(1)MenuName FROM dbo.TDADMainMenu WHERE MenuCode=@M",c);Add(q,"@M",SqlDbType.Char,MenuCode,5);return Convert.ToString(await q.ExecuteScalarAsync(t))??"รูปแบบหมุนกะ";}
 private static string?Clean(string?x)=>string.IsNullOrWhiteSpace(x)?null:x.Trim();
 private static void Add(SqlCommand q,string n,SqlDbType t,object?v,int s=0){var p=s==0?q.Parameters.Add(n,t):q.Parameters.Add(n,t,s);p.Value=v??DBNull.Value;}
}
