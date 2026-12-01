IF COL_LENGTH('dbo.TDAPPurchaseRequestDetail', 'Vendor1Name') IS NULL
    ALTER TABLE dbo.TDAPPurchaseRequestDetail ADD Vendor1Name nvarchar(200) NULL;
IF COL_LENGTH('dbo.TDAPPurchaseRequestDetail', 'Vendor1CreditDays') IS NULL
    ALTER TABLE dbo.TDAPPurchaseRequestDetail ADD Vendor1CreditDays int NULL;
IF COL_LENGTH('dbo.TDAPPurchaseRequestDetail', 'Vendor1Remark') IS NULL
    ALTER TABLE dbo.TDAPPurchaseRequestDetail ADD Vendor1Remark nvarchar(500) NULL;
IF COL_LENGTH('dbo.TDAPPurchaseRequestDetail', 'Vendor2Name') IS NULL
    ALTER TABLE dbo.TDAPPurchaseRequestDetail ADD Vendor2Name nvarchar(200) NULL;
IF COL_LENGTH('dbo.TDAPPurchaseRequestDetail', 'Vendor2CreditDays') IS NULL
    ALTER TABLE dbo.TDAPPurchaseRequestDetail ADD Vendor2CreditDays int NULL;
IF COL_LENGTH('dbo.TDAPPurchaseRequestDetail', 'Vendor2Remark') IS NULL
    ALTER TABLE dbo.TDAPPurchaseRequestDetail ADD Vendor2Remark nvarchar(500) NULL;
