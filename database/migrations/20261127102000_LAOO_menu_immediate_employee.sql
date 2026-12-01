-- Immediate-approval rights are scoped to a company and a menu, not a pattern.
IF OBJECT_ID(N'dbo.TDSTMenuImmediateApprovalEmployee', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTMenuImmediateApprovalEmployee (
        CompanyID bigint NOT NULL,
        MenuCode nvarchar(50) NOT NULL,
        EmployeeID bigint NOT NULL,
        UpdateBy bigint NOT NULL,
        UpdateDate datetime2 NOT NULL CONSTRAINT DF_MenuImmediateEmployee_UpdateDate DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_MenuImmediateApprovalEmployee PRIMARY KEY (CompanyID, MenuCode, EmployeeID)
    );
END;
