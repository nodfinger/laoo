SET XACT_ABORT ON;
IF COL_LENGTH(N'dbo.TDPLFormVersion', N'PublishedEmployeeID') IS NULL
    ALTER TABLE dbo.TDPLFormVersion ADD PublishedEmployeeID bigint NULL;