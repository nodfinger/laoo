IF OBJECT_ID(N'dbo.TDAPPurchasePrimaryOrganization', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDAPPurchasePrimaryOrganization (
        CompanyID bigint NOT NULL,
        OrgUnitID bigint NOT NULL,
        UnitType varchar(3) NOT NULL,
        UpdatedBy bigint NOT NULL,
        UpdatedAt datetime2 NOT NULL CONSTRAINT DF_PurchasePrimaryOrganization_UpdatedAt DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_PurchasePrimaryOrganization PRIMARY KEY (CompanyID, OrgUnitID),
        CONSTRAINT CK_PurchasePrimaryOrganization_Type CHECK (UnitType IN ('DIV','DEP'))
    );
    CREATE UNIQUE INDEX UX_PurchasePrimaryOrganization_Division
        ON dbo.TDAPPurchasePrimaryOrganization(CompanyID) WHERE UnitType='DIV';
END;
