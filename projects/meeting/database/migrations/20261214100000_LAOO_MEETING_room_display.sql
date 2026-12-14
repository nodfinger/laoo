SET NOCOUNT ON;
SET XACT_ABORT ON;
IF COL_LENGTH(N'dbo.TDSTCompanySetupSystemMeeting', N'DisplayShowSubject') IS NULL
    ALTER TABLE dbo.TDSTCompanySetupSystemMeeting ADD DisplayShowSubject bit NOT NULL CONSTRAINT DF_MeetingDisplaySubject DEFAULT(0);
IF COL_LENGTH(N'dbo.TDSTCompanySetupSystemMeeting', N'DisplayShowRequester') IS NULL
    ALTER TABLE dbo.TDSTCompanySetupSystemMeeting ADD DisplayShowRequester bit NOT NULL CONSTRAINT DF_MeetingDisplayRequester DEFAULT(0);
IF COL_LENGTH(N'dbo.TDSTCompanySetupSystemMeeting', N'DisplayLayout') IS NULL
    ALTER TABLE dbo.TDSTCompanySetupSystemMeeting ADD DisplayLayout varchar(10) NOT NULL CONSTRAINT DF_MeetingDisplayLayout DEFAULT('light');
DECLARE @project bigint=(SELECT ProjectID FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_MEETING');
IF @project IS NULL THROW 51000, N'Meeting project not found', 1;
IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'22007')
    INSERT dbo.TDADMainMenu(MenuCode,MenuGroupCode,MenuName,ScreenType,RouteName,RoutePath,FeatureCode,IconName,SortOrder,IsVisible,IsFavoriteAllowed,IsActive,CreateDate,ShowPermissionPoint)
    VALUES(N'22007',N'22',N'สถานะห้องประชุม',3,N'meetingRoomDisplay',N'/company/meeting-room-display',NULL,N'meeting_room_outlined',70,1,1,1,SYSUTCDATETIME(),1);
IF NOT EXISTS (SELECT 1 FROM dbo.TDADProjectMenu WHERE ProjectID=@project AND MenuCode=N'22007')
    INSERT dbo.TDADProjectMenu(ProjectID,MenuCode,MenuGroupCode,SortOrder,IsActive,CreateDate)
    VALUES(@project,N'22007',N'22',70,1,SYSUTCDATETIME());
IF NOT EXISTS (SELECT 1 FROM dbo.TDADPermission WHERE ProjectID=@project AND ScreenCode=N'22007' AND ActionCode=N'VIEW')
    INSERT dbo.TDADPermission(ProjectID,ScreenCode,ScreenNameTH,ScreenNameEN,ActionCode,ActionNameTH,ActionNameEN,IsActive,CreatedDate)
    VALUES(@project,N'22007',N'สถานะห้องประชุม',N'meetingRoomDisplay',N'VIEW',N'ดู',N'View',1,SYSUTCDATETIME());
