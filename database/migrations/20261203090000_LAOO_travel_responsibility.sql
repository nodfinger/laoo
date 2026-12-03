SET NOCOUNT ON;
SET XACT_ABORT ON;
IF OBJECT_ID(N'dbo.TDSTTravelResponsibility', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTTravelResponsibility (
        CompanyID bigint NOT NULL,
        RequesterDivisionID bigint NOT NULL,
        ResponsibleDivisionID bigint NOT NULL,
        UpdatedBy bigint NOT NULL,
        UpdatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_TravelResponsibility PRIMARY KEY (CompanyID, RequesterDivisionID)
    );
END;
IF OBJECT_ID(N'dbo.TDSTTravelResponsibilityDepartment', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTTravelResponsibilityDepartment (
        CompanyID bigint NOT NULL,
        RequesterDivisionID bigint NOT NULL,
        DepartmentID bigint NOT NULL,
        CONSTRAINT PK_TravelResponsibilityDepartment PRIMARY KEY (CompanyID, RequesterDivisionID, DepartmentID),
        CONSTRAINT FK_TravelResponsibilityDepartment_Parent FOREIGN KEY (CompanyID, RequesterDivisionID)
            REFERENCES dbo.TDSTTravelResponsibility (CompanyID, RequesterDivisionID) ON DELETE CASCADE
    );
END;
