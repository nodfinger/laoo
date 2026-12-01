IF COL_LENGTH('dbo.TDSTTravelClaim','ApprovalStatus') IS NULL
 ALTER TABLE dbo.TDSTTravelClaim ADD ApprovalStatus varchar(32) NULL;
