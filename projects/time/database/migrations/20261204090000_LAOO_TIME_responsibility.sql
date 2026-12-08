SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.TDTMResponsibility', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDTMResponsibility (
        CompanyID bigint NOT NULL,
        RequesterDivisionID bigint NOT NULL,
        ResponsibleDivisionID bigint NOT NULL,
        UpdatedBy bigint NOT NULL,
        UpdatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_TDTMResponsibility PRIMARY KEY (CompanyID, RequesterDivisionID)
    );
END;

IF OBJECT_ID(N'dbo.TDTMResponsibilityDepartment', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDTMResponsibilityDepartment (
        CompanyID bigint NOT NULL,
        RequesterDivisionID bigint NOT NULL,
        DepartmentID bigint NOT NULL,
        CONSTRAINT PK_TDTMResponsibilityDepartment PRIMARY KEY (CompanyID, RequesterDivisionID, DepartmentID),
        CONSTRAINT FK_TDTMResponsibilityDepartment_Parent FOREIGN KEY (CompanyID, RequesterDivisionID)
            REFERENCES dbo.TDTMResponsibility (CompanyID, RequesterDivisionID) ON DELETE CASCADE
    );
END;
