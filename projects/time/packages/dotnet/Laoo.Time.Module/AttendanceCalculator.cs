using System.Data;
using Microsoft.Data.SqlClient;

namespace LaooTimeModule;

public static class AttendanceCalculator
{
    private sealed record Session(long Id, int Sequence, string Name, DateTime ScheduledIn, DateTime ScheduledOut,
        DateTime InStart, DateTime InEnd, DateTime OutStart, DateTime OutEnd, int LateTolerance, int EarlyTolerance, string Type, bool UseSessionCalculation);

    public static async Task RecalculateAsync(SqlConnection connection, SqlTransaction transaction,
        long companyId, long employeeId, DateOnly workDate, long actorId, CancellationToken token)
    {
        var periodState = await PeriodStateAsync(connection, transaction, companyId, employeeId, workDate, token);
        if (periodState == "FINALIZED") return;
        var periodIssue = periodState == "GAP" ? $"ยังไม่มีงวดคำนวณเวลาครอบคลุมวันที่ {workDate:dd/MM/yyyy}" : null;
        var (shiftVersionId, sessions, breaks) = await Schedule(connection, transaction, companyId, employeeId, workDate, token);
        var resultVersion = await NextVersion(connection, transaction, companyId, employeeId, workDate, token);
        await using (var deactivate = new SqlCommand("UPDATE dbo.TDTMAttendanceResult SET IsCurrent=0 WHERE CompanyID=@C AND EmployeeID=@E AND WorkDate=@D AND IsCurrent=1", connection, transaction))
        { Add(deactivate, "@C", SqlDbType.BigInt, companyId); Add(deactivate, "@E", SqlDbType.BigInt, employeeId); Add(deactivate, "@D", SqlDbType.Date, workDate.ToDateTime(TimeOnly.MinValue)); await deactivate.ExecuteNonQueryAsync(token); }

        if (sessions.Count == 0)
        {
            await InsertResult(connection, transaction, companyId, employeeId, workDate, null, resultVersion, periodIssue is null ? "DAY_OFF" : "UNRESOLVED", 0, 0, 0, 0, periodIssue, actorId, [], token);
            return;
        }

        var rows = new List<(Session Session, DateTime? In, DateTime? Out, int Work, int Late, int Early)>();
        foreach (var session in sessions)
        {
            var input = await Endpoint(connection, transaction, companyId, employeeId, workDate, session.Id, "IN", session.InStart, session.InEnd, true, token);
            var output = await Endpoint(connection, transaction, companyId, employeeId, workDate, session.Id, "OUT", session.OutStart, session.OutEnd, false, token);
            var work = input.HasValue && output.HasValue && output > input
                ? Math.Max(0, (int)(output.Value - input.Value).TotalMinutes - OverlapMinutes(input.Value, output.Value, breaks)) : 0;
            var late = input.HasValue ? Math.Max(0, (int)(input.Value - session.ScheduledIn).TotalMinutes - session.LateTolerance) : 0;
            var early = output.HasValue ? Math.Max(0, (int)(session.ScheduledOut - output.Value).TotalMinutes - session.EarlyTolerance) : 0;
            rows.Add((session, input, output, work, late, early));
        }
        var overtime = 0;
        if (sessions[0].UseSessionCalculation)
        {
            var exclusions = rows.Where(x => x.Session.Type == "BREAK" && x.Out > x.In)
                .Select(x => (x.In!.Value, x.Out!.Value)).ToList();
            // Allocate OT first so regular time excludes any overlap with OT.
            foreach (var index in Enumerable.Range(0, rows.Count).OrderBy(i => rows[i].Session.Type != "OT"))
            {
                var row = rows[index];
                var minutes = 0;
                if (row.Session.Type != "BREAK" && row.In is DateTime start && row.Out is DateTime end && end > start)
                {
                    minutes = ShiftIntervals.NetMinutes(start, end, exclusions);
                    exclusions.Add((start, end));
                }
                if (row.Session.Type == "OT") overtime += minutes;
                rows[index] = (row.Session, row.In, row.Out, minutes,
                    row.Session.Type == "WORK" ? row.Late : 0, row.Session.Type == "WORK" ? row.Early : 0);
            }
        }
        var unresolved = rows.Any(x => !x.In.HasValue || !x.Out.HasValue || x.Out <= x.In);
        var reason = unresolved ? "ข้อมูลเวลาเข้า/ออกไม่ครบตามรอบที่กำหนด" : null;
        var scheduled = sessions[0].UseSessionCalculation ? RegularMinutes(sessions) : sessions.Sum(x => (int)(x.ScheduledOut - x.ScheduledIn).TotalMinutes) - OverlapMinutes(sessions.Min(x => x.ScheduledIn), sessions.Max(x => x.ScheduledOut), breaks);
        var leaveRows = await ApprovedLeaveRows(connection, transaction, companyId, employeeId, workDate, token);
        var leaveMinutes = leaveRows.Sum(x => x.UnitCode == "DAY" ? Math.Max(0, scheduled) : (int)x.Quantity);
        var status = leaveMinutes >= Math.Max(0, scheduled) && scheduled > 0 ? "LEAVE" : leaveMinutes > 0 && unresolved ? "LEAVE_PARTIAL" : unresolved ? "UNRESOLVED" : "COMPLETE";
        if (periodIssue is not null) { status = "UNRESOLVED"; reason = periodIssue; }
        var resultId = await InsertResult(connection, transaction, companyId, employeeId, workDate, shiftVersionId, resultVersion,
            status, Math.Max(0, scheduled), rows.Sum(x => x.Work) - overtime, rows.Sum(x => x.Late), rows.Sum(x => x.Early), status.StartsWith("LEAVE", StringComparison.Ordinal) ? null : reason, actorId, rows, token, overtime);
        foreach (var leave in leaveRows)
            await ApplyLeave(connection, transaction, companyId, resultId, leave.RequestId, leave.DateId, leave.UnitCode == "DAY" ? Math.Max(0, scheduled) : (int)leave.Quantity, actorId, token);
    }

    private static async Task<string?> PeriodStateAsync(SqlConnection connection, SqlTransaction transaction,
        long companyId, long employeeId, DateOnly workDate, CancellationToken token)
    {
        await using var locked = new SqlCommand("""
SELECT CASE WHEN P.PeriodStatusCode IS NOT NULL THEN P.PeriodStatusCode
 WHEN EXISTS(SELECT 1 FROM dbo.TDTMGroupAttendancePeriod G WHERE G.CompanyID=A.CompanyID AND G.AttendancePeriodSchemeID=A.AttendancePeriodSchemeID) THEN 'GAP' END
FROM dbo.VWTMEffectivePeriodAssignment A
LEFT JOIN dbo.TDTMAttendancePeriod P ON P.CompanyID=A.CompanyID AND P.AttendancePeriodSchemeID=A.AttendancePeriodSchemeID
AND @D BETWEEN P.PeriodStartDate AND P.PeriodEndDate
WHERE A.CompanyID=@C AND A.EmployeeID=@E AND A.EffectiveFrom<=@D AND (A.EffectiveTo IS NULL OR A.EffectiveTo>=@D)
""", connection, transaction);
        Add(locked,"@C",SqlDbType.BigInt,companyId); Add(locked,"@E",SqlDbType.BigInt,employeeId);
        Add(locked,"@D",SqlDbType.Date,workDate.ToDateTime(TimeOnly.MinValue));
        return await locked.ExecuteScalarAsync(token) as string;
    }

    public static async Task<int> ScheduledNetMinutesAsync(
        SqlConnection connection, SqlTransaction transaction, long companyId,
        long employeeId, DateOnly workDate, CancellationToken token)
    {
        if (await PeriodStateAsync(connection, transaction, companyId, employeeId, workDate, token) == "FINALIZED")
            throw new InvalidOperationException("ไม่สามารถคำนวณเวลาในงวดที่ปิดแล้ว");
        var (_, sessions, breaks) = await Schedule(
            connection, transaction, companyId, employeeId, workDate, token);
        if (sessions.Count == 0) return 0;
        if (sessions[0].UseSessionCalculation) return RegularMinutes(sessions);
        var scheduled = sessions.Sum(x =>
            (int)(x.ScheduledOut - x.ScheduledIn).TotalMinutes);
        var deductedBreaks = OverlapMinutes(
            sessions.Min(x => x.ScheduledIn),
            sessions.Max(x => x.ScheduledOut),
            breaks);
        return Math.Max(0, scheduled - deductedBreaks);
    }

    public static async Task<int> ScheduledLeaveMinutesAsync(
        SqlConnection connection, SqlTransaction transaction, long companyId,
        long employeeId, DateOnly workDate, int startMinute, int endMinute,
        CancellationToken token)
    {
        if (await PeriodStateAsync(connection, transaction, companyId, employeeId, workDate, token) == "FINALIZED")
            throw new InvalidOperationException("ไม่สามารถคำนวณเวลาในงวดที่ปิดแล้ว");
        if (startMinute < 0 || endMinute > 1440 || endMinute <= startMinute)
            return 0;
        var (_, sessions, breaks) = await Schedule(
            connection, transaction, companyId, employeeId, workDate, token);
        var start = workDate.ToDateTime(TimeOnly.MinValue).AddMinutes(startMinute);
        var end = workDate.ToDateTime(TimeOnly.MinValue).AddMinutes(endMinute);
        if (sessions.Count > 0 && sessions[0].UseSessionCalculation) return RegularMinutes(sessions, start, end);
        var scheduled = sessions.Sum(session => (int)Math.Max(0,
            (Min(end, session.ScheduledOut) - Max(start, session.ScheduledIn)).TotalMinutes));
        return Math.Max(0, scheduled - OverlapMinutes(start, end, breaks));
    }

    private static int RegularMinutes(List<Session> sessions, DateTime? from = null, DateTime? to = null)
    {
        var exclusions = sessions.Where(x => x.Type != "WORK").Select(x => (x.ScheduledIn, x.ScheduledOut)).ToList();
        var minutes = 0;
        foreach (var session in sessions.Where(x => x.Type == "WORK"))
        {
            var start = Max(from ?? DateTime.MinValue, session.ScheduledIn);
            var end = Min(to ?? DateTime.MaxValue, session.ScheduledOut);
            if (end <= start) continue;
            minutes += ShiftIntervals.NetMinutes(start, end, exclusions);
            exclusions.Add((start, end));
        }
        return minutes;
    }

    private static async Task<DateTime?> Endpoint(SqlConnection c, SqlTransaction tx, long company, long employee, DateOnly date,
        long rule, string endpoint, DateTime start, DateTime end, bool first, CancellationToken token)
    {
        await using var adjustment = new SqlCommand("SELECT TOP(1) AdjustedDateTime FROM dbo.TDTMTimeAdjustment WHERE CompanyID=@C AND SubjectEmployeeID=@E AND WorkDate=@D AND AttendanceSessionRuleID=@R AND EndpointCode=@P ORDER BY CreateDate DESC,TimeAdjustmentID DESC", c, tx);
        Add(adjustment, "@C", SqlDbType.BigInt, company); Add(adjustment, "@E", SqlDbType.BigInt, employee); Add(adjustment, "@D", SqlDbType.Date, date.ToDateTime(TimeOnly.MinValue)); Add(adjustment, "@R", SqlDbType.BigInt, rule); Add(adjustment, "@P", SqlDbType.VarChar, endpoint, 10);
        var value = await adjustment.ExecuteScalarAsync(token); if (value is DateTime adjusted) return adjusted;
        await using var source = new SqlCommand($"SELECT TOP(1) EventDateTime FROM dbo.VWTMAttendanceEventStatus WHERE IsEffective=1 AND CompanyID=@C AND EmployeeID=@E AND EventDateTime>=@S AND EventDateTime<=@T ORDER BY EventDateTime {(first ? "ASC" : "DESC")},AttendanceEventID {(first ? "ASC" : "DESC")}", c, tx);
        Add(source, "@C", SqlDbType.BigInt, company); Add(source, "@E", SqlDbType.BigInt, employee); Add(source, "@S", SqlDbType.DateTime2, start); Add(source, "@T", SqlDbType.DateTime2, end);
        value = await source.ExecuteScalarAsync(token); return value is DateTime eventDateTime ? eventDateTime : null;
    }

    private static async Task<(long? Version, List<Session> Sessions, List<(DateTime Start, DateTime End)> Breaks)> Schedule(SqlConnection c, SqlTransaction tx, long company, long employee, DateOnly date, CancellationToken token)
    {
        const string sql = EffectiveScheduleSql.Cte + """
, V AS(
 SELECT TOP(1) V.ShiftTemplateVersionID,V.UseSessionCalculation,V.LateToleranceMinutes,V.EarlyToleranceMinutes FROM EffectiveShift S JOIN dbo.TDTMShiftTemplateVersion V ON V.CompanyID=@C AND V.ShiftTemplateID=S.ShiftTemplateID WHERE V.IsActive=1 AND V.EffectiveFrom<=@D AND(V.EffectiveTo IS NULL OR V.EffectiveTo>=@D) ORDER BY V.EffectiveFrom DESC,V.ShiftTemplateVersionID DESC)
SELECT V.ShiftTemplateVersionID,R.AttendanceSessionRuleID,R.SequenceNo,R.RuleName,R.ScheduledInDayOffset,R.ScheduledInTime,R.ScheduledOutDayOffset,R.ScheduledOutTime,R.InWindowStartDayOffset,R.InWindowStartTime,R.InWindowEndDayOffset,R.InWindowEndTime,R.OutWindowStartDayOffset,R.OutWindowStartTime,R.OutWindowEndDayOffset,R.OutWindowEndTime,COALESCE(R.LateToleranceMinutes,CASE WHEN V.UseSessionCalculation=1 THEN V.LateToleranceMinutes ELSE 0 END),COALESCE(R.EarlyToleranceMinutes,CASE WHEN V.UseSessionCalculation=1 THEN V.EarlyToleranceMinutes ELSE 0 END),R.SessionTypeCode,V.UseSessionCalculation
FROM V JOIN dbo.TDTMAttendanceSessionRule R ON R.ShiftTemplateVersionID=V.ShiftTemplateVersionID AND R.CompanyID=@C ORDER BY R.SequenceNo;
""";
        await using var q = new SqlCommand(sql, c, tx); Add(q,"@C",SqlDbType.BigInt,company); Add(q,"@E",SqlDbType.BigInt,employee); Add(q,"@D",SqlDbType.Date,date.ToDateTime(TimeOnly.MinValue));
        await using var r = await q.ExecuteReaderAsync(token); var sessions=new List<Session>(); long? version=null;
        while(await r.ReadAsync(token)){version=r.GetInt64(0); DateTime At(int col)=>date.AddDays(r.GetByte(col)).ToDateTime(TimeOnly.FromTimeSpan(r.GetTimeSpan(col+1))); sessions.Add(new Session(r.GetInt64(1),r.GetInt32(2),r.GetString(3),At(4),At(6),At(8),At(10),At(12),At(14),r.GetInt32(16),r.GetInt32(17),r.GetString(18),r.GetBoolean(19)));} await r.CloseAsync();
        var breaks=new List<(DateTime,DateTime)>(); if(!version.HasValue || sessions[0].UseSessionCalculation)return(version,sessions,breaks);
        await using var b=new SqlCommand("SELECT StartDayOffset,StartTime,EndDayOffset,EndTime FROM dbo.TDTMShiftSegment WHERE CompanyID=@C AND ShiftTemplateVersionID=@V AND SegmentTypeCode='BREAK'",c,tx); Add(b,"@C",SqlDbType.BigInt,company);Add(b,"@V",SqlDbType.BigInt,version);await using var br=await b.ExecuteReaderAsync(token);while(await br.ReadAsync(token))breaks.Add((date.AddDays(br.GetByte(0)).ToDateTime(TimeOnly.FromTimeSpan(br.GetTimeSpan(1))),date.AddDays(br.GetByte(2)).ToDateTime(TimeOnly.FromTimeSpan(br.GetTimeSpan(3)))));return(version,sessions,breaks);
    }
    private static int OverlapMinutes(DateTime start,DateTime end,List<(DateTime Start,DateTime End)> ranges)=>ranges.Sum(x=>(int)Math.Max(0,((end<x.End?end:x.End)-(start>x.Start?start:x.Start)).TotalMinutes));
    private static DateTime Min(DateTime left,DateTime right)=>left<right?left:right;
    private static DateTime Max(DateTime left,DateTime right)=>left>right?left:right;
    private static async Task<int> NextVersion(SqlConnection c,SqlTransaction tx,long company,long employee,DateOnly date,CancellationToken token){await using var q=new SqlCommand("SELECT ISNULL(MAX(ResultVersion),0)+1 FROM dbo.TDTMAttendanceResult WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@C AND EmployeeID=@E AND WorkDate=@D",c,tx);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@E",SqlDbType.BigInt,employee);Add(q,"@D",SqlDbType.Date,date.ToDateTime(TimeOnly.MinValue));return Convert.ToInt32(await q.ExecuteScalarAsync(token));}
    private sealed record LeaveRow(long RequestId,long DateId,string UnitCode,decimal Quantity);
    private static async Task<List<LeaveRow>> ApprovedLeaveRows(SqlConnection c,SqlTransaction tx,long company,long employee,DateOnly date,CancellationToken token){await using var q=new SqlCommand("SELECT R.RequestID,D.LeaveRequestDateID,L.UnitCode,D.RequestedQuantity FROM dbo.TDTMRequest R JOIN dbo.TDTMLeaveRequest L ON L.RequestID=R.RequestID JOIN dbo.TDTMLeaveRequestDate D ON D.RequestID=R.RequestID WHERE R.CompanyID=@C AND R.SubjectEmployeeID=@E AND R.ProcessCode='LEAVE_REQUEST' AND R.StatusCode='APPROVED' AND D.WorkDate=@D",c,tx);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@E",SqlDbType.BigInt,employee);Add(q,"@D",SqlDbType.Date,date.ToDateTime(TimeOnly.MinValue));await using var r=await q.ExecuteReaderAsync(token);var rows=new List<LeaveRow>();while(await r.ReadAsync(token))rows.Add(new LeaveRow(r.GetInt64(0),r.GetInt64(1),r.GetString(2),r.GetDecimal(3)));return rows;}
    private static async Task ApplyLeave(SqlConnection c,SqlTransaction tx,long company,long result,long request,long date,int minutes,long actor,CancellationToken token){if(minutes<=0)return;await using var q=new SqlCommand("INSERT dbo.TDTMAttendanceLeaveApplication(CompanyID,AttendanceResultID,LeaveRequestID,LeaveRequestDateID,AppliedLeaveMinutes,CreateBy)VALUES(@C,@R,@Q,@D,@M,@U)",c,tx);Add(q,"@C",SqlDbType.BigInt,company);Add(q,"@R",SqlDbType.BigInt,result);Add(q,"@Q",SqlDbType.BigInt,request);Add(q,"@D",SqlDbType.BigInt,date);Add(q,"@M",SqlDbType.Int,minutes);Add(q,"@U",SqlDbType.BigInt,actor);await q.ExecuteNonQueryAsync(token);}
    private static async Task<long> InsertResult(SqlConnection c,SqlTransaction tx,long company,long employee,DateOnly date,long? version,int resultVersion,string status,int scheduled,int actual,int late,int early,string? reason,long actor,IReadOnlyList<(Session Session,DateTime? In,DateTime? Out,int Work,int Late,int Early)> rows,CancellationToken token,int overtime=0){await using var h=new SqlCommand("INSERT dbo.TDTMAttendanceResult(CompanyID,EmployeeID,WorkDate,ShiftTemplateVersionID,ResultVersion,StatusCode,ScheduledWorkMinutes,ActualWorkMinutes,ActualOvertimeMinutes,LateMinutes,EarlyMinutes,UnresolvedReason,CreateBy) OUTPUT INSERTED.AttendanceResultID VALUES(@C,@E,@D,@V,@N,@S,@SW,@AW,@OT,@L,@ER,@R,@U)",c,tx);Add(h,"@C",SqlDbType.BigInt,company);Add(h,"@E",SqlDbType.BigInt,employee);Add(h,"@D",SqlDbType.Date,date.ToDateTime(TimeOnly.MinValue));Add(h,"@V",SqlDbType.BigInt,version);Add(h,"@N",SqlDbType.Int,resultVersion);Add(h,"@S",SqlDbType.VarChar,status,20);Add(h,"@SW",SqlDbType.Int,scheduled);Add(h,"@OT",SqlDbType.Int,overtime);Add(h,"@AW",SqlDbType.Int,actual);Add(h,"@L",SqlDbType.Int,late);Add(h,"@ER",SqlDbType.Int,early);Add(h,"@R",SqlDbType.NVarChar,reason,1000);Add(h,"@U",SqlDbType.BigInt,actor);var id=Convert.ToInt64(await h.ExecuteScalarAsync(token));foreach(var row in rows){await using var d=new SqlCommand("INSERT dbo.TDTMAttendanceSessionResult(AttendanceResultID,AttendanceSessionRuleID,SequenceNo,SessionStatusCode,ActualInDateTime,ActualOutDateTime,WorkMinutes,LateMinutes,EarlyMinutes)VALUES(@I,@R,@N,@S,@IN,@OUT,@W,@L,@E)",c,tx);Add(d,"@I",SqlDbType.BigInt,id);Add(d,"@R",SqlDbType.BigInt,row.Session.Id);Add(d,"@N",SqlDbType.Int,row.Session.Sequence);Add(d,"@S",SqlDbType.VarChar,row.In.HasValue&&row.Out.HasValue&&row.Out>row.In?"COMPLETE":"UNRESOLVED",20);Add(d,"@IN",SqlDbType.DateTime2,row.In);Add(d,"@OUT",SqlDbType.DateTime2,row.Out);Add(d,"@W",SqlDbType.Int,row.Work);Add(d,"@L",SqlDbType.Int,row.Late);Add(d,"@E",SqlDbType.Int,row.Early);await d.ExecuteNonQueryAsync(token);}return id;}
    private static void Add(SqlCommand q,string name,SqlDbType type,object? value,int size=0){var p=size==0?q.Parameters.Add(name,type):q.Parameters.Add(name,type,size);p.Value=value??DBNull.Value;}
}
