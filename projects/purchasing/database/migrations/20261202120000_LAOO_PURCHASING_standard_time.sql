IF OBJECT_ID(N'dbo.TDAPPurchaseStandardTime', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDAPPurchaseStandardTime (
        CompanyID bigint NOT NULL CONSTRAINT PK_TDAPPurchaseStandardTime PRIMARY KEY,
        SettingsJson nvarchar(max) NOT NULL,
        UpdatedBy bigint NOT NULL,
        UpdatedAt datetime2 NOT NULL CONSTRAINT DF_PurchaseStandardTime_UpdatedAt DEFAULT SYSUTCDATETIME(),
        CONSTRAINT CK_PurchaseStandardTime_Json CHECK (ISJSON(SettingsJson) = 1)
    );
END;
