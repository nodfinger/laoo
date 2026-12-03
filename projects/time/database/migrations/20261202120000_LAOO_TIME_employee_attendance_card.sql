IF OBJECT_ID(N'dbo.TDTMEmployeeAttendanceCard', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDTMEmployeeAttendanceCard (
        CompanyID bigint NOT NULL,
        EmployeeID bigint NOT NULL,
        CardNumber nvarchar(100) NULL,
        RowVersion rowversion NOT NULL,
        UpdateDate datetime2(3) NOT NULL DEFAULT SYSDATETIME(),
        UpdateBy bigint NOT NULL,
        CONSTRAINT PK_TDTMEmployeeAttendanceCard PRIMARY KEY (CompanyID, EmployeeID)
    );
END;
