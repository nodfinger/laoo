-- A restored date may have no underlying group schedule.
ALTER TABLE dbo.TDTMScheduleOverrideHistory DROP CONSTRAINT CK_TDTMScheduleOverrideHistory_NewValue;
ALTER TABLE dbo.TDTMScheduleOverrideHistory ALTER COLUMN NewIsDayOff bit NULL;
ALTER TABLE dbo.TDTMScheduleOverrideHistory ADD CONSTRAINT CK_TDTMScheduleOverrideHistory_NewValue CHECK
  ((NewShiftTemplateID IS NULL AND (NewIsDayOff IS NULL OR NewIsDayOff=1))
   OR (NewShiftTemplateID IS NOT NULL AND NewIsDayOff IS NOT NULL AND NewIsDayOff=0));
