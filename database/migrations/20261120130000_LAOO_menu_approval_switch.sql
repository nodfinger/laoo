IF OBJECT_ID(N'dbo.TDSTMenuApprovalSwitch', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTMenuApprovalSwitch (
        CompanyID bigint NOT NULL,
        MenuCode nvarchar(20) NOT NULL,
        IsEnabled bit NOT NULL,
        UpdateBy bigint NOT NULL,
        UpdateDate datetime2 NOT NULL CONSTRAINT DF_MenuApprovalSwitch_UpdateDate DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_MenuApprovalSwitch PRIMARY KEY (CompanyID, MenuCode)
    );
END;
