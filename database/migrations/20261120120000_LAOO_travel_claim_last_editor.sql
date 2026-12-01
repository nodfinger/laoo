IF COL_LENGTH('dbo.TDSTTravelClaim', 'UpdatedBy') IS NULL
    ALTER TABLE dbo.TDSTTravelClaim ADD UpdatedBy bigint NULL;
