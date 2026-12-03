using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class EmployeeSchedulesController
{
    public sealed record ReviewChange(DateOnly WorkDate, long? ShiftTemplateId, bool IsDayOff, bool Restore, string RowVersion, string? Reason);

    [HttpPost("employees/{employeeId:long}/review")]
    public async Task<IActionResult> ChangeReviewedDay(long employeeId, ReviewChange input, CancellationToken token)
    {
        if (!Scope(out var company,out var user)) return Forbid();
        if (input.WorkDate < DateOnly.FromDateTime(DateTime.Today) || input.RowVersion is null ||
            (input.RowVersion.Length != 0 && (input.RowVersion.Length != 16 || !input.RowVersion.All(Uri.IsHexDigit))) ||
            input.Reason?.Length > 1000) return BadRequest(new { message="กรุณาตรวจสอบวันที่และข้อมูลที่แก้ไข" });
        await using var c=await Open(token);
        if (!await Can(c,"EDIT",token)) return Forbid();
        await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,token);
        await using(var screen=new SqlCommand("SELECT COUNT(*) FROM dbo.TDADMainMenu WHERE MenuCode=@M AND IsActive=1 AND ScreenType=1",c,tx))
        {
            Add(screen,"@M",SqlDbType.Char,MenuCode,5);
            if(Convert.ToInt32(await screen.ExecuteScalarAsync(token))!=1)return Forbid();
        }
        if(!await Exists(c,tx,"TDADEmployee","EmployeeID",company,employeeId,token))return NotFound();
        if (input.Restore)
        {
            if (await IsDutyDate(c,tx,company,employeeId,input.WorkDate,token)) return Conflict(new {message="พนักงานในกลุ่มเข้าเวรต้องจัดกะผ่านปุ่มจัดเวร"});
            // Deactivate only the version that HR opened. Keep a history row even when no group shift remains.
            var sql="IF "+ClosedPeriod+" THROW 52701,N'วันที่เลือกปิดงวดแล้ว',1; " + """
                DECLARE @old TABLE(ShiftID bigint,DayOff bit);
                UPDATE dbo.TDTMScheduleOverride SET IsActive=0,UpdateDate=SYSDATETIME(),UpdateBy=@U
                OUTPUT deleted.ShiftTemplateID,deleted.IsDayOff INTO @old
                WHERE CompanyID=@C AND EmployeeID=@E AND WorkDate=@D AND IsActive=1 AND RowVersion=TRY_CONVERT(binary(8),@Version,2);
                IF @@ROWCOUNT<>1 THROW 52702,N'ข้อมูลเปลี่ยนแล้ว กรุณาโหลดตารางใหม่',1;
                INSERT dbo.TDTMScheduleOverrideHistory(CompanyID,EmployeeID,WorkDate,OldShiftTemplateID,OldIsDayOff,NewShiftTemplateID,NewIsDayOff,Reason,ChangedBy)
                SELECT @C,@E,@D,(SELECT ShiftID FROM @old),(SELECT DayOff FROM @old),
                """ + EffectiveScheduleSql.Shift + """
                ,CASE WHEN HD.BranchHolidayID IS NOT NULL THEN CAST(1 AS bit) WHEN RD.IsDayOff=1 THEN CAST(1 AS bit)
                 WHEN RD.ShiftTemplateID IS NOT NULL THEN CAST(0 AS bit) END,@Reason,@U
                """ +" "+EffectiveScheduleSql.Source;
            await using var cmd=new SqlCommand(sql,c,tx);
            Add(cmd,"@C",SqlDbType.BigInt,company); Add(cmd,"@U",SqlDbType.BigInt,user);
            Add(cmd,"@E",SqlDbType.BigInt,employeeId); Add(cmd,"@D",SqlDbType.Date,input.WorkDate.ToDateTime(TimeOnly.MinValue));
            Add(cmd,"@Version",SqlDbType.VarChar,input.RowVersion,16);
            Add(cmd,"@Reason",SqlDbType.NVarChar,string.IsNullOrWhiteSpace(input.Reason)?"คืนตารางตามกลุ่ม":input.Reason.Trim(),1000);
            try { await cmd.ExecuteNonQueryAsync(token); }
            catch(SqlException ex) when(ex.Number is 52701 or 52702){ return Conflict(new {message=ex.Message}); }
        }
        else
        {
            if(input.ShiftTemplateId.HasValue)
            {
                await using var cmd=new SqlCommand("SELECT COUNT(*) FROM dbo.TDTMShiftTemplateVersion WHERE CompanyID=@C AND ShiftTemplateID=@S AND IsActive=1 AND EffectiveFrom<=@D AND (EffectiveTo IS NULL OR EffectiveTo>=@D)",c,tx);
                Add(cmd,"@C",SqlDbType.BigInt,company);Add(cmd,"@S",SqlDbType.BigInt,input.ShiftTemplateId);Add(cmd,"@D",SqlDbType.Date,input.WorkDate.ToDateTime(TimeOnly.MinValue));
                if(Convert.ToInt32(await cmd.ExecuteScalarAsync(token))==0)return Conflict(new {message="กะนี้ไม่มีผลในวันที่เลือก กรุณาเลือกกะอื่น"});
            }
            var change=new OverrideRequest(employeeId,input.WorkDate,input.IsDayOff,input.ShiftTemplateId,null,input.Reason,input.RowVersion);
            var error=await WriteOverride(c,tx,company,user,change,token);
            if(error!=null) return error;
        }
        await tx.CommitAsync(token);
        return NoContent();
    }

    [HttpGet("employees/{employeeId:long}/review")]
    public async Task<IActionResult> Review(long employeeId, DateOnly from, DateOnly to, CancellationToken token, bool includeDuty=false)
    {
        if (!Scope(out var company, out _)) return Forbid();
        if (from == default || to < from || to.DayNumber - from.DayNumber > 365)
            return BadRequest(new { message = "กรุณาเลือกช่วงวันที่ไม่เกิน 366 วัน" });
        await using var c = await Open(token);
        if (!await Can(c, "VIEW", token)) return Forbid();
        if (!await Exists(c, null, "TDADEmployee", "EmployeeID", company, employeeId, token)) return NotFound();

        var sql = """
            WITH Days AS (SELECT @F WorkDate UNION ALL SELECT DATEADD(day,1,WorkDate) FROM Days WHERE WorkDate<@T)
            SELECT D.WorkDate,S.ShiftID,T.ShiftName,S.DayOff,S.SourceName,S.Reason,S.VersionToken,
            """ + " CASE WHEN " + ClosedPeriod + " THEN 1 ELSE 0 END, Hours.Times,S.RuleCode,S.RuleAnchorDate,S.RuleIntervalDays,S.RuleBoundaries,S.EffectiveFrom,S.EffectiveTo,P.PatternName, " + DutyFlag("@E","D.WorkDate") + " " +
            " FROM Days D CROSS APPLY (SELECT " + EffectiveScheduleSql.Shift + """
             ShiftID,COALESCE(O.IsDayOff,CASE WHEN HD.BranchHolidayID IS NOT NULL THEN CAST(1 AS bit) ELSE RD.IsDayOff END) DayOff,
             CASE WHEN O.IsDayOff=0 AND O.ShiftTemplateID IS NULL THEN N'ยังไม่กำหนด' WHEN O.IsDayOff IS NOT NULL THEN CASE WHEN COALESCE(O.IsWeeklyRoster,CASE WHEN O.Reason=N'จัดเวรรายสัปดาห์' THEN 1 ELSE 0 END)=1 THEN N'จัดเวรรายสัปดาห์' ELSE N'เปลี่ยนกะเฉพาะวัน' END
             WHEN HD.BranchHolidayID IS NOT NULL THEN N'วันหยุดสาขา' WHEN RD.IsDayOff IS NOT NULL OR RD.ShiftTemplateID IS NOT NULL THEN N'รอบของกลุ่ม' END SourceName,
             O.Reason,O.VersionToken,G.RotationPatternID,G.RuleCode,G.RuleAnchorDate,G.RuleIntervalDays,G.RuleBoundaries,
             (SELECT MAX(v) FROM (VALUES(A.EffectiveFrom),(G.EffectiveFrom),(PV.EffectiveFrom)) F(v)) EffectiveFrom,
             (SELECT MIN(v) FROM (VALUES(A.EffectiveTo),(G.EffectiveTo),(PV.EffectiveTo)) T(v)) EffectiveTo
            """ + " " + EffectiveScheduleSql.Source + """
            ) S LEFT JOIN dbo.TDTMShiftTemplate T ON T.CompanyID=@C AND T.ShiftTemplateID=S.ShiftID
            LEFT JOIN dbo.TDTMRotationPattern P ON P.CompanyID=@C AND P.RotationPatternID=S.RotationPatternID
            OUTER APPLY(SELECT TOP(1) ShiftTemplateVersionID FROM dbo.TDTMShiftTemplateVersion
              WHERE CompanyID=@C AND ShiftTemplateID=S.ShiftID AND IsActive=1 AND EffectiveFrom<=D.WorkDate
              AND (EffectiveTo IS NULL OR EffectiveTo>=D.WorkDate) ORDER BY EffectiveFrom DESC,ShiftTemplateVersionID DESC) V
            OUTER APPLY(SELECT STRING_AGG(CONCAT(CONVERT(char(5),R.ScheduledInTime,108),
              CASE WHEN R.ScheduledInDayOffset=1 THEN N' (+1)' END,N' – ',CONVERT(char(5),R.ScheduledOutTime,108),
              CASE WHEN R.ScheduledOutDayOffset=1 THEN N' (+1)' END),N', ') WITHIN GROUP (ORDER BY R.SequenceNo) Times
              FROM dbo.TDTMAttendanceSessionRule R WHERE R.CompanyID=@C AND R.ShiftTemplateVersionID=V.ShiftTemplateVersionID AND R.SessionTypeCode='WORK') Hours
            """ + " WHERE " + DutyFlag("@E","D.WorkDate") + """
            =0 OR @IncludeDuty=1 ORDER BY D.WorkDate OPTION (MAXRECURSION 366)
            """;
        await using var cmd = new SqlCommand(sql.Replace("@D","D.WorkDate"), c);
        Add(cmd,"@C",SqlDbType.BigInt,company);
        Add(cmd,"@E",SqlDbType.BigInt,employeeId);
        Add(cmd,"@F",SqlDbType.Date,from.ToDateTime(TimeOnly.MinValue));
        Add(cmd,"@T",SqlDbType.Date,to.ToDateTime(TimeOnly.MinValue));
        Add(cmd,"@IncludeDuty",SqlDbType.Bit,includeDuty);
        await using var r=await cmd.ExecuteReaderAsync(token);
        var rows=new List<object>();
        while(await r.ReadAsync(token))
        {
            object? Value(int i)=>r.IsDBNull(i)?null:r[i];
            DateOnly? Date(int i)=>r.IsDBNull(i)?null:DateOnly.FromDateTime(r.GetDateTime(i));
            rows.Add(new { date=Date(0),shiftId=Value(1),shiftName=Value(2),off=Value(3),source=Value(4),
                reason=Value(5),version=Value(6)??"",locked=r.GetInt32(7)==1,times=Value(8),
                rule=Value(9),anchor=Date(10),interval=Value(11),cuts=Value(12),start=Date(13),end=Date(14),pattern=Value(15),isOnDuty=Convert.ToBoolean(r.GetValue(16)) });
        }
        return Ok(rows);
    }
}
