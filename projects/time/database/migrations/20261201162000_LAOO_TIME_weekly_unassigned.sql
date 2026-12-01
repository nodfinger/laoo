ALTER TABLE dbo.TDTMScheduleOverride DROP CONSTRAINT CK_TDTMScheduleOverride_Value;
ALTER TABLE dbo.TDTMScheduleOverride WITH CHECK ADD CONSTRAINT CK_TDTMScheduleOverride_Value CHECK (
    (IsDayOff=1 AND ShiftTemplateID IS NULL)
    OR (IsDayOff=0 AND ShiftTemplateID IS NOT NULL)
    OR (IsDayOff=0 AND ShiftTemplateID IS NULL AND ISNULL(IsWeeklyRoster,0)=1)
);