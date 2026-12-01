from pathlib import Path

source = Path('laoo_api/Controllers/NotificationController.cs').read_text(encoding='utf-8')
query = source.split('private async Task<bool> AnnouncementDisplayEnabled', 1)[1].split('new SqlCommand("""', 1)[1].split('""",c)', 1)[0]
escaped = query.replace("'", "''")
sql = """
SET XACT_ABORT ON;
DECLARE @company bigint=-9223372036854775807;
CREATE TABLE #result(enabled bit NOT NULL);
INSERT #result EXEC sp_executesql N'""" + escaped + """',N'@company bigint',@company;
IF EXISTS(SELECT 1 FROM #result WHERE enabled<>0) THROW 55601,'Missing setting must be off on the home page',1;
BEGIN TRANSACTION;
DECLARE @user bigint;
SELECT TOP(1) @company=CompanyID,@user=UserID FROM dbo.TDADUser WHERE IsActive=1 AND CompanyID IS NOT NULL ORDER BY UserID;
IF @user IS NULL THROW 55602,'No company user for test',1;
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationMenu WHERE CompanyID=@company AND MenuCode=N'43004')
 UPDATE dbo.TDSTCompanyNotificationMenu SET IsEnabled=1 WHERE CompanyID=@company AND MenuCode=N'43004';
ELSE INSERT dbo.TDSTCompanyNotificationMenu(CompanyID,MenuCode,IsEnabled,UpdatedBy) VALUES(@company,N'43004',1,@user);
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationEvent WHERE CompanyID=@company AND MenuCode=N'43004' AND EventCode=N'ANNOUNCEMENT_PUBLISHED')
 UPDATE dbo.TDSTCompanyNotificationEvent SET IsEnabled=1,RealtimeEnabled=1 WHERE CompanyID=@company AND MenuCode=N'43004' AND EventCode=N'ANNOUNCEMENT_PUBLISHED';
ELSE INSERT dbo.TDSTCompanyNotificationEvent(CompanyID,MenuCode,EventCode,IsEnabled,RealtimeEnabled,UpdatedBy) VALUES(@company,N'43004',N'ANNOUNCEMENT_PUBLISHED',1,1,@user);
DELETE FROM #result;
INSERT #result EXEC sp_executesql N'""" + escaped + """',N'@company bigint',@company;
IF NOT EXISTS(SELECT 1 FROM #result WHERE enabled=1) THROW 55603,'Enabled setting must show announcements',1;
UPDATE dbo.TDSTCompanyNotificationMenu SET IsEnabled=0 WHERE CompanyID=@company AND MenuCode=N'43004';
DELETE FROM #result;
INSERT #result EXEC sp_executesql N'""" + escaped + """',N'@company bigint',@company;
IF EXISTS(SELECT 1 FROM #result WHERE enabled<>0) THROW 55604,'Disabled menu must hide announcements',1;
ROLLBACK;
PRINT 'Notification home visibility tests passed; settings rolled back.';
"""
Path('tmp_notification_home_visibility_check.sql').write_text(sql, encoding='utf-8')
