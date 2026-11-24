namespace LaooTimeModule;

internal static class EffectiveScheduleSql
{
    internal const string Source = """
FROM(VALUES(1))X(N)
 OUTER APPLY(SELECT TOP(1) ShiftTemplateID,IsDayOff,Reason FROM dbo.TDTMScheduleOverride WHERE CompanyID=@C AND EmployeeID=@E AND WorkDate=@D AND IsActive=1 ORDER BY ScheduleOverrideID DESC)O
 OUTER APPLY(SELECT TOP(1) HomeBranchID FROM dbo.TDADEmployeeOrganizationAssignment WHERE CompanyID=@C AND EmployeeID=@E AND IsActive=1 AND EffectiveFrom<=@D AND(EffectiveTo IS NULL OR EffectiveTo>=@D) ORDER BY EffectiveFrom DESC,EmployeeOrganizationAssignmentID DESC)HB
 OUTER APPLY(SELECT TOP(1) BranchHolidayID FROM dbo.TDTMBranchHoliday WHERE CompanyID=@C AND BranchID=HB.HomeBranchID AND HolidayDate=@D AND IsActive=1)HD
 OUTER APPLY(SELECT TOP(1) WorkScheduleGroupID FROM dbo.TDTMWorkScheduleGroupAssignment WHERE CompanyID=@C AND EmployeeID=@E AND IsActive=1 AND EffectiveFrom<=@D AND(EffectiveTo IS NULL OR EffectiveTo>=@D) ORDER BY EffectiveFrom DESC)A
 OUTER APPLY(SELECT TOP(1) R.RotationPatternID,R.AnchorDate,R.EffectiveFrom,R.EffectiveTo FROM dbo.TDTMGroupShiftRotation R JOIN dbo.TDTMRotationPattern P ON P.CompanyID=R.CompanyID AND P.RotationPatternID=R.RotationPatternID AND P.IsActive=1 WHERE R.CompanyID=@C AND R.WorkScheduleGroupID=A.WorkScheduleGroupID AND R.IsActive=1 AND R.EffectiveFrom<=@D AND(R.EffectiveTo IS NULL OR R.EffectiveTo>=@D) ORDER BY R.EffectiveFrom DESC)G
 OUTER APPLY(SELECT TOP(1) RotationPatternVersionID,CycleDays FROM dbo.TDTMRotationPatternVersion WHERE CompanyID=@C AND RotationPatternID=G.RotationPatternID AND IsActive=1 AND EffectiveFrom<=@D AND(EffectiveTo IS NULL OR EffectiveTo>=@D) ORDER BY EffectiveFrom DESC)PV
 OUTER APPLY(SELECT TOP(1) ShiftTemplateID,IsDayOff FROM dbo.TDTMRotationDay WHERE CompanyID=@C AND RotationPatternVersionID=PV.RotationPatternVersionID AND DayNo=((DATEDIFF(day,G.AnchorDate,@D)%PV.CycleDays+PV.CycleDays)%PV.CycleDays)+1)RD
""";
    internal const string Shift = "CASE WHEN O.IsDayOff=1 THEN NULL WHEN O.IsDayOff=0 THEN O.ShiftTemplateID WHEN HD.BranchHolidayID IS NULL AND RD.IsDayOff=0 THEN RD.ShiftTemplateID END";
    internal const string Cte = "WITH EffectiveShift AS (SELECT " + Shift + " AS ShiftTemplateID " + Source + ")";
}
