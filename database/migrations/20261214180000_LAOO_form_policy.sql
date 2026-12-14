IF OBJECT_ID('dbo.TDSTFormPolicy','U') IS NULL
CREATE TABLE dbo.TDSTFormPolicy(
 CompanyID bigint NOT NULL, MenuCode nvarchar(20) NOT NULL,
 FormID bigint NOT NULL, PolicyKind varchar(12) NOT NULL,
 PolicyJson nvarchar(max) NOT NULL CHECK(ISJSON(PolicyJson)=1),
 UpdateBy bigint NOT NULL, UpdateDate datetime2 NOT NULL,
 PRIMARY KEY(CompanyID,MenuCode,FormID,PolicyKind),
 CHECK(PolicyKind IN ('access','approval'))
);
