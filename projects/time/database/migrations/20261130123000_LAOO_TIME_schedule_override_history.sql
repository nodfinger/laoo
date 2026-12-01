IF OBJECT_ID(N'dbo.TDTMScheduleOverrideHistory', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDTMScheduleOverrideHistory
    (
        ScheduleOverrideHistoryID bigint IDENTITY(1,1) NOT NULL
            CONSTRAINT PK_TDTMScheduleOverrideHistory PRIMARY KEY,
        CompanyID bigint NOT NULL,
        EmployeeID bigint NOT NULL,
        WorkDate date NOT NULL,
        OldShiftTemplateID bigint NULL,
        OldIsDayOff bit NULL,
        NewShiftTemplateID bigint NULL,
        NewIsDayOff bit NOT NULL,
        Reason nvarchar(1000) NOT NULL,
        ChangedAt datetime2(3) NOT NULL CONSTRAINT DF_TDTMScheduleOverrideHistory_ChangedAt DEFAULT SYSDATETIME(),
        ChangedBy bigint NOT NULL,
        CONSTRAINT CK_TDTMScheduleOverrideHistory_NewValue CHECK
            ((NewIsDayOff = 1 AND NewShiftTemplateID IS NULL)
             OR (NewIsDayOff = 0 AND NewShiftTemplateID IS NOT NULL))
    );
    CREATE INDEX IX_TDTMScheduleOverrideHistory_CompanyDate
        ON dbo.TDTMScheduleOverrideHistory(CompanyID, WorkDate, EmployeeID);
END;
