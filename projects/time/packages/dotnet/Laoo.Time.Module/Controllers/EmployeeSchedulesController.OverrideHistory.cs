using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule.Controllers;

public sealed partial class EmployeeSchedulesController
{
    private async Task<IActionResult> SaveOverrideWithHistory(OverrideRequest request, CancellationToken cancellationToken)
    {
        if (!Scope(out var companyId, out var userId)) return Forbid();
        await using var connection = await Open(cancellationToken);
        if (!await Can(connection, "EDIT", cancellationToken)) return Forbid();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable, cancellationToken);
        var error = await WriteOverride(connection,transaction,companyId,userId,request,cancellationToken);
        if (error != null) return error;
        await transaction.CommitAsync(cancellationToken);
        return NoContent();
    }

    private async Task<IActionResult?> WriteOverride(SqlConnection connection, SqlTransaction transaction,
        long companyId,long userId,OverrideRequest request,CancellationToken cancellationToken,bool isWeeklyRoster = false, bool allowUnassigned = false)
    {
        if (request.WorkDate < DateOnly.FromDateTime(DateTime.Today) ||
            (request.IsDayOff && request.ShiftTemplateId != null) ||
            (!request.IsDayOff && request.ShiftTemplateId == null && !allowUnassigned))
            return BadRequest(new { message = "ข้อมูลตารางเฉพาะวันไม่ถูกต้อง" });
        if (!isWeeklyRoster && await IsDutyDate(connection,transaction,companyId,request.EmployeeId,request.WorkDate,cancellationToken))
            return Conflict(new {message="พนักงานในกลุ่มเข้าเวรต้องจัดกะผ่านปุ่มจัดเวร"});
        await using (var locked = new SqlCommand("SELECT CASE WHEN " + ClosedPeriod + " THEN 1 ELSE 0 END", connection, transaction))
        {
            Add(locked, "@C", SqlDbType.BigInt, companyId);
            Add(locked, "@E", SqlDbType.BigInt, request.EmployeeId);
            Add(locked, "@D", SqlDbType.Date, request.WorkDate.ToDateTime(TimeOnly.MinValue));
            if (Convert.ToInt64(await locked.ExecuteScalarAsync(cancellationToken)) > 0)
                return Conflict(new { message = "ไม่สามารถเปลี่ยนกะในวันที่ปิดงวดเวลาแล้ว" });
        }
        if (!await Exists(connection, transaction, "TDADEmployee", "EmployeeID", companyId, request.EmployeeId, cancellationToken) ||
            (request.ShiftTemplateId != null && !await Exists(connection, transaction, "TDTMShiftTemplate", "ShiftTemplateID", companyId, request.ShiftTemplateId.Value, cancellationToken)))
            return Conflict(new { message = "พนักงานหรือกะไม่อยู่ในบริษัท" });
        var sql = "SELECT " + EffectiveScheduleSql.Shift + " AS ShiftID, " +
            "CASE WHEN O.IsDayOff IS NOT NULL THEN O.IsDayOff WHEN HD.BranchHolidayID IS NOT NULL THEN CAST(1 AS bit) ELSE RD.IsDayOff END AS DayOff, O.VersionToken " +
            EffectiveScheduleSql.Source;
        await using var current = new SqlCommand(sql, connection, transaction);
        Add(current, "@C", SqlDbType.BigInt, companyId);
        Add(current, "@E", SqlDbType.BigInt, request.EmployeeId);
        Add(current, "@D", SqlDbType.Date, request.WorkDate.ToDateTime(TimeOnly.MinValue));
        long? oldShift = null;
        bool? oldDayOff = null;
        await using (var reader = await current.ExecuteReaderAsync(cancellationToken))
        {
            if (await reader.ReadAsync(cancellationToken))
            {
                if (request.RowVersion != null && request.RowVersion != (reader.IsDBNull(2) ? "" : reader.GetString(2)))
                    return Conflict(new { message = $"ข้อมูลเวรวันที่ {request.WorkDate:dd/MM/yyyy} เปลี่ยนแล้ว กรุณาเปิดตารางใหม่เพื่อตรวจสอบ" });
                if (!reader.IsDBNull(0)) oldShift = Convert.ToInt64(reader.GetValue(0));
                if (!reader.IsDBNull(1)) oldDayOff = Convert.ToBoolean(reader.GetValue(1));
            }
        }
        const string write = """
            UPDATE dbo.TDTMScheduleOverride SET IsDayOff=@Off,ShiftTemplateID=@Shift,
              WorkBranchID=@Branch,Reason=@Reason,IsWeeklyRoster=@Weekly,IsActive=1,UpdateDate=SYSDATETIME(),UpdateBy=@User
              WHERE CompanyID=@C AND EmployeeID=@E AND WorkDate=@D;
            IF @@ROWCOUNT=0
              INSERT dbo.TDTMScheduleOverride(CompanyID,EmployeeID,WorkDate,IsDayOff,ShiftTemplateID,WorkBranchID,Reason,IsWeeklyRoster,IsActive,CreateBy)
              VALUES(@C,@E,@D,@Off,@Shift,@Branch,@Reason,@Weekly,1,@User);
            INSERT dbo.TDTMScheduleOverrideHistory
              (CompanyID,EmployeeID,WorkDate,OldShiftTemplateID,OldIsDayOff,NewShiftTemplateID,NewIsDayOff,Reason,ChangedBy)
              VALUES(@C,@E,@D,@OldShift,@OldOff,@Shift,CASE WHEN @Shift IS NULL AND @Off=0 THEN NULL ELSE @Off END,@Reason,@User);
            """;
        await using var command = new SqlCommand(write, connection, transaction);
        Add(command, "@C", SqlDbType.BigInt, companyId);
        Add(command, "@E", SqlDbType.BigInt, request.EmployeeId);
        Add(command, "@D", SqlDbType.Date, request.WorkDate.ToDateTime(TimeOnly.MinValue));
        Add(command, "@Off", SqlDbType.Bit, request.IsDayOff);
        Add(command, "@Weekly", SqlDbType.Bit, isWeeklyRoster);
        Add(command, "@Shift", SqlDbType.BigInt, request.ShiftTemplateId);
        Add(command, "@OldShift", SqlDbType.BigInt, oldShift);
        Add(command, "@OldOff", SqlDbType.Bit, oldDayOff);
        Add(command, "@Branch", SqlDbType.BigInt, request.WorkBranchId);
        Add(command, "@Reason", SqlDbType.NVarChar, request.Reason?.Trim() ?? "", 1000);
        Add(command, "@User", SqlDbType.BigInt, userId);
        await command.ExecuteNonQueryAsync(cancellationToken);
        return null;
    }

    [HttpGet("override-history")]
    public async Task<IActionResult> OverrideHistory(
        [FromQuery] DateOnly from, [FromQuery] DateOnly to,
        [FromQuery] long? departmentId, [FromQuery] long? employeeId,
        CancellationToken cancellationToken)
    {
        if (!Scope(out var companyId, out _)) return Forbid();
        if (from == default || to == default || from > to)
            return BadRequest(new { message = "กรุณาตรวจสอบช่วงวันที่ทำงาน" });
        await using var connection = await Open(cancellationToken);
        if (!await Can(connection, "VIEW", cancellationToken)) return Forbid();
        var sql = $"""
            SELECT H.WorkDate,H.ChangedAt,E.FullName,D.NameTH,
                   OS.ShiftName,NS.ShiftName,H.OldIsDayOff,H.NewIsDayOff,
                   COALESCE(UP.FullName,U.Username),H.Reason
            FROM dbo.TDTMScheduleOverrideHistory H
            JOIN dbo.TDADEmployee E ON E.CompanyID=H.CompanyID AND E.EmployeeID=H.EmployeeID
            LEFT JOIN dbo.TDADOrganizationUnit D ON D.OrgUnitID=E.DepartmentOrgUnitID
            LEFT JOIN dbo.TDTMShiftTemplate OS ON OS.CompanyID=H.CompanyID AND OS.ShiftTemplateID=H.OldShiftTemplateID
            LEFT JOIN dbo.TDTMShiftTemplate NS ON NS.CompanyID=H.CompanyID AND NS.ShiftTemplateID=H.NewShiftTemplateID
            LEFT JOIN dbo.TDADUser U ON U.CompanyID=H.CompanyID AND U.UserID=H.ChangedBy
            OUTER APPLY (SELECT TOP(1) P.FullName FROM dbo.TDADUserEmployee UE
                JOIN dbo.TDADEmployee P ON P.CompanyID=UE.CompanyID AND P.EmployeeID=UE.EmployeeID
                WHERE UE.CompanyID=H.CompanyID AND UE.UserID=H.ChangedBy AND UE.IsActive=1) UP
            WHERE H.CompanyID=@C AND {DutyFlag("H.EmployeeID","H.WorkDate")}=0 AND H.WorkDate BETWEEN @From AND @To
              AND (@Department IS NULL OR E.DepartmentOrgUnitID=@Department)
              AND (@Employee IS NULL OR H.EmployeeID=@Employee)
            ORDER BY H.ChangedAt DESC,H.ScheduleOverrideHistoryID DESC
            """;
        await using var command = new SqlCommand(sql, connection);
        Add(command, "@C", SqlDbType.BigInt, companyId);
        Add(command, "@From", SqlDbType.Date, from.ToDateTime(TimeOnly.MinValue));
        Add(command, "@To", SqlDbType.Date, to.ToDateTime(TimeOnly.MinValue));
        Add(command, "@Department", SqlDbType.BigInt, departmentId);
        Add(command, "@Employee", SqlDbType.BigInt, employeeId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        var rows = new List<object>();
        while (await reader.ReadAsync(cancellationToken))
            rows.Add(new {
                workDate = reader.GetDateTime(0).ToString("yyyy-MM-dd"),
                changedAt = reader.GetDateTime(1),
                employee = reader.GetString(2),
                department = reader.IsDBNull(3) ? null : reader.GetString(3),
                oldShift = reader.IsDBNull(4) ? null : reader.GetString(4),
                newShift = reader.IsDBNull(5) ? null : reader.GetString(5),
                oldIsDayOff = reader.IsDBNull(6) ? (bool?)null : reader.GetBoolean(6),
                newIsDayOff = reader.IsDBNull(7) ? (bool?)null : reader.GetBoolean(7),
                changedBy = reader.IsDBNull(8) ? null : reader.GetString(8),
                reason = reader.GetString(9)
            });
        return Ok(rows);
    }
}
