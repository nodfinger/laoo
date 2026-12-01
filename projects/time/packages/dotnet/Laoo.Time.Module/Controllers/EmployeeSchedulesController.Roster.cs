using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class EmployeeSchedulesController
{
    // Use the assignment effective on the work date, including both boundary dates.
    private static string DutyFlag(string employee, string date) => $"""
        COALESCE((SELECT TOP (1) DG.IsOnDuty
          FROM dbo.TDTMWorkScheduleGroupAssignment DA
          JOIN dbo.TDTMWorkScheduleGroup DG ON DG.CompanyID=DA.CompanyID AND DG.WorkScheduleGroupID=DA.WorkScheduleGroupID
          WHERE DA.CompanyID=@C AND DA.EmployeeID={employee} AND DA.IsActive=1
            AND DA.EffectiveFrom<={date} AND (DA.EffectiveTo IS NULL OR DA.EffectiveTo>={date})
          ORDER BY DA.EffectiveFrom DESC,DA.WorkScheduleGroupAssignmentID DESC),0)
        """;

    private static async Task<bool> IsDutyDate(SqlConnection c, SqlTransaction tx, long company, long employee, DateOnly date, CancellationToken token)
    {
        await using var q = new SqlCommand("SELECT " + DutyFlag("@E","@D"),c,tx);
        Add(q,"@C",SqlDbType.BigInt,company);
        Add(q,"@E",SqlDbType.BigInt,employee);
        Add(q,"@D",SqlDbType.Date,date.ToDateTime(TimeOnly.MinValue));
        return Convert.ToBoolean(await q.ExecuteScalarAsync(token));
    }

    private const string ClosedPeriod = """
        EXISTS (SELECT 1 FROM dbo.TDTMEmployeeAttendancePeriodAssignment PA
        JOIN dbo.TDTMAttendancePeriod P ON P.CompanyID=PA.CompanyID AND P.AttendancePeriodSchemeID=PA.AttendancePeriodSchemeID
        WHERE PA.CompanyID=@C AND PA.EmployeeID=@E AND PA.EffectiveFrom<=@D AND (PA.EffectiveTo IS NULL OR PA.EffectiveTo>=@D)
        AND @D BETWEEN P.PeriodStartDate AND P.PeriodEndDate AND P.PeriodStatusCode='FINALIZED')
        """;

    [HttpGet("roster")]
    public async Task<IActionResult> Roster(DateOnly from, DateOnly to, CancellationToken t, bool regularOnly=false)
    {
        if (!Scope(out var company, out _)) return Forbid();
        if (from == default || to < from || to.DayNumber-from.DayNumber > 30) return BadRequest();
        await using var c = await Open(t);
        if (!await Can(c,"VIEW",t)) return Forbid();
        var effective = "SELECT A.WorkScheduleGroupID, O.IsDayOff OverrideOff, O.VersionToken, CASE WHEN O.IsDayOff=0 AND O.ShiftTemplateID IS NULL THEN CAST(0 AS bit) ELSE COALESCE(O.IsWeeklyRoster, CAST(CASE WHEN O.Reason=N'จัดเวรรายสัปดาห์' THEN 1 ELSE 0 END AS bit)) END WeeklyRoster, " +
            EffectiveScheduleSql.Shift + " ShiftID, CASE WHEN O.IsDayOff IS NOT NULL THEN O.IsDayOff WHEN HD.BranchHolidayID IS NOT NULL THEN CAST(1 AS bit) ELSE RD.IsDayOff END DayOff " + EffectiveScheduleSql.Source;
        var sql = """
            WITH Days AS (SELECT @From WorkDate UNION ALL SELECT DATEADD(day,1,WorkDate) FROM Days WHERE WorkDate<@To)
            SELECT E.EmployeeID,E.FullName,E.NickName,E.DepartmentOrgUnitID,D.WorkDate,
            S.WorkScheduleGroupID,G.GroupName,S.ShiftID,ST.ShiftName,S.DayOff,S.OverrideOff,S.VersionToken,
            """ + "CASE WHEN " + ClosedPeriod + " THEN 1 ELSE 0 END, S.WeeklyRoster, COALESCE(G.IsOnDuty,CAST(0 AS bit)) " +
            "FROM dbo.TDADEmployee E CROSS JOIN Days D CROSS APPLY (" + effective + """
            ) S LEFT JOIN dbo.TDTMWorkScheduleGroup G ON G.CompanyID=E.CompanyID AND G.WorkScheduleGroupID=S.WorkScheduleGroupID
            LEFT JOIN dbo.TDTMShiftTemplate ST ON ST.CompanyID=E.CompanyID AND ST.ShiftTemplateID=S.ShiftID
            WHERE E.CompanyID=@C AND E.IsActive=1 AND ((@Regular=1 AND COALESCE(G.IsOnDuty,0)=0) OR (@Regular=0 AND EXISTS (
              SELECT 1 FROM dbo.TDTMWorkScheduleGroupAssignment RA JOIN dbo.TDTMWorkScheduleGroup RG
              ON RG.CompanyID=RA.CompanyID AND RG.WorkScheduleGroupID=RA.WorkScheduleGroupID
              WHERE RA.CompanyID=E.CompanyID AND RA.EmployeeID=E.EmployeeID AND RA.IsActive=1 AND RG.IsOnDuty=1
              AND RA.EffectiveFrom<=@To AND (RA.EffectiveTo IS NULL OR RA.EffectiveTo>=@From)))) ORDER BY E.FullName,E.EmployeeID,D.WorkDate
            """;
        await using var q = new SqlCommand(sql.Replace("@E","E.EmployeeID").Replace("@D","D.WorkDate"),c);
        Add(q,"@C",SqlDbType.BigInt,company);
        Add(q,"@Regular",SqlDbType.Bit,regularOnly);
        Add(q,"@From",SqlDbType.Date,from.ToDateTime(TimeOnly.MinValue));
        Add(q,"@To",SqlDbType.Date,to.ToDateTime(TimeOnly.MinValue));
        await using var r = await q.ExecuteReaderAsync(t);
        var rows = new List<object>();
        while(await r.ReadAsync(t)) {
            object? Value(int i) => r.IsDBNull(i) ? null : r.GetValue(i);
            rows.Add(new { employeeId=Value(0),name=Value(1),nick=Value(2),department=Value(3),
                date=DateOnly.FromDateTime(r.GetDateTime(4)),groupId=Value(5),groupName=Value(6),
                shiftId=Value(7),shiftName=Value(8),dayOff=Value(9),overridden=!r.IsDBNull(10),
                version=Value(11) ?? "",locked=r.GetInt32(12)==1,weeklyRoster=r.GetBoolean(13),isOnDuty=r.GetBoolean(14)});
        }
        return Ok(rows);
    }

    [HttpPost("roster")]
    public async Task<IActionResult> SaveRoster(List<OverrideRequest> changes,CancellationToken t)
    {
        if (!Scope(out var company,out var user)) return Forbid();
        if (changes.Count==0 || changes.Any(x=>x.RowVersion is null || (x.MarkUnassigned && (!x.RestoreWeekly || x.IsDayOff || x.ShiftTemplateId != null))) ||
            changes.DistinctBy(x=>(x.EmployeeId,x.WorkDate)).Count()!=changes.Count) return BadRequest();
        await using var c=await Open(t);
        if (!await Can(c,"EDIT",t)) return Forbid();
        await using var tx=(SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable,t);
        foreach(var change in changes.OrderBy(x=>x.EmployeeId).ThenBy(x=>x.WorkDate)) {
            if (!await IsDutyDate(c,tx,company,change.EmployeeId,change.WorkDate,t))
                return Conflict(new {message="พนักงานไม่ได้อยู่ในกลุ่มเข้าเวร ณ วันที่เลือก"});
            if(change.RestoreWeekly) {
                if(change.WorkDate<DateOnly.FromDateTime(DateTime.Today) || change.RowVersion is not {Length:16} || !change.RowVersion.All(Uri.IsHexDigit)) return BadRequest(new {message="ข้อมูลเวรที่ต้องการถอดไม่ถูกต้อง"});
                var sql="IF "+ClosedPeriod+" THROW 52701,N'วันที่เลือกปิดงวดแล้ว',1; "+"""
                    DECLARE @old TABLE(ShiftID bigint,DayOff bit);
                    UPDATE dbo.TDTMScheduleOverride SET IsActive=@Unassigned, ShiftTemplateID=CASE WHEN @Unassigned=1 THEN NULL ELSE ShiftTemplateID END, IsDayOff=CASE WHEN @Unassigned=1 THEN 0 ELSE IsDayOff END, IsWeeklyRoster=1, UpdateDate=SYSDATETIME(),UpdateBy=@U
                    OUTPUT deleted.ShiftTemplateID,deleted.IsDayOff INTO @old
                    WHERE CompanyID=@C AND EmployeeID=@E AND WorkDate=@D AND IsActive=1
                      AND COALESCE(IsWeeklyRoster,CASE WHEN Reason=N'จัดเวรรายสัปดาห์' THEN 1 ELSE 0 END)=1
                      AND (IsDayOff=1 OR ShiftTemplateID IS NOT NULL) AND RowVersion=TRY_CONVERT(binary(8),@Version,2);
                    IF @@ROWCOUNT<>1 THROW 52702,N'เวรรายสัปดาห์เปลี่ยนแล้ว กรุณาโหลดข้อมูลใหม่',1;
                    INSERT dbo.TDTMScheduleOverrideHistory(CompanyID,EmployeeID,WorkDate,OldShiftTemplateID,OldIsDayOff,NewShiftTemplateID,NewIsDayOff,Reason,ChangedBy)
                    SELECT @C,@E,@D,(SELECT ShiftID FROM @old),(SELECT DayOff FROM @old),
                    """+EffectiveScheduleSql.Shift+"""
                    ,CASE WHEN @Unassigned=1 THEN NULL WHEN HD.BranchHolidayID IS NOT NULL OR RD.IsDayOff=1 THEN CAST(1 AS bit)
                     WHEN RD.ShiftTemplateID IS NOT NULL THEN CAST(0 AS bit) END,N'ถอดเวรรายสัปดาห์',@U
                    """+" "+EffectiveScheduleSql.Source;
                await using var cmd=new SqlCommand(sql,c,tx);
                Add(cmd,"@Unassigned",SqlDbType.Bit,change.MarkUnassigned);Add(cmd,"@C",SqlDbType.BigInt,company);Add(cmd,"@U",SqlDbType.BigInt,user);Add(cmd,"@E",SqlDbType.BigInt,change.EmployeeId);
                Add(cmd,"@D",SqlDbType.Date,change.WorkDate.ToDateTime(TimeOnly.MinValue));Add(cmd,"@Version",SqlDbType.VarChar,change.RowVersion,16);
                try { await cmd.ExecuteNonQueryAsync(t); }
                catch(SqlException ex) when(ex.Number is 52701 or 52702) { return Conflict(new {message=ex.Message}); }
                continue;
            }
            var result=await WriteOverride(c,tx,company,user,change,t,isWeeklyRoster: true);
            if(result!=null) return result;
        }
        await tx.CommitAsync(t);
        return NoContent();
    }
}
