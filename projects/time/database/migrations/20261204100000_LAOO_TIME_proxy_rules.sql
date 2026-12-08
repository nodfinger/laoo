IF OBJECT_ID(N'dbo.TDTMProxyRule', N'U') IS NULL
CREATE TABLE dbo.TDTMProxyRule (
    CompanyID bigint NOT NULL,
    EffectiveFrom date NOT NULL,
    RuleCode varchar(24) NOT NULL,
    ApprovalMode tinyint NOT NULL CHECK (ApprovalMode IN (0,1,2)),
    CONSTRAINT PK_TDTMProxyRule PRIMARY KEY (CompanyID,RuleCode,EffectiveFrom)
);
