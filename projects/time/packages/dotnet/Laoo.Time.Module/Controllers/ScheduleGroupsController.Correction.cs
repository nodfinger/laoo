using System.Data;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class ScheduleGroupsController
{
    public sealed record CorrectionRequest(long EmployeeId, DateOnly EffectiveFrom, long NewGroupId, string RowVersion, string Reason, string? ConfirmedResetVersion = null);

    // Preview and save must describe the same employee, affected dates and versions.
    private const string CorrectionScopeSql = """
        DECLARE @End date, @Active bit, @Reset bit=0, @Until date, @FirstLater date,
                @Later bigint, @Overrides bigint, @GroupVersion bigint, @OverrideVersion bigint;
        SELECT @End=EffectiveTo,@Active=IsActive FROM dbo.TDTMWorkScheduleGroupAssignment
        WHERE CompanyID=@C AND EmployeeID=@E AND EffectiveFrom=@F;
        SELECT @FirstLater=MIN(CASE WHEN EffectiveFrom>@F THEN EffectiveFrom END),
               @Later=COUNT_BIG(CASE WHEN EffectiveFrom>@F THEN 1 END),
               @GroupVersion=MAX(CONVERT(bigint,RowVersion))
        FROM dbo.TDTMWorkScheduleGroupAssignment
        WHERE CompanyID=@C AND EmployeeID=@E AND IsActive=1 AND (EffectiveTo IS NULL OR EffectiveTo>=@F);
        IF @Active=0 AND @FirstLater IS NOT NULL AND (@End IS NULL OR @FirstLater<=@End) SET @Reset=1;
        SET @Until=CASE WHEN @Reset=0 THEN @End END;
        SELECT @Overrides=COUNT_BIG(*),@OverrideVersion=MAX(CONVERT(bigint,RowVersion))
        FROM dbo.TDTMScheduleOverride WHERE CompanyID=@C AND EmployeeID=@E AND IsActive=1
          AND WorkDate>=@F AND (@Until IS NULL OR WorkDate<=@Until);
        DECLARE @Stamp varchar(150)=CONCAT(@Later,':',@GroupVersion,':',@Overrides,':',@OverrideVersion);
        """ + "\n";

    [HttpGet("{id:long}/members/correction")]
    public async Task<IActionResult> CorrectionPreview(long id, long employeeId, DateOnly effectiveFrom, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "EDIT", token)) return Forbid();
        await using var q = new SqlCommand(CorrectionScopeSql + """
            SELECT A.WorkScheduleGroupAssignmentID,E.FullName,G.GroupName,@Until,
                   CONVERT(varchar(16),CONVERT(binary(8),A.RowVersion),2),
                   (SELECT COUNT_BIG(*) FROM dbo.TDTMAttendanceResult R WHERE R.CompanyID=A.CompanyID AND R.EmployeeID=A.EmployeeID
                     AND R.WorkDate>=A.EffectiveFrom AND (@Until IS NULL OR R.WorkDate<=@Until)),
                   (SELECT COUNT_BIG(*) FROM dbo.TDTMEmployeeAttendancePeriodAssignment PA
                    JOIN dbo.TDTMAttendancePeriod P ON P.CompanyID=PA.CompanyID AND P.AttendancePeriodSchemeID=PA.AttendancePeriodSchemeID
                    WHERE PA.CompanyID=A.CompanyID AND PA.EmployeeID=A.EmployeeID AND P.PeriodStatusCode='FINALIZED'
                    AND P.PeriodEndDate>=A.EffectiveFrom AND (@Until IS NULL OR P.PeriodStartDate<=@Until)
                    AND PA.EffectiveFrom<=P.PeriodEndDate AND (PA.EffectiveTo IS NULL OR PA.EffectiveTo>=P.PeriodStartDate)),
                   @Overrides,NG.GroupName,A.IsActive,@Reset,@Later,@FirstLater,@Stamp
            FROM dbo.TDTMWorkScheduleGroupAssignment A
            JOIN dbo.TDADEmployee E ON E.CompanyID=A.CompanyID AND E.EmployeeID=A.EmployeeID
            JOIN dbo.TDTMWorkScheduleGroup G ON G.CompanyID=A.CompanyID AND G.WorkScheduleGroupID=A.WorkScheduleGroupID
            JOIN dbo.TDTMWorkScheduleGroup NG ON NG.CompanyID=A.CompanyID AND NG.WorkScheduleGroupID=@G AND NG.IsActive=1
            WHERE A.CompanyID=@C AND A.EmployeeID=@E AND A.EffectiveFrom=@F
            """, c);
        Add(q,"@C",SqlDbType.BigInt,company); Add(q,"@E",SqlDbType.BigInt,employeeId);
        Add(q,"@G",SqlDbType.BigInt,id); Add(q,"@F",SqlDbType.Date,effectiveFrom.ToDateTime(TimeOnly.MinValue));
        await using var r = await q.ExecuteReaderAsync(token);
        if (!await r.ReadAsync(token)) return NotFound(new { message="ไม่พบรายการกลุ่มที่ใช้งานในวันที่เลือก" });
        var result = new { employeeId, employeeName=r.GetString(1), oldGroup=r.GetString(2), end=r.IsDBNull(3)?null:r.GetDateTime(3).ToString("yyyy-MM-dd"),
            rowVersion=r.GetString(4), attendanceCount=r.GetInt64(5), closedCount=r.GetInt64(6), overrideCount=r.GetInt64(7), newGroup=r.GetString(8), wasActive=r.GetBoolean(9),
            resetVersion=r.GetBoolean(10)?r.GetString(13):null, laterCount=r.GetInt64(11), firstLater=r.IsDBNull(12)?null:r.GetDateTime(12).ToString("yyyy-MM-dd") };
        if (await r.ReadAsync(token)) return Conflict(new { message="พบรายการซ้ำหลายรายการ กรุณาติดต่อผู้ดูแลระบบ" });
        return Ok(result);
    }

    [HttpPost("{id:long}/members/correction")]
    public async Task<IActionResult> CorrectAssignment(long id, CorrectionRequest request, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        if (id != request.NewGroupId)
            return BadRequest(new { message="กลุ่มที่เลือกไม่ตรงกับข้อมูลที่ส่ง กรุณาเปิดรายการใหม่" });
        if (request.EffectiveFrom < DateOnly.FromDateTime(DateTime.Today))
            return BadRequest(new { message="วันที่เริ่มใช้ผ่านไปแล้ว กรุณาตรวจสอบวันที่ก่อนแก้ไข" });
        if (string.IsNullOrWhiteSpace(request.Reason) || request.Reason.Trim().Length > 1000)
            return BadRequest(new { message="กรุณาระบุเหตุผลการแก้ไขไม่เกิน 1,000 ตัวอักษร" });
        if (request.RowVersion is not { Length: 16 } || !request.RowVersion.All(Uri.IsHexDigit))
            return BadRequest(new { message="ข้อมูลรายการไม่ครบถ้วน กรุณาปิดและเปิดรายการตรวจสอบใหม่" });
        await using var c=await Open(token);
        if (!await Can(c,"EDIT",token) || !await CrudScreen(c,token)) return Forbid();
        var canResetOverrides = request.ConfirmedResetVersion != null && await CompanyMenuAccess.IsAllowedAsync(c,User,"27004","EDIT",token);
        await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,token);
        await using var q=new SqlCommand(CorrectionScopeSql + """
            DECLARE @A bigint, @Old bigint;
            SELECT @A=WorkScheduleGroupAssignmentID,@Old=WorkScheduleGroupID
            FROM dbo.TDTMWorkScheduleGroupAssignment WITH(UPDLOCK,HOLDLOCK)
            WHERE CompanyID=@C AND EmployeeID=@E AND EffectiveFrom=@F AND RowVersion=TRY_CONVERT(binary(8),@V,2);
            IF @A IS NULL THROW 52801,N'ข้อมูลเปลี่ยนแล้ว กรุณาเปิดตรวจสอบใหม่',1;
            IF (SELECT COUNT_BIG(*) FROM dbo.TDTMWorkScheduleGroupAssignment WHERE CompanyID=@C AND EmployeeID=@E AND EffectiveFrom=@F)<>1
              THROW 52801,N'พบรายการซ้ำหลายรายการ กรุณาติดต่อผู้ดูแลระบบ',1;
            IF @Old=@G AND @Active=1 THROW 52801,N'กลุ่มใหม่ตรงกับกลุ่มเดิม',1;
            IF NOT EXISTS(SELECT 1 FROM dbo.TDTMWorkScheduleGroup WHERE CompanyID=@C AND WorkScheduleGroupID=@G AND IsActive=1)
              THROW 52801,N'ไม่พบกลุ่มใหม่ที่ใช้งาน',1;
            IF (@Reset=1 AND (@Confirmed IS NULL OR @Stamp<>@Confirmed)) OR (@Reset=0 AND @Confirmed IS NOT NULL)
              THROW 52801,N'กรุณาเปิดตรวจสอบรายการล่าสุดและยืนยันการรีเซ็ตอีกครั้ง',1;
            IF @Reset=1 AND @Overrides>0 AND @CanResetOverrides=0
              THROW 52801,N'การรีเซ็ตกะรายบุคคลต้องใช้สิทธิ์แก้ไขตารางพนักงานรายบุคคล',1;
            IF EXISTS(SELECT 1 FROM dbo.TDTMAttendanceResult WHERE CompanyID=@C AND EmployeeID=@E AND WorkDate>=@F AND (@Until IS NULL OR WorkDate<=@Until))
              THROW 52801,N'มีผลคำนวณเวลาในช่วงที่ได้รับผล กรุณาตรวจสอบก่อนแก้ไข',1;
            IF EXISTS(SELECT 1 FROM dbo.TDTMEmployeeAttendancePeriodAssignment PA
              JOIN dbo.TDTMAttendancePeriod P ON P.CompanyID=PA.CompanyID AND P.AttendancePeriodSchemeID=PA.AttendancePeriodSchemeID
              WHERE PA.CompanyID=@C AND PA.EmployeeID=@E AND P.PeriodStatusCode='FINALIZED'
              AND P.PeriodEndDate>=@F AND (@Until IS NULL OR P.PeriodStartDate<=@Until)
              AND PA.EffectiveFrom<=P.PeriodEndDate AND (PA.EffectiveTo IS NULL OR PA.EffectiveTo>=P.PeriodStartDate))
              THROW 52801,N'ช่วงที่ได้รับผลมีงวดที่ปิดแล้ว ไม่สามารถแก้ไขได้',1;
            IF @Reset=1
            BEGIN
              DECLARE @RemovedOverrides TABLE(WorkDate date, ShiftID bigint, IsDayOff bit);
              UPDATE dbo.TDTMWorkScheduleGroupAssignment SET IsActive=0
              OUTPUT deleted.CompanyID,deleted.WorkScheduleGroupAssignmentID,deleted.EmployeeID,deleted.WorkScheduleGroupID,
                     @G,deleted.EffectiveFrom,deleted.EffectiveTo,@Reason,@U,deleted.IsActive
                INTO dbo.TDTMWorkScheduleGroupAssignmentHistory(CompanyID,AssignmentID,EmployeeID,OldGroupID,NewGroupID,EffectiveFrom,EffectiveTo,Reason,ChangedBy,OldIsActive)
              WHERE CompanyID=@C AND EmployeeID=@E AND IsActive=1 AND EffectiveFrom>@F;
              UPDATE dbo.TDTMScheduleOverride SET IsActive=0,UpdateBy=@U,UpdateDate=SYSDATETIME()
              OUTPUT deleted.WorkDate,deleted.ShiftTemplateID,deleted.IsDayOff INTO @RemovedOverrides
              WHERE CompanyID=@C AND EmployeeID=@E AND IsActive=1 AND WorkDate>=@F;
              INSERT dbo.TDTMScheduleOverrideHistory(CompanyID,EmployeeID,WorkDate,OldShiftTemplateID,OldIsDayOff,NewShiftTemplateID,NewIsDayOff,Reason,ChangedBy)
                SELECT @C,@E,WorkDate,ShiftID,IsDayOff,NULL,NULL,@Reason,@U FROM @RemovedOverrides;
            END;
            IF @Active=0
              UPDATE dbo.TDTMWorkScheduleGroupAssignment SET EffectiveTo=DATEADD(day,-1,@F)
              WHERE CompanyID=@C AND EmployeeID=@E AND IsActive=1 AND EffectiveFrom<@F AND (EffectiveTo IS NULL OR EffectiveTo>=@F);
            UPDATE dbo.TDTMWorkScheduleGroupAssignment SET WorkScheduleGroupID=@G,EffectiveTo=@Until,IsActive=1 WHERE WorkScheduleGroupAssignmentID=@A AND CompanyID=@C;
            INSERT dbo.TDTMWorkScheduleGroupAssignmentHistory(CompanyID,AssignmentID,EmployeeID,OldGroupID,NewGroupID,EffectiveFrom,EffectiveTo,Reason,ChangedBy,OldIsActive)
            VALUES(@C,@A,@E,@Old,@G,@F,@End,@Reason,@U,@Active);
            """,c,tx);
        Add(q,"@C",SqlDbType.BigInt,company); Add(q,"@E",SqlDbType.BigInt,request.EmployeeId);
        Add(q,"@G",SqlDbType.BigInt,id); Add(q,"@F",SqlDbType.Date,request.EffectiveFrom.ToDateTime(TimeOnly.MinValue));
        Add(q,"@V",SqlDbType.VarChar,request.RowVersion,16); Add(q,"@Reason",SqlDbType.NVarChar,request.Reason.Trim(),1000);
        Add(q,"@U",SqlDbType.BigInt,user);
        Add(q,"@Confirmed",SqlDbType.VarChar,request.ConfirmedResetVersion,150);
        Add(q,"@CanResetOverrides",SqlDbType.Bit,canResetOverrides);
        try { await q.ExecuteNonQueryAsync(token); await tx.CommitAsync(token); return NoContent(); }
        catch (SqlException ex) when (ex.Number==52801) { return Conflict(new { message=ex.Message }); }
    }
}
