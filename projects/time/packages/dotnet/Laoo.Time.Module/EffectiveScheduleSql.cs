namespace LaooTimeModule;

internal static class EffectiveScheduleSql
{
    internal const string Source = """
FROM(VALUES(1))Seed(N)
 OUTER APPLY(SELECT TOP(1) ShiftTemplateID,IsDayOff,Reason,IsWeeklyRoster,CONVERT(varchar(16),CONVERT(binary(8),RowVersion),2) VersionToken FROM dbo.TDTMScheduleOverride WHERE CompanyID=@C AND EmployeeID=@E AND WorkDate=@D AND IsActive=1 ORDER BY ScheduleOverrideID DESC)O
 OUTER APPLY(SELECT TOP(1) HomeBranchID FROM dbo.TDADEmployeeOrganizationAssignment WHERE CompanyID=@C AND EmployeeID=@E AND IsActive=1 AND EffectiveFrom<=@D AND(EffectiveTo IS NULL OR EffectiveTo>=@D) ORDER BY EffectiveFrom DESC,EmployeeOrganizationAssignmentID DESC)HB
 OUTER APPLY(SELECT TOP(1) BranchHolidayID FROM dbo.TDTMBranchHoliday WHERE CompanyID=@C AND BranchID=HB.HomeBranchID AND HolidayDate=@D AND IsActive=1)HD
 OUTER APPLY(SELECT TOP(1) WorkScheduleGroupID,EffectiveFrom,EffectiveTo FROM dbo.TDTMWorkScheduleGroupAssignment WHERE CompanyID=@C AND EmployeeID=@E AND IsActive=1 AND EffectiveFrom<=@D AND(EffectiveTo IS NULL OR EffectiveTo>=@D) ORDER BY EffectiveFrom DESC)A
 CROSS APPLY(SELECT A.WorkScheduleGroupID,@D AS WorkDate) X
""" + GroupSchedule;
    internal const string GroupSchedule = """
 OUTER APPLY(SELECT TOP(1) R.RotationPatternID,R.PeriodShiftID,R.AnchorDate,JSON_QUERY(R.ShiftSequence,'$.slots') ShiftSequence,
   COALESCE(R.AnchorDate,P.RuleAnchorDate) RuleAnchorDate,
   COALESCE(TRY_CONVERT(int,JSON_VALUE(R.ShiftSequence,'$.interval')),P.RuleIntervalDays) RuleIntervalDays,
   COALESCE(JSON_VALUE(R.ShiftSequence,'$.cuts'),P.RuleBoundaries) RuleBoundaries,
   COALESCE(JSON_VALUE(R.ShiftSequence,'$.rule'),P.RuleCode) RuleCode,R.EffectiveFrom,R.EffectiveTo FROM (
     SELECT RotationPatternID,AnchorDate,ShiftSequence,EffectiveFrom,EffectiveTo,CompanyID,WorkScheduleGroupID,IsActive,CAST(NULL AS bigint) PeriodShiftID,0 Priority
     FROM dbo.TDTMGroupShiftRotation
     UNION ALL
     SELECT RotationPatternID,PeriodStart,NULL,
       PeriodStart,PeriodEnd,CompanyID,WorkScheduleGroupID,1,ShiftTemplateID,1 FROM dbo.TDTMPeriodGroupShift
   ) R JOIN dbo.TDTMRotationPattern P ON P.CompanyID=R.CompanyID AND P.RotationPatternID=R.RotationPatternID AND P.IsActive=1 WHERE R.CompanyID=@C AND R.WorkScheduleGroupID=X.WorkScheduleGroupID AND R.IsActive=1 AND R.EffectiveFrom<=X.WorkDate AND(R.EffectiveTo IS NULL OR R.EffectiveTo>=X.WorkDate) ORDER BY R.Priority DESC,R.EffectiveFrom DESC)G
 OUTER APPLY(SELECT TOP(1) RotationPatternVersionID,EffectiveFrom,EffectiveTo,CycleDays FROM dbo.TDTMRotationPatternVersion WHERE CompanyID=@C AND RotationPatternID=G.RotationPatternID AND IsActive=1 AND EffectiveFrom<=X.WorkDate AND(EffectiveTo IS NULL OR EffectiveTo>=X.WorkDate) ORDER BY EffectiveFrom DESC)PV
 OUTER APPLY(SELECT TOP(1) ShiftTemplateID,IsDayOff FROM dbo.TDTMRotationDay WHERE CompanyID=@C AND RotationPatternVersionID=PV.RotationPatternVersionID AND DayNo=((DATEDIFF(day,CASE WHEN G.ShiftSequence IS NULL AND G.PeriodShiftID IS NULL THEN G.AnchorDate ELSE (SELECT MIN(H.EffectiveFrom) FROM dbo.TDTMRotationPatternVersion H WHERE H.CompanyID=@C AND H.RotationPatternID=G.RotationPatternID) END,X.WorkDate)%PV.CycleDays+PV.CycleDays)%PV.CycleDays)+1)BaseDay

 OUTER APPLY(SELECT CASE G.RuleCode
   WHEN 'INTERVAL' THEN DATEDIFF(day,G.RuleAnchorDate,X.WorkDate)/NULLIF(G.RuleIntervalDays,0)
                       -DATEDIFF(day,G.RuleAnchorDate,G.EffectiveFrom)/NULLIF(G.RuleIntervalDays,0)
   WHEN 'MONTHLY' THEN (SELECT COUNT(*) FROM STRING_SPLIT(G.RuleBoundaries,','))*DATEDIFF(month,G.EffectiveFrom,X.WorkDate)
     +(SELECT COUNT(*) FROM STRING_SPLIT(G.RuleBoundaries,',') WHERE TRY_CONVERT(int,value)<=DAY(X.WorkDate))
     -(SELECT COUNT(*) FROM STRING_SPLIT(G.RuleBoundaries,',') WHERE TRY_CONVERT(int,value)<=DAY(G.EffectiveFrom)) END AS PeriodNo) PeriodIndex
 OUTER APPLY(SELECT COUNT(*) SlotCount FROM OPENJSON(G.ShiftSequence)) Slots
 OUTER APPLY(SELECT TRY_CONVERT(bigint,value) ShiftID FROM OPENJSON(G.ShiftSequence)
    WHERE TRY_CONVERT(int,[key])=PeriodIndex.PeriodNo%NULLIF(Slots.SlotCount,0)) Selected
 OUTER APPLY(SELECT CASE WHEN G.PeriodShiftID IS NOT NULL THEN G.PeriodShiftID WHEN G.ShiftSequence IS NULL THEN BaseDay.ShiftTemplateID ELSE Selected.ShiftID END ShiftTemplateID,
    BaseDay.IsDayOff) RD
""";
    internal const string Shift = "CASE WHEN O.IsDayOff=1 THEN NULL WHEN O.IsDayOff=0 THEN O.ShiftTemplateID WHEN HD.BranchHolidayID IS NULL AND RD.IsDayOff=0 THEN RD.ShiftTemplateID END";
    internal const string Cte = "WITH EffectiveShift AS (SELECT " + Shift + " AS ShiftTemplateID " + Source + ")";
}
