SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;

IF OBJECT_ID(N'dbo.TDTMBranchHoliday',N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDTMBranchHoliday (
        BranchHolidayID bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_TDTMBranchHoliday PRIMARY KEY,
        CompanyID bigint NOT NULL,
        BranchID bigint NOT NULL,
        HolidayDate date NOT NULL,
        HolidayName nvarchar(200) NOT NULL,
        IsActive bit NOT NULL CONSTRAINT DF_TDTMBranchHoliday_Active DEFAULT(1),
        CreateDate datetime2(3) NOT NULL CONSTRAINT DF_TDTMBranchHoliday_Created DEFAULT(SYSUTCDATETIME()),
        CreateBy bigint NULL,
        UpdateDate datetime2(3) NULL,
        UpdateBy bigint NULL,
        RowVersion rowversion NOT NULL,
        CONSTRAINT FK_TDTMBranchHoliday_Branch FOREIGN KEY(BranchID) REFERENCES dbo.TDADBranch(BranchID)
    );
    CREATE UNIQUE INDEX UX_TDTMBranchHoliday_ActiveDate ON dbo.TDTMBranchHoliday(CompanyID,BranchID,HolidayDate) WHERE IsActive=1;
END;

IF OBJECT_ID(N'dbo.TDTMBranchHolidayAudit',N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDTMBranchHolidayAudit (
        BranchHolidayAuditID bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_TDTMBranchHolidayAudit PRIMARY KEY,
        CompanyID bigint NOT NULL,
        BranchHolidayID bigint NOT NULL,
        ActionCode varchar(10) NOT NULL,
        BeforeJson nvarchar(max) NULL,
        AfterJson nvarchar(max) NULL,
        ActorUserID bigint NOT NULL,
        OccurredDate datetime2(3) NOT NULL CONSTRAINT DF_TDTMBranchHolidayAudit_Date DEFAULT(SYSUTCDATETIME())
    );
END;

-- Materialize only dates that existed in a calendar or branch exception.
-- Branch exceptions override the effective branch or company calendar.
;WITH CandidateDates AS (
    SELECT B.CompanyID,B.BranchID,D.HolidayDate
    FROM dbo.TDADBranch B
    JOIN dbo.TDTMHolidayDate D ON D.CompanyID=B.CompanyID AND D.IsActive=1
    WHERE B.IsActive=1
    UNION
    SELECT E.CompanyID,E.BranchID,E.HolidayDate
    FROM dbo.TDTMBranchHolidayException E
    JOIN dbo.TDADBranch B ON B.CompanyID=E.CompanyID AND B.BranchID=E.BranchID AND B.IsActive=1
    WHERE E.IsActive=1
), Resolved AS (
    SELECT C.CompanyID,C.BranchID,C.HolidayDate,
           CASE WHEN E.BranchHolidayExceptionID IS NOT NULL THEN E.IsHoliday
                WHEN D.HolidayDateID IS NOT NULL THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END AS IsHoliday,
           COALESCE(NULLIF(E.HolidayName,N''),D.HolidayName,N'วันหยุด') AS HolidayName
    FROM CandidateDates C
    OUTER APPLY (SELECT TOP(1) BranchHolidayExceptionID,IsHoliday,HolidayName FROM dbo.TDTMBranchHolidayException
        WHERE CompanyID=C.CompanyID AND BranchID=C.BranchID AND HolidayDate=C.HolidayDate AND IsActive=1
        ORDER BY BranchHolidayExceptionID DESC) E
    OUTER APPLY (SELECT TOP(1) HolidayCalendarID FROM dbo.TDTMBranchHolidayCalendarAssignment
        WHERE CompanyID=C.CompanyID AND BranchID=C.BranchID AND IsActive=1 AND EffectiveFrom<=C.HolidayDate
          AND (EffectiveTo IS NULL OR EffectiveTo>=C.HolidayDate) ORDER BY EffectiveFrom DESC,BranchHolidayCalendarAssignmentID DESC) B
    OUTER APPLY (SELECT TOP(1) HolidayCalendarID FROM dbo.TDTMDefaultHolidayCalendarVersion
        WHERE CompanyID=C.CompanyID AND IsActive=1 AND EffectiveFrom<=C.HolidayDate
          AND (EffectiveTo IS NULL OR EffectiveTo>=C.HolidayDate) ORDER BY EffectiveFrom DESC,DefaultHolidayCalendarVersionID DESC) F
    OUTER APPLY (SELECT TOP(1) HolidayDateID,HolidayName FROM dbo.TDTMHolidayDate
        WHERE CompanyID=C.CompanyID AND HolidayCalendarID=COALESCE(B.HolidayCalendarID,F.HolidayCalendarID)
          AND HolidayDate=C.HolidayDate AND IsActive=1 ORDER BY HolidayDateID DESC) D
)
SELECT R.CompanyID,R.BranchID,R.HolidayDate,R.HolidayName
INTO #ExpectedBranchHolidays FROM Resolved R WHERE R.IsHoliday=1;

INSERT dbo.TDTMBranchHoliday(CompanyID,BranchID,HolidayDate,HolidayName)
SELECT R.CompanyID,R.BranchID,R.HolidayDate,R.HolidayName FROM #ExpectedBranchHolidays R
WHERE NOT EXISTS(SELECT 1 FROM dbo.TDTMBranchHoliday H
    WHERE H.CompanyID=R.CompanyID AND H.BranchID=R.BranchID AND H.HolidayDate=R.HolidayDate AND H.IsActive=1);

IF EXISTS(
    SELECT CompanyID,BranchID,HolidayDate,HolidayName FROM #ExpectedBranchHolidays
    EXCEPT SELECT CompanyID,BranchID,HolidayDate,HolidayName FROM dbo.TDTMBranchHoliday WHERE IsActive=1
) OR EXISTS(
    SELECT CompanyID,BranchID,HolidayDate,HolidayName FROM dbo.TDTMBranchHoliday WHERE IsActive=1
    EXCEPT SELECT CompanyID,BranchID,HolidayDate,HolidayName FROM #ExpectedBranchHolidays
)
    THROW 52352, N'ผลการย้ายวันหยุดไม่ตรงกับข้อมูลเดิม', 1;

COMMIT;
