IF OBJECT_ID(N'dbo.TDTMWorkScheduleGroupAssignmentHistory', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDTMWorkScheduleGroupAssignmentHistory (
        HistoryID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        CompanyID bigint NOT NULL,
        AssignmentID bigint NOT NULL,
        EmployeeID bigint NOT NULL,
        OldGroupID bigint NOT NULL,
        NewGroupID bigint NOT NULL,
        EffectiveFrom date NOT NULL,
        EffectiveTo date NULL,
        Reason nvarchar(1000) NOT NULL,
        ChangedBy bigint NOT NULL,
        ChangedAt datetime2(3) NOT NULL DEFAULT SYSDATETIME()
    );
END
