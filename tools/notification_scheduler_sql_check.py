from pathlib import Path

source = Path('laoo_api/Services/NotificationOutboxWorker.cs').read_text(encoding='utf-8')
controller = Path('laoo_api/Controllers/NotificationController.cs').read_text(encoding='utf-8')
task_eligible = controller.split('private const string PersonalTaskEligible = """', 1)[1].split('""";', 1)[0]
section = source.split('private async Task EnqueueDueTasks', 1)[1]
sql = section.split('new SqlCommand("""', 1)[1].split('"""', 1)[0]
escaped = sql.replace("'", "''")
delivery = source.split('private async Task<bool> DeliverOne', 1)[1].split('await using var cmd = new SqlCommand("""', 1)[1].split('"""', 1)[0].replace("'", "''")
setup = r"""
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @company bigint, @user bigint, @person bigint;
SELECT TOP(1) @company=CompanyID,@user=UserID,@person=PersonID FROM dbo.TDADUser WHERE IsActive=1 AND PersonID IS NOT NULL ORDER BY UserID;
IF @user IS NULL THROW 55001,'No test user',1;
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationSettings WHERE CompanyID=@company)
 UPDATE dbo.TDSTCompanyNotificationSettings SET TimeZoneId=N'SE Asia Standard Time' WHERE CompanyID=@company;
ELSE INSERT dbo.TDSTCompanyNotificationSettings(CompanyID,TimeZoneId,UpdatedBy) VALUES(@company,N'SE Asia Standard Time',@user);
DECLARE @today date=CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'SE Asia Standard Time');
DECLARE @json nvarchar(max)=CONCAT(N'{"personal":[{"id":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","name":"test due","done":false,"dueDate":"',CONVERT(char(10),@today,23),N'"},{"id":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","name":"test next","done":false,"dueDate":"',CONVERT(char(10),DATEADD(day,1,@today),23),N'"}]}');
IF EXISTS(SELECT 1 FROM dbo.TDSTUserWorkspaceHome WHERE CompanyID=@company AND UserID=@user)
 UPDATE dbo.TDSTUserWorkspaceHome SET Settings=@json WHERE CompanyID=@company AND UserID=@user;
ELSE INSERT dbo.TDSTUserWorkspaceHome(CompanyID,UserID,Revision,Settings) VALUES(@company,@user,1,@json);
IF EXISTS(SELECT 1 FROM dbo.TDADPersonNotificationPreference WHERE CompanyID=@company AND PersonID=@person)
 UPDATE dbo.TDADPersonNotificationPreference SET NotifyInSystem=1 WHERE CompanyID=@company AND PersonID=@person;
ELSE INSERT dbo.TDADPersonNotificationPreference(CompanyID,PersonID,NotifyInSystem,CreateBy) VALUES(@company,@person,1,@user);
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationMenu WHERE CompanyID=@company AND MenuCode=N'HOME_TASKS')
 UPDATE dbo.TDSTCompanyNotificationMenu SET IsEnabled=1 WHERE CompanyID=@company AND MenuCode=N'HOME_TASKS';
ELSE INSERT dbo.TDSTCompanyNotificationMenu(CompanyID,MenuCode,IsEnabled,UpdatedBy) VALUES(@company,N'HOME_TASKS',1,@user);
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationEvent WHERE CompanyID=@company AND MenuCode=N'HOME_TASKS' AND EventCode=N'TASK_DUE')
 UPDATE dbo.TDSTCompanyNotificationEvent SET IsEnabled=1,ScheduledEnabled=1,ReminderDays=1,ReminderTime='00:00' WHERE CompanyID=@company AND MenuCode=N'HOME_TASKS' AND EventCode=N'TASK_DUE';
ELSE INSERT dbo.TDSTCompanyNotificationEvent(CompanyID,MenuCode,EventCode,IsEnabled,ScheduledEnabled,ReminderDays,ReminderTime,UpdatedBy) VALUES(@company,N'HOME_TASKS',N'TASK_DUE',1,1,1,'00:00',@user);
"""
check = r"""
IF (SELECT COUNT(*) FROM dbo.TDSTNotificationOutbox WHERE CompanyID=@company AND RecipientUserID=@user AND SourceType=N'PERSONAL_TASK_DUE' AND (IdempotencyKey LIKE N'task:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:%' OR IdempotencyKey LIKE N'task:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:%'))<>2
 THROW 55002,'Task reminders missing or duplicated',1;
UPDATE dbo.TDSTUserWorkspaceHome SET Settings=JSON_MODIFY(Settings,'$.personal[0].done',CAST(1 AS bit)) WHERE CompanyID=@company AND UserID=@user;
DECLARE @id bigint=(SELECT TOP(1) OutboxID FROM dbo.TDSTNotificationOutbox WHERE CompanyID=@company AND RecipientUserID=@user AND IdempotencyKey LIKE N'task:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:%' ORDER BY OutboxID DESC);
""" + "EXEC sp_executesql N'" + delivery + "',N'@id bigint',@id=@id;" + r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox WHERE OutboxID=@id AND StatusCode='CANCELLED') THROW 55003,'Completed task was not cancelled',1;
SET @id=(SELECT TOP(1) OutboxID FROM dbo.TDSTNotificationOutbox WHERE CompanyID=@company AND RecipientUserID=@user AND IdempotencyKey LIKE N'task:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:%' ORDER BY OutboxID DESC);
""" + "EXEC sp_executesql N'" + delivery + "',N'@id bigint',@id=@id;" + r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox O JOIN dbo.TDADNotification N ON N.NotificationID=O.NotificationID AND N.CompanyID=O.CompanyID AND N.RecipientUserID=O.RecipientUserID WHERE O.OutboxID=@id AND O.StatusCode='DELIVERED') THROW 55004,'Task notification not delivered',1;
"""+"IF NOT EXISTS(SELECT 1 FROM dbo.TDADNotification N JOIN dbo.TDSTNotificationOutbox O ON O.NotificationID=N.NotificationID WHERE O.OutboxID=@id AND "+task_eligible+") THROW 55008,'Active task notification not visible',1;\n"+r"""
UPDATE dbo.TDSTUserWorkspaceHome SET Settings=JSON_MODIFY(Settings,'$.personal[1].done',CAST(1 AS bit)) WHERE CompanyID=@company AND UserID=@user;
"""+"IF EXISTS(SELECT 1 FROM dbo.TDADNotification N JOIN dbo.TDSTNotificationOutbox O ON O.NotificationID=N.NotificationID WHERE O.OutboxID=@id AND "+task_eligible+") THROW 55009,'Completed task notification remained visible',1;\n"+r"""
DECLARE @hawaii date=CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'Hawaiian Standard Time');
DECLARE @line date=CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'Line Islands Standard Time');
IF @hawaii=@line THROW 55005,'Expected different calendar days for time zones',1;
UPDATE dbo.TDSTCompanyNotificationSettings SET TimeZoneId=N'Hawaiian Standard Time' WHERE CompanyID=@company;
UPDATE dbo.TDSTUserWorkspaceHome SET Settings=CONCAT(N'{"personal":[{"id":"cccccccccccccccccccccccccccccccc","name":"zone test","done":false,"dueDate":"',CONVERT(char(10),@hawaii,23),N'"}]}') WHERE CompanyID=@company AND UserID=@user;
""" + "EXEC sp_executesql N'" + escaped + "';" + r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox WHERE CompanyID=@company AND RecipientUserID=@user AND IdempotencyKey=CONCAT(N'task:cccccccccccccccccccccccccccccccc:',CONVERT(char(10),@hawaii,23),N':',CONVERT(char(10),@hawaii,23),N':',@user)) THROW 55006,'Hawaii time zone reminder missing',1;
UPDATE dbo.TDSTCompanyNotificationSettings SET TimeZoneId=N'Line Islands Standard Time' WHERE CompanyID=@company;
UPDATE dbo.TDSTUserWorkspaceHome SET Settings=CONCAT(N'{"personal":[{"id":"dddddddddddddddddddddddddddddddd","name":"zone test","done":false,"dueDate":"',CONVERT(char(10),@line,23),N'"}]}') WHERE CompanyID=@company AND UserID=@user;
""" + "EXEC sp_executesql N'" + escaped + "';" + r"""
IF NOT EXISTS(SELECT 1 FROM dbo.TDSTNotificationOutbox WHERE CompanyID=@company AND RecipientUserID=@user AND IdempotencyKey=CONCAT(N'task:dddddddddddddddddddddddddddddddd:',CONVERT(char(10),@line,23),N':',CONVERT(char(10),@line,23),N':',@user)) THROW 55007,'Line Islands time zone reminder missing',1;
ROLLBACK;
PRINT 'Task reminder scheduling, deduplication, cancellation, delivery and company time zones passed.';
"""
Path('tmp_notification_scheduler_check.sql').write_text(
    setup + "\nEXEC sp_executesql N'" + escaped + "';\nEXEC sp_executesql N'" + escaped + "';\n" + check,
    encoding='utf-8')
