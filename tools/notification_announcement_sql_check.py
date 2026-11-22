from pathlib import Path

source = Path('laoo_api/Controllers/NotificationController.cs').read_text(encoding='utf-8')
eligible = source.split('private const string AnnouncementEligible = """', 1)[1].split('""";', 1)[0]
sync = source.split('private async Task SyncAnnouncements', 1)[1]
join = '""" + " " + AnnouncementEligible + " " + """'
prefix = sync.split('var sql = """', 1)[1].split(join, 1)[0]
suffix = sync.split(join, 1)[1].split('""";', 1)[0]
# C# raw string literals omit their first and last structural newlines.
sql = (prefix.strip('\n') + ' ' + eligible.strip('\n') + ' ' + suffix.strip('\n')).replace("'", "''")
setup = r"""
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @company bigint,@user bigint,@person bigint;
SELECT TOP(1) @company=C.CompanyID,@user=U.UserID,@person=U.PersonID
FROM dbo.TDINContent C JOIN dbo.TDADUser U ON U.CompanyID=C.CompanyID AND U.IsActive=1 AND U.PersonID IS NOT NULL
WHERE C.ContentTypeCode=N'ANNOUNCEMENT' AND C.IsActive=1 AND C.IsDisplayed=1 AND C.StatusCode=N'PUBLISHED'
 AND C.PublishAt<=SYSUTCDATETIME() AND (C.ExpireAt IS NULL OR C.ExpireAt>SYSUTCDATETIME()) ORDER BY C.ContentID DESC;
IF @user IS NULL THROW 55011,'No active announcement and user available for test',1;
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationMenu WHERE CompanyID=@company AND MenuCode=N'43004')
 UPDATE dbo.TDSTCompanyNotificationMenu SET IsEnabled=1 WHERE CompanyID=@company AND MenuCode=N'43004';
ELSE INSERT dbo.TDSTCompanyNotificationMenu(CompanyID,MenuCode,IsEnabled,UpdatedBy) VALUES(@company,N'43004',1,@user);
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationEvent WHERE CompanyID=@company AND MenuCode=N'43004' AND EventCode=N'ANNOUNCEMENT_PUBLISHED')
 UPDATE dbo.TDSTCompanyNotificationEvent SET IsEnabled=1,RealtimeEnabled=1 WHERE CompanyID=@company AND MenuCode=N'43004' AND EventCode=N'ANNOUNCEMENT_PUBLISHED';
ELSE INSERT dbo.TDSTCompanyNotificationEvent(CompanyID,MenuCode,EventCode,IsEnabled,RealtimeEnabled,UpdatedBy) VALUES(@company,N'43004',N'ANNOUNCEMENT_PUBLISHED',1,1,@user);
"""
execute = "\nEXEC sp_executesql N'" + sql + "',N'@company bigint,@user bigint,@person bigint',@company,@user,@person;\n"
check = r"""
IF EXISTS(SELECT 1 FROM dbo.TDADNotification WHERE CompanyID=@company AND RecipientUserID=@user AND SourceType=N'INTRANET_ANNOUNCEMENT' GROUP BY IdempotencyKey HAVING COUNT(*)>1)
 THROW 55012,'Announcement duplicated',1;
""" + "DECLARE @content bigint=(SELECT TOP(1) N.SourceID FROM dbo.TDADNotification N WHERE N.CompanyID=@company AND N.RecipientUserID=@user AND N.SourceType=N'INTRANET_ANNOUNCEMENT' AND " + eligible + " ORDER BY N.NotificationID DESC);\n" + r"""
IF @content IS NULL THROW 55013,'No announcement created for test',1;
UPDATE dbo.TDINContent SET IsDisplayed=0 WHERE CompanyID=@company AND ContentID=@content;
""" + "IF EXISTS(SELECT 1 FROM dbo.TDADNotification N WHERE N.CompanyID=@company AND N.RecipientUserID=@user AND N.SourceID=@content AND N.SourceType=N'INTRANET_ANNOUNCEMENT' AND " + eligible + ") THROW 55014,'Hidden announcement was still eligible',1;\n" + r"""
UPDATE dbo.TDINContent SET IsDisplayed=1 WHERE CompanyID=@company AND ContentID=@content;
UPDATE dbo.TDINContent SET TargetMode=N'EMPLOYEE' WHERE CompanyID=@company AND ContentID=@content;
DELETE T FROM dbo.TDINContentTargetEmployee T JOIN dbo.TDADUserEmployee UE ON UE.CompanyID=T.CompanyID AND UE.EmployeeID=T.EmployeeID AND UE.UserID=@user AND UE.IsActive=1 WHERE T.CompanyID=@company AND T.ContentID=@content;
""" + "IF EXISTS(SELECT 1 FROM dbo.TDADNotification N WHERE N.CompanyID=@company AND N.RecipientUserID=@user AND N.SourceID=@content AND N.SourceType=N'INTRANET_ANNOUNCEMENT' AND " + eligible + ") THROW 55016,'Announcement leaked to non-target user',1;\n" + r"""
UPDATE dbo.TDINContent SET TargetMode=N'ALL' WHERE CompanyID=@company AND ContentID=@content;
UPDATE dbo.TDSTCompanyNotificationMenu SET IsEnabled=0 WHERE CompanyID=@company AND MenuCode=N'43004';
""" + "IF EXISTS(SELECT 1 FROM dbo.TDADNotification N WHERE N.CompanyID=@company AND N.RecipientUserID=@user AND N.SourceID=@content AND N.SourceType=N'INTRANET_ANNOUNCEMENT' AND " + eligible + ") THROW 55015,'Disabled menu was still eligible',1;\n" + r"""
ROLLBACK;
PRINT 'Announcement deduplication, targeting, hidden content and menu switch passed; test data rolled back.';
"""
Path('tmp_notification_announcement_check.sql').write_text(setup + execute + execute + check, encoding='utf-8')
