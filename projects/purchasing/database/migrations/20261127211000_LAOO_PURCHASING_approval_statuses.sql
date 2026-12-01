SET XACT_ABORT ON;
IF OBJECT_ID(N'dbo.TDAPPurchaseRequest',N'U') IS NULL THROW 54530, N'Purchase request table is missing.',1;
IF EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.TDAPPurchaseRequest') AND name=N'CK_TDAPPurchaseRequest_Status_Feature')
 ALTER TABLE dbo.TDAPPurchaseRequest DROP CONSTRAINT CK_TDAPPurchaseRequest_Status_Feature;
ALTER TABLE dbo.TDAPPurchaseRequest WITH CHECK ADD CONSTRAINT CK_TDAPPurchaseRequest_Status_Feature
 CHECK (StatusCode IN (N'DRAFT',N'SUBMITTED',N'IN_PROGRESS',N'COMPLETED',N'CANCELLED',N'APPROVED',N'REJECTED',N'RETURNED',N'HOLD'));
