IF OBJECT_ID('dbo.TDTMGroupAttendancePeriod','U') IS NULL
CREATE TABLE dbo.TDTMGroupAttendancePeriod (
 CompanyID bigint NOT NULL,
 WorkScheduleGroupID bigint NOT NULL REFERENCES dbo.TDTMWorkScheduleGroup(WorkScheduleGroupID),
 EffectiveFrom date NOT NULL,
 AttendancePeriodSchemeID bigint NOT NULL REFERENCES dbo.TDTMAttendancePeriodScheme(AttendancePeriodSchemeID),
 CreateBy bigint NOT NULL,
 PRIMARY KEY(CompanyID,WorkScheduleGroupID,EffectiveFrom)
);
IF EXISTS(SELECT 1 FROM sys.check_constraints WHERE name='CK_TDTMAttendancePeriodSchemeVersion_Pattern')
 ALTER TABLE dbo.TDTMAttendancePeriodSchemeVersion DROP CONSTRAINT CK_TDTMAttendancePeriodSchemeVersion_Pattern;
ALTER TABLE dbo.TDTMAttendancePeriodSchemeVersion ADD CONSTRAINT CK_TDTMAttendancePeriodSchemeVersion_Pattern
 CHECK(PatternCode IN ('CALENDAR_MONTH','CUT_OFF_DAY','FIXED_INTERVAL','CUSTOM_CALENDAR','HALF_MONTH'));
GO
CREATE OR ALTER VIEW dbo.VWTMEffectivePeriodAssignment AS
WITH GroupPeriods AS (
 SELECT *,LEAD(EffectiveFrom) OVER(PARTITION BY CompanyID,WorkScheduleGroupID ORDER BY EffectiveFrom) NextStart
 FROM dbo.TDTMGroupAttendancePeriod
), Sources AS (
 SELECT CompanyID,EmployeeID,AttendancePeriodSchemeID,EffectiveFrom,EffectiveTo,
 CASE WHEN AssignmentSourceCode='DEFAULT' THEN 3 ELSE 1 END Priority
 FROM dbo.TDTMEmployeeAttendancePeriodAssignment
 UNION ALL
 SELECT A.CompanyID,A.EmployeeID,G.AttendancePeriodSchemeID,B.StartDate,B.EndDate,2
 FROM dbo.TDTMWorkScheduleGroupAssignment A JOIN GroupPeriods G ON G.CompanyID=A.CompanyID AND G.WorkScheduleGroupID=A.WorkScheduleGroupID
 CROSS APPLY(SELECT MAX(D) StartDate FROM (VALUES(A.EffectiveFrom),(G.EffectiveFrom)) V(D)) S
 CROSS APPLY(SELECT S.StartDate,MIN(D) EndDate FROM (VALUES(A.EffectiveTo),(DATEADD(day,-1,G.NextStart))) V(D)) B
 WHERE A.IsActive=1 AND (B.EndDate IS NULL OR B.EndDate>=B.StartDate)
 UNION ALL
 SELECT E.CompanyID,E.EmployeeID,D.AttendancePeriodSchemeID,D.EffectiveFrom,D.EffectiveTo,4
 FROM dbo.TDADEmployee E JOIN dbo.TDTMDefaultAttendancePeriodSchemeVersion D ON D.CompanyID=E.CompanyID AND D.IsActive=1
), Boundaries AS (
 SELECT CompanyID,EmployeeID,EffectiveFrom D FROM Sources
 UNION SELECT CompanyID,EmployeeID,DATEADD(day,1,NULLIF(EffectiveTo,'99991231')) FROM Sources WHERE EffectiveTo<'99991231'
), Intervals AS (
 SELECT *,DATEADD(day,-1,LEAD(D) OVER(PARTITION BY CompanyID,EmployeeID ORDER BY D)) EndDate FROM Boundaries
), Resolved AS (
 SELECT I.CompanyID,I.EmployeeID,I.D,I.EndDate,A.AttendancePeriodSchemeID
 FROM Intervals I OUTER APPLY(SELECT TOP(1) S.AttendancePeriodSchemeID FROM Sources S
 WHERE S.CompanyID=I.CompanyID AND S.EmployeeID=I.EmployeeID AND S.EffectiveFrom<=I.D AND (S.EffectiveTo IS NULL OR S.EffectiveTo>=I.D)
 ORDER BY S.Priority,S.EffectiveFrom DESC,S.AttendancePeriodSchemeID) A
), Changes AS (
 SELECT *,CASE WHEN LAG(AttendancePeriodSchemeID) OVER(PARTITION BY CompanyID,EmployeeID ORDER BY D)=AttendancePeriodSchemeID THEN 0 ELSE 1 END Changed FROM Resolved
), Runs AS (
 SELECT *,SUM(Changed) OVER(PARTITION BY CompanyID,EmployeeID ORDER BY D ROWS UNBOUNDED PRECEDING) RunID FROM Changes
)
SELECT CompanyID,EmployeeID,AttendancePeriodSchemeID,MIN(D) EffectiveFrom,
 CASE WHEN COUNT_BIG(EndDate)=COUNT_BIG(*) THEN MAX(EndDate) END EffectiveTo
FROM Runs WHERE AttendancePeriodSchemeID IS NOT NULL GROUP BY CompanyID,EmployeeID,AttendancePeriodSchemeID,RunID;
