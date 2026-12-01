IF OBJECT_ID(N'dbo.TDTMPeriodGroupShift',N'U') IS NULL
CREATE TABLE dbo.TDTMPeriodGroupShift(
 CompanyID bigint NOT NULL, WorkScheduleGroupID bigint NOT NULL REFERENCES dbo.TDTMWorkScheduleGroup(WorkScheduleGroupID),
 RotationPatternID bigint NOT NULL REFERENCES dbo.TDTMRotationPattern(RotationPatternID),
 PeriodStart date NOT NULL, PeriodEnd date NOT NULL,
 ShiftTemplateID bigint NOT NULL REFERENCES dbo.TDTMShiftTemplate(ShiftTemplateID),
 UpdateBy bigint NOT NULL, UpdateDate datetime2 NOT NULL DEFAULT SYSDATETIME(), RowVersion rowversion,
 CHECK(PeriodEnd>=PeriodStart),
 PRIMARY KEY(CompanyID,WorkScheduleGroupID,PeriodStart)
);
