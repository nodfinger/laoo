IF COL_LENGTH(N'dbo.TDADMeetingRoom', N'DisplayLayoutOverride') IS NULL
    ALTER TABLE dbo.TDADMeetingRoom ADD DisplayLayoutOverride varchar(10) NULL
        CONSTRAINT CK_MeetingRoom_DisplayLayoutOverride CHECK (DisplayLayoutOverride IN ('light','navy'));
