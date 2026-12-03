using System.Data;
using System.Security.Claims;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooTimeModule.Controllers;

[ApiController]
[Authorize]
[Route("api/time/schedule-groups")]
public sealed partial class ScheduleGroupsController(IConfiguration configuration) : ControllerBase
{
    private const string MenuCode = "27002";
    public sealed record ScheduleGroupSaveRequest(string GroupCode,string GroupName,string? DescriptionText,bool IsActive,string? RowVersion,bool? IsOnDuty = null,bool? IsFixedWeekly = null);
    public sealed record ScheduleGroupMemberSave(long EmployeeId,long WorkScheduleGroupId);
    public sealed record ScheduleGroupMembersSaveRequest(DateOnly EffectiveFrom,List<ScheduleGroupMemberSave> Members,List<ScheduleGroupMemberSave>? Removals);

    [HttpGet("{id:long}/members")]
    public async Task<IActionResult> Members(long id,CancellationToken token)
    {
        if(!Scope(out var companyId,out _))return Forbid(); await using var c=await Open(token);
        if(!await Can(c,"VIEW",token))return Forbid();
        await using var owned=new SqlCommand("SELECT COUNT(1) FROM dbo.TDTMWorkScheduleGroup WHERE CompanyID=@C AND WorkScheduleGroupID=@G",c); Add(owned,"@C",SqlDbType.BigInt,companyId); Add(owned,"@G",SqlDbType.BigInt,id); if(Convert.ToInt32(await owned.ExecuteScalarAsync(token))==0)return NotFound();
        var divisions=await Lookup(c,"SELECT DISTINCT O.OrgUnitID id,O.NameTH name FROM dbo.TDADEmployee E JOIN dbo.TDADOrganizationUnit O ON O.CompanyID=E.CompanyID AND O.OrgUnitID=E.DivisionOrgUnitID WHERE E.CompanyID=@C AND E.IsActive=1 ORDER BY O.NameTH",companyId,token);
        var departments=await Lookup(c,"SELECT DISTINCT O.OrgUnitID id,O.NameTH name FROM dbo.TDADEmployee E JOIN dbo.TDADOrganizationUnit O ON O.CompanyID=E.CompanyID AND O.OrgUnitID=E.DepartmentOrgUnitID WHERE E.CompanyID=@C AND E.IsActive=1 ORDER BY O.NameTH",companyId,token);
        await using var q=new SqlCommand(@"SELECT E.EmployeeID,E.EmployeeCode,E.FullName,E.NickName,E.DivisionOrgUnitID,DV.NameTH,E.DepartmentOrgUnitID,DP.NameTH,A.WorkScheduleGroupID
FROM dbo.TDADEmployee E LEFT JOIN dbo.TDADOrganizationUnit DV ON DV.CompanyID=E.CompanyID AND DV.OrgUnitID=E.DivisionOrgUnitID LEFT JOIN dbo.TDADOrganizationUnit DP ON DP.CompanyID=E.CompanyID AND DP.OrgUnitID=E.DepartmentOrgUnitID OUTER APPLY(SELECT TOP(1) A.WorkScheduleGroupID FROM dbo.TDTMWorkScheduleGroupAssignment A WHERE A.CompanyID=E.CompanyID AND A.EmployeeID=E.EmployeeID AND A.IsActive=1 AND A.EffectiveFrom<=CONVERT(date,GETDATE()) AND(A.EffectiveTo IS NULL OR A.EffectiveTo>=CONVERT(date,GETDATE())) ORDER BY A.EffectiveFrom DESC) A WHERE E.CompanyID=@C AND E.IsActive=1 ORDER BY E.EmployeeCode",c); Add(q,"@C",SqlDbType.BigInt,companyId); await using var r=await q.ExecuteReaderAsync(token); var employees=new List<object>(); while(await r.ReadAsync(token)) employees.Add(new{employeeId=r.GetInt64(0),employeeCode=r.GetString(1),fullName=r.GetString(2),nickName=r.IsDBNull(3)?null:r.GetString(3),divisionId=r.IsDBNull(4)?null:(long?)r.GetInt64(4),divisionName=r.IsDBNull(5)?null:r.GetString(5),departmentId=r.IsDBNull(6)?null:(long?)r.GetInt64(6),departmentName=r.IsDBNull(7)?null:r.GetString(7),currentGroupId=r.IsDBNull(8)?null:(long?)r.GetInt64(8)});
        await r.DisposeAsync();
        var groups=await Lookup(c,"SELECT WorkScheduleGroupID id,GroupName name FROM dbo.TDTMWorkScheduleGroup WHERE CompanyID=@C AND IsActive=1 ORDER BY GroupName",companyId,token);
        return Ok(new{divisions,departments,employees,groups});
    }

    [HttpPost("{id:long}/members")]
    public async Task<IActionResult> SaveMembers(long id,ScheduleGroupMembersSaveRequest request,CancellationToken token)
    {
        if(!Scope(out var companyId,out var userId))return Forbid(); if(request.EffectiveFrom<DateOnly.FromDateTime(DateTime.Today)||request.Members is null)return BadRequest(new{message="วันที่เริ่มใช้หรือสมาชิกไม่ถูกต้อง"}); await using var c=await Open(token); if(!await Can(c,"EDIT",token))return Forbid();
        await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,token); try {
            if(!await Exists(c,tx,"TDTMWorkScheduleGroup","WorkScheduleGroupID",companyId,id,token))return NotFound();
            foreach(var m in request.Removals ?? []) {
                await using var check=new SqlCommand(@"SELECT COUNT_BIG(*) FROM dbo.TDTMWorkScheduleGroupAssignment A WITH (UPDLOCK,HOLDLOCK) WHERE A.CompanyID=@C AND A.EmployeeID=@E AND A.WorkScheduleGroupID=@G AND A.IsActive=1 AND A.EffectiveFrom<=@F AND (A.EffectiveTo IS NULL OR A.EffectiveTo>=@F)",c,tx);
                Add(check,"@C",SqlDbType.BigInt,companyId);Add(check,"@E",SqlDbType.BigInt,m.EmployeeId);Add(check,"@G",SqlDbType.BigInt,m.WorkScheduleGroupId);Add(check,"@F",SqlDbType.Date,request.EffectiveFrom.ToDateTime(TimeOnly.MinValue));
                if(Convert.ToInt64(await check.ExecuteScalarAsync(token))<1)throw new InvalidOperationException("กลุ่มของพนักงานเปลี่ยนไปหรือไม่มีผลในวันที่เลือก กรุณาโหลดข้อมูลใหม่และตรวจสอบวันที่เริ่มใช้");
                await using var overlap=new SqlCommand("SELECT COUNT_BIG(*) FROM dbo.TDTMWorkScheduleGroupAssignment WITH (UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND EmployeeID=@E AND WorkScheduleGroupID<>@G AND IsActive=1 AND EffectiveFrom<=@F AND (EffectiveTo IS NULL OR EffectiveTo>=@F)",c,tx);
                Add(overlap,"@C",SqlDbType.BigInt,companyId);Add(overlap,"@E",SqlDbType.BigInt,m.EmployeeId);Add(overlap,"@G",SqlDbType.BigInt,m.WorkScheduleGroupId);Add(overlap,"@F",SqlDbType.Date,request.EffectiveFrom.ToDateTime(TimeOnly.MinValue));
                if(Convert.ToInt64(await overlap.ExecuteScalarAsync(token))>0)throw new InvalidOperationException("พนักงานมีกลุ่มตารางต่างกันซ้อนกันในวันที่เลือก กรุณาตรวจสอบประวัติกลุ่มก่อนบันทึก");
                await using var locked=new SqlCommand("SELECT COUNT_BIG(*) FROM dbo.TDTMAttendanceResult WHERE CompanyID=@C AND EmployeeID=@E AND WorkDate>=@F",c,tx);Add(locked,"@C",SqlDbType.BigInt,companyId);Add(locked,"@E",SqlDbType.BigInt,m.EmployeeId);Add(locked,"@F",SqlDbType.Date,request.EffectiveFrom.ToDateTime(TimeOnly.MinValue));
                if(Convert.ToInt64(await locked.ExecuteScalarAsync(token))>0)throw new InvalidOperationException("มีผลลงเวลาตั้งแต่วันที่เลือก ไม่สามารถเปลี่ยนกลุ่มย้อนหลังได้ กรุณาตรวจสอบวันเริ่มใช้");
                await using var close=new SqlCommand(@"UPDATE dbo.TDTMWorkScheduleGroupAssignment SET EffectiveTo=CASE WHEN EffectiveFrom<@F THEN DATEADD(day,-1,@F) ELSE EffectiveTo END, IsActive=CASE WHEN EffectiveFrom=@F THEN 0 ELSE IsActive END WHERE CompanyID=@C AND EmployeeID=@E AND WorkScheduleGroupID=@G AND IsActive=1 AND EffectiveFrom<=@F AND (EffectiveTo IS NULL OR EffectiveTo>=@F)",c,tx);
                Add(close,"@C",SqlDbType.BigInt,companyId);Add(close,"@E",SqlDbType.BigInt,m.EmployeeId);Add(close,"@G",SqlDbType.BigInt,m.WorkScheduleGroupId);Add(close,"@F",SqlDbType.Date,request.EffectiveFrom.ToDateTime(TimeOnly.MinValue));await close.ExecuteNonQueryAsync(token);
            }
            foreach(var m in request.Members){
                if(!await Exists(c,tx,"TDADEmployee","EmployeeID",companyId,m.EmployeeId,token)||!await Exists(c,tx,"TDTMWorkScheduleGroup","WorkScheduleGroupID",companyId,m.WorkScheduleGroupId,token))throw new InvalidOperationException("พนักงานหรือกลุ่มตารางไม่อยู่ในบริษัท");
                await using var existing=new SqlCommand(@"SELECT E.FullName FROM dbo.TDADEmployee E JOIN dbo.TDTMWorkScheduleGroupAssignment A WITH (UPDLOCK,HOLDLOCK) ON A.CompanyID=E.CompanyID AND A.EmployeeID=E.EmployeeID WHERE E.CompanyID=@C AND E.EmployeeID=@E AND A.EffectiveFrom=@F",c,tx);
                Add(existing,"@C",SqlDbType.BigInt,companyId);Add(existing,"@E",SqlDbType.BigInt,m.EmployeeId);Add(existing,"@F",SqlDbType.Date,request.EffectiveFrom.ToDateTime(TimeOnly.MinValue));
                var employeeName=await existing.ExecuteScalarAsync(token);
                if(employeeName!=null)throw new InvalidOperationException($"พนักงาน {employeeName} มีประวัติเริ่มใช้กลุ่มในวันที่ {request.EffectiveFrom:dd/MM/yyyy} แล้ว กรุณาเลือกวันที่เริ่มใช้หลังจากวันดังกล่าว");
                await CloseOpen(c,tx,companyId,m.EmployeeId,request.EffectiveFrom,userId,token); await using var q=new SqlCommand("INSERT dbo.TDTMWorkScheduleGroupAssignment(CompanyID,EmployeeID,WorkScheduleGroupID,EffectiveFrom,Reason,IsActive,CreateBy)VALUES(@C,@E,@G,@F,N'กำหนดจากกลุ่มตาราง',1,@U)",c,tx); Add(q,"@C",SqlDbType.BigInt,companyId);Add(q,"@E",SqlDbType.BigInt,m.EmployeeId);Add(q,"@G",SqlDbType.BigInt,m.WorkScheduleGroupId);Add(q,"@F",SqlDbType.Date,request.EffectiveFrom.ToDateTime(TimeOnly.MinValue));Add(q,"@U",SqlDbType.BigInt,userId);await q.ExecuteNonQueryAsync(token);}
            await tx.CommitAsync(token); return NoContent();
        } catch(InvalidOperationException e){await tx.RollbackAsync(token);return Conflict(new{message=e.Message});} catch {await tx.RollbackAsync(token);throw;}
    }

    [HttpGet("actions")]
    public async Task<IActionResult> Actions(CancellationToken token)
    {
        if(!Scope(out _,out _)) return Forbid(); await using var c=await Open(token);
        return Ok(new{menuCode=MenuCode,caption=await Caption(c,token),screenType=1,
            view=await Can(c,"VIEW",token),create=await Can(c,"CREATE",token),edit=await Can(c,"EDIT",token),delete=await Can(c,"DELETE",token)});
    }

    [HttpGet]
    public async Task<IActionResult> List([FromQuery]string? search,[FromQuery]bool? isActive,[FromQuery]int page=1,[FromQuery]int pageSize=30,CancellationToken token=default)
    {
        if(!Scope(out var companyId,out _))return Forbid(); if(page<1||pageSize is<1 or>100)return BadRequest(new{message="หน้าหรือจำนวนรายการต่อหน้าไม่ถูกต้อง"});
        await using var c=await Open(token);if(!await Can(c,"VIEW",token))return Forbid();search=Clean(search);
        const string where="FROM dbo.TDTMWorkScheduleGroup G WHERE G.CompanyID=@CompanyID AND (@Active IS NULL OR G.IsActive=@Active) AND (@Search IS NULL OR G.GroupCode LIKE N'%'+@Search+N'%' OR G.GroupName LIKE N'%'+@Search+N'%')";
        await using var count=new SqlCommand($"SELECT COUNT_BIG(1) {where}",c);Bind(count,companyId,search,isActive);var total=Convert.ToInt64(await count.ExecuteScalarAsync(token));
        await using var cmd=new SqlCommand($"SELECT G.WorkScheduleGroupID,G.GroupCode,G.GroupName,G.DescriptionText,G.IsActive,CONVERT(varchar(16),CONVERT(binary(8),G.RowVersion),2),(SELECT COUNT(*) FROM dbo.TDADEmployee E OUTER APPLY (SELECT TOP(1) A.WorkScheduleGroupID FROM dbo.TDTMWorkScheduleGroupAssignment A WHERE A.CompanyID=E.CompanyID AND A.EmployeeID=E.EmployeeID AND A.IsActive=1 AND A.EffectiveFrom<=CONVERT(date,GETDATE()) AND (A.EffectiveTo IS NULL OR A.EffectiveTo>=CONVERT(date,GETDATE())) ORDER BY A.EffectiveFrom DESC) CurrentAssignment WHERE E.CompanyID=G.CompanyID AND E.IsActive=1 AND CurrentAssignment.WorkScheduleGroupID=G.WorkScheduleGroupID) MemberCount,Latest.PatternName,Latest.EffectiveFrom,Latest.ShiftName,G.IsOnDuty,G.IsFixedWeekly {where.Replace(" WHERE G.CompanyID", LatestRotation + " WHERE G.CompanyID")} ORDER BY G.GroupCode,G.WorkScheduleGroupID OFFSET @Offset ROWS FETCH NEXT @Take ROWS ONLY",c);Bind(cmd,companyId,search,isActive);Add(cmd,"@C",SqlDbType.BigInt,companyId);Add(cmd,"@Offset",SqlDbType.Int,(page-1)*pageSize);Add(cmd,"@Take",SqlDbType.Int,pageSize);
        await using var r=await cmd.ExecuteReaderAsync(token);var items=new List<object>();while(await r.ReadAsync(token))items.Add(new{workScheduleGroupId=r.GetInt64(0),groupCode=r.GetString(1),groupName=r.GetString(2),descriptionText=r.IsDBNull(3)?null:r.GetString(3),isActive=r.GetBoolean(4),rowVersion=r.GetString(5),memberCount=r.GetInt32(6),rotationName=r.IsDBNull(7)?null:r.GetString(7),rotationFrom=r.IsDBNull(8)?null:(DateOnly?)DateOnly.FromDateTime(r.GetDateTime(8)),initialShift=r.IsDBNull(9)?null:r.GetString(9),isOnDuty=r.GetBoolean(10),isFixedWeekly=r.GetBoolean(11)});return Ok(new{total,page,pageSize,items});
    }

    [HttpPost]
    public async Task<IActionResult> Create(ScheduleGroupSaveRequest request,CancellationToken token)
    {
        if(!Scope(out var companyId,out var userId))return Forbid();var error=Validate(request);if(error!=null)return BadRequest(new{message=error});await using var c=await Open(token);if(!await CrudScreen(c,token)||!await Can(c,"CREATE",token))return Forbid();
        await using var cmd=new SqlCommand("INSERT dbo.TDTMWorkScheduleGroup(CompanyID,GroupCode,GroupName,DescriptionText,IsActive,IsOnDuty,IsFixedWeekly,CreateBy) OUTPUT INSERTED.WorkScheduleGroupID VALUES(@CompanyID,@Code,@Name,@Description,@Active,COALESCE(@OnDuty,0),COALESCE(@FixedWeekly,0),@UserID)",c);BindSave(cmd,companyId,userId,request);
        try{var id=Convert.ToInt64(await cmd.ExecuteScalarAsync(token));return Created(string.Empty,new{workScheduleGroupId=id});}catch(SqlException e)when(e.Number is 2601 or 2627){return Conflict(new{message="รหัสกลุ่มซ้ำกับข้อมูลเดิม"});}
    }

    [HttpPut("{id:long}")]
    public async Task<IActionResult> Update(long id,ScheduleGroupSaveRequest request,CancellationToken token)
    {
        if(!Scope(out var companyId,out var userId))return Forbid();var error=Validate(request);if(error!=null)return BadRequest(new{message=error});if(string.IsNullOrWhiteSpace(request.RowVersion))return BadRequest(new{message="ไม่พบ Version ของข้อมูล"});await using var c=await Open(token);if(!await CrudScreen(c,token)||!await Can(c,"EDIT",token))return Forbid();
        await using var cmd=new SqlCommand("UPDATE dbo.TDTMWorkScheduleGroup SET GroupCode=@Code,GroupName=@Name,DescriptionText=@Description,IsActive=@Active,IsOnDuty=COALESCE(@OnDuty,IsOnDuty),IsFixedWeekly=COALESCE(@FixedWeekly,IsFixedWeekly),UpdateDate=SYSDATETIME(),UpdateBy=@UserID WHERE CompanyID=@CompanyID AND WorkScheduleGroupID=@ID AND RowVersion=CONVERT(binary(8),@RowVersion,2)",c);BindSave(cmd,companyId,userId,request);Add(cmd,"@ID",SqlDbType.BigInt,id);Add(cmd,"@RowVersion",SqlDbType.VarChar,request.RowVersion,32);
        try{return await cmd.ExecuteNonQueryAsync(token)==1?NoContent():Conflict(new{message="ข้อมูลถูกแก้ไขแล้ว กรุณาโหลดใหม่"});}catch(SqlException e)when(e.Number is 2601 or 2627){return Conflict(new{message="รหัสกลุ่มซ้ำกับข้อมูลเดิม"});}
    }

    [HttpDelete("{id:long}")]
    public async Task<IActionResult> Delete(long id,[FromQuery]string? rowVersion,CancellationToken token)
    {
        if(!Scope(out var companyId,out _))return Forbid();
        await using var c=await Open(token);
        if(!await Can(c,"DELETE",token))return Forbid();
        if(rowVersion is not {Length:16}||!rowVersion.All(Uri.IsHexDigit))return BadRequest(new{message="ไม่พบ Version ของข้อมูล กรุณาโหลดใหม่"});
        if(!await CrudScreen(c,token))return Forbid();
        try
        {
            await using var cmd=new SqlCommand("DELETE G FROM dbo.TDTMWorkScheduleGroup G WHERE G.CompanyID=@C AND G.WorkScheduleGroupID=@ID AND G.RowVersion=CONVERT(binary(8),@V,2) AND NOT EXISTS(SELECT 1 FROM dbo.TDTMWorkScheduleGroupAssignment A WHERE A.CompanyID=G.CompanyID AND A.WorkScheduleGroupID=G.WorkScheduleGroupID) AND NOT EXISTS(SELECT 1 FROM dbo.TDTMGroupShiftRotation R WHERE R.CompanyID=G.CompanyID AND R.WorkScheduleGroupID=G.WorkScheduleGroupID)",c);
            Add(cmd,"@C",SqlDbType.BigInt,companyId);Add(cmd,"@ID",SqlDbType.BigInt,id);Add(cmd,"@V",SqlDbType.VarChar,rowVersion,32);
            if(await cmd.ExecuteNonQueryAsync(token)==1)return NoContent();
        }
        catch(SqlException e)when(e.Number==547)
        {
            return Conflict(new{message="ลบกลุ่มตารางไม่ได้",description="กลุ่มนี้ถูกใช้จัดตารางแล้ว"});
        }
        await using var used=new SqlCommand("SELECT (SELECT COUNT_BIG(*) FROM dbo.TDTMWorkScheduleGroupAssignment WHERE CompanyID=@C AND WorkScheduleGroupID=@ID)+(SELECT COUNT_BIG(*) FROM dbo.TDTMGroupShiftRotation WHERE CompanyID=@C AND WorkScheduleGroupID=@ID)",c);
        Add(used,"@C",SqlDbType.BigInt,companyId);Add(used,"@ID",SqlDbType.BigInt,id);
        if(Convert.ToInt64(await used.ExecuteScalarAsync(token))>0)return Conflict(new{message="ลบกลุ่มตารางไม่ได้",description="กลุ่มนี้ถูกใช้จัดตารางแล้ว"});
        await using var owned=new SqlCommand("SELECT COUNT(1) FROM dbo.TDTMWorkScheduleGroup WHERE CompanyID=@C AND WorkScheduleGroupID=@ID",c);
        Add(owned,"@C",SqlDbType.BigInt,companyId);Add(owned,"@ID",SqlDbType.BigInt,id);
        if(Convert.ToInt32(await owned.ExecuteScalarAsync(token))==0)return Forbid();
        return Conflict(new{message="ลบกลุ่มตารางไม่ได้",description="ข้อมูลถูกแก้ไขหรือลบไปแล้ว กรุณาเปิดหน้าจอใหม่"});
    }

    private static string? Validate(ScheduleGroupSaveRequest r){if(Clean(r.GroupCode)is null||r.GroupCode.Trim().Length>30)return"กรุณาระบุรหัสกลุ่มไม่เกิน 30 ตัวอักษร";if(Clean(r.GroupName)is null||r.GroupName.Trim().Length>150)return"กรุณาระบุชื่อกลุ่มไม่เกิน 150 ตัวอักษร";if(Clean(r.DescriptionText)?.Length>500)return"รายละเอียดต้องไม่เกิน 500 ตัวอักษร";return null;}
    private static async Task<bool> CrudScreen(SqlConnection c,CancellationToken token)
    {
        await using var q=new SqlCommand("SELECT COUNT(1) FROM dbo.TDADMainMenu WHERE MenuCode=@M AND ScreenType=1 AND IsActive=1",c);
        Add(q,"@M",SqlDbType.Char,MenuCode,5);
        return Convert.ToInt32(await q.ExecuteScalarAsync(token))==1;
    }
    private async Task<bool> Can(SqlConnection c,string a,CancellationToken t)=>await CompanyMenuAccess.IsAllowedAsync(c,User,MenuCode,a,t);private async Task<SqlConnection> Open(CancellationToken t){var c=new SqlConnection(configuration.GetConnectionString("LaooDatabase"));await c.OpenAsync(t);return c;}
    private bool Scope(out long companyId,out long userId){companyId=0;userId=0;return string.Equals(User.FindFirstValue("user_type"),"COMPANY_USER",StringComparison.OrdinalIgnoreCase)&&long.TryParse(User.FindFirstValue("company_id"),out companyId)&&long.TryParse(User.FindFirstValue("user_id"),out userId)&&companyId>0&&userId>0;}
    private static async Task<string> Caption(SqlConnection c,CancellationToken t){await using var q=new SqlCommand("SELECT TOP(1) MenuName FROM dbo.TDADMainMenu WHERE MenuCode=@Code",c);Add(q,"@Code",SqlDbType.Char,MenuCode,5);return Convert.ToString(await q.ExecuteScalarAsync(t))??"กลุ่มตารางทำงาน";}
    private static void Bind(SqlCommand c,long id,string? search,bool? active){Add(c,"@CompanyID",SqlDbType.BigInt,id);Add(c,"@Search",SqlDbType.NVarChar,search,150);Add(c,"@Active",SqlDbType.Bit,active);}
    private static void BindSave(SqlCommand c,long id,long user,ScheduleGroupSaveRequest r){Add(c,"@CompanyID",SqlDbType.BigInt,id);Add(c,"@Code",SqlDbType.NVarChar,r.GroupCode.Trim().ToUpperInvariant(),30);Add(c,"@Name",SqlDbType.NVarChar,r.GroupName.Trim(),150);Add(c,"@Description",SqlDbType.NVarChar,Clean(r.DescriptionText),500);Add(c,"@Active",SqlDbType.Bit,r.IsActive);Add(c,"@OnDuty",SqlDbType.Bit,r.IsOnDuty);Add(c,"@FixedWeekly",SqlDbType.Bit,r.IsFixedWeekly);Add(c,"@UserID",SqlDbType.BigInt,user);}
    private static async Task<List<object>> Lookup(SqlConnection c,string sql,long company,CancellationToken t){await using var q=new SqlCommand(sql,c);Add(q,"@C",SqlDbType.BigInt,company);await using var r=await q.ExecuteReaderAsync(t);var x=new List<object>();while(await r.ReadAsync(t))x.Add(new{id=r.GetInt64(0),name=r.GetString(1)});return x;}
    private static async Task<bool> Exists(SqlConnection c,SqlTransaction tx,string table,string key,long company,long value,CancellationToken t){await using var q=new SqlCommand($"SELECT COUNT_BIG(1) FROM dbo.{table} WHERE CompanyID=@C AND {key}=@V AND IsActive=1",c,tx);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@V",SqlDbType.BigInt,value);return Convert.ToInt64(await q.ExecuteScalarAsync(t))>0;}
    private static async Task CloseOpen(SqlConnection c,SqlTransaction tx,long company,long employee,DateOnly from,long user,CancellationToken t){await using var q=new SqlCommand("UPDATE dbo.TDTMWorkScheduleGroupAssignment SET EffectiveTo=DATEADD(day,-1,@F) WHERE CompanyID=@C AND EmployeeID=@E AND IsActive=1 AND EffectiveFrom<@F AND(EffectiveTo IS NULL OR EffectiveTo>=@F)",c,tx);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@E",SqlDbType.BigInt,employee);Add(q,"@F",SqlDbType.Date,from.ToDateTime(TimeOnly.MinValue));await q.ExecuteNonQueryAsync(t);}
    private static string? Clean(string? x)=>string.IsNullOrWhiteSpace(x)?null:x.Trim();private static void Add(SqlCommand c,string n,SqlDbType t,object? v,int s=0){var p=s==0?c.Parameters.Add(n,t):c.Parameters.Add(n,t,s);p.Value=v??DBNull.Value;}
}
