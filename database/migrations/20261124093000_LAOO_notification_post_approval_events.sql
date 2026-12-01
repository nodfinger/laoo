/* Persist the ordered post-approval notification events selected per company/menu. */
IF OBJECT_ID(N'dbo.TDSTCompanyNotificationPostApprovalEvent', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTCompanyNotificationPostApprovalEvent
    (
        CompanyID bigint NOT NULL,
        MenuCode nvarchar(50) NOT NULL,
        EventCode nvarchar(50) NOT NULL,
        SortOrder int NOT NULL,
        UpdatedBy bigint NULL,
        UpdatedAt datetime2(3) NOT NULL CONSTRAINT DF_TDSTCompanyNotificationPostApprovalEvent_UpdatedAt DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_TDSTCompanyNotificationPostApprovalEvent PRIMARY KEY (CompanyID, MenuCode, EventCode)
    );
    CREATE INDEX IX_TDSTCompanyNotificationPostApprovalEvent_Order
        ON dbo.TDSTCompanyNotificationPostApprovalEvent(CompanyID, MenuCode, SortOrder);
END;
