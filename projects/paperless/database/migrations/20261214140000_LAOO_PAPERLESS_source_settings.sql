CREATE TABLE dbo.TDPLSourceSetting (
 CompanyID bigint NOT NULL,
 Dataset varchar(40) NOT NULL,
 UpdatedBy bigint NOT NULL,
 UpdatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 PRIMARY KEY (CompanyID, Dataset)
);
