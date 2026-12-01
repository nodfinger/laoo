IF COL_LENGTH('dbo.TDAPPurchaseRequestDetail', 'Vendor1Phone') IS NULL
    ALTER TABLE dbo.TDAPPurchaseRequestDetail ADD Vendor1Phone nvarchar(50) NULL;
IF COL_LENGTH('dbo.TDAPPurchaseRequestDetail', 'Vendor2Phone') IS NULL
    ALTER TABLE dbo.TDAPPurchaseRequestDetail ADD Vendor2Phone nvarchar(50) NULL;
