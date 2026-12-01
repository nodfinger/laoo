IF COL_LENGTH(N'dbo.TDTMAttendanceSessionRule', N'SessionTypeCode') IS NULL
BEGIN
    ALTER TABLE dbo.TDTMAttendanceSessionRule ADD SessionTypeCode varchar(20) NOT NULL
        CONSTRAINT DF_TDTMAttendanceSessionRule_SessionTypeCode DEFAULT ('WORK')
        CONSTRAINT CK_TDTMAttendanceSessionRule_SessionTypeCode CHECK (SessionTypeCode IN ('WORK', 'BREAK', 'OT'));
END;