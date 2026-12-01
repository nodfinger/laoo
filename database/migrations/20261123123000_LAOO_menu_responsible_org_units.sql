IF OBJECT_ID(N'dbo.TDSTMenuResponsibleOrgUnit', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTMenuResponsibleOrgUnit
    (
        ResponsibleOrgUnitID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        CompanyID bigint NOT NULL,
        MenuCode nvarchar(20) NOT NULL,
        DivisionID bigint NOT NULL,
        DepartmentID bigint NULL,
        CreateBy bigint NOT NULL,
        CreateDate datetime2 NOT NULL DEFAULT SYSUTCDATETIME()
    );
    CREATE UNIQUE INDEX UX_MenuResponsible_Division
        ON dbo.TDSTMenuResponsibleOrgUnit(CompanyID, MenuCode, DivisionID)
        WHERE DepartmentID IS NULL;
    CREATE UNIQUE INDEX UX_MenuResponsible_Department
        ON dbo.TDSTMenuResponsibleOrgUnit(CompanyID, MenuCode, DivisionID, DepartmentID)
        WHERE DepartmentID IS NOT NULL;
END;
