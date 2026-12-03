SET NOCOUNT ON;
SET XACT_ABORT ON;
IF OBJECT_ID(N'dbo.TDSTLegalResponsibility', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTLegalResponsibility (
        CompanyID bigint NOT NULL,
        RequesterDivisionID bigint NOT NULL,
        ResponsibleDivisionID bigint NOT NULL,
        UpdatedBy bigint NOT NULL,
        UpdatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_LegalResponsibility PRIMARY KEY (CompanyID, RequesterDivisionID)
    );
END;
IF OBJECT_ID(N'dbo.TDSTLegalResponsibilityDepartment', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTLegalResponsibilityDepartment (
        CompanyID bigint NOT NULL,
        RequesterDivisionID bigint NOT NULL,
        DepartmentID bigint NOT NULL,
        CONSTRAINT PK_LegalResponsibilityDepartment PRIMARY KEY (CompanyID, RequesterDivisionID, DepartmentID),
        CONSTRAINT FK_LegalResponsibilityDepartment_Parent FOREIGN KEY (CompanyID, RequesterDivisionID)
            REFERENCES dbo.TDSTLegalResponsibility (CompanyID, RequesterDivisionID) ON DELETE CASCADE
    );
END;
