from pathlib import Path

source = Path('laoo_api/Controllers/NotificationController.cs').read_text(encoding='utf-8')
query = source.split('private async Task<bool> ApprovalHomeDisplayEnabled', 1)[1].split('new SqlCommand("', 1)[1].split('",c)', 1)[0].replace("'", "''")
call = "INSERT #result EXEC sp_executesql N'" + query + "',N'@company bigint',@company;\n"
setup = r'''
SET XACT_ABORT ON;
DECLARE @company bigint=-9223372036854775807,@user bigint;
CREATE TABLE #result(enabled bit NOT NULL);
''' + call + r'''
IF EXISTS(SELECT 1 FROM #result WHERE enabled<>0) THROW 55701,'Missing switch must hide approval cards',1;
BEGIN TRANSACTION;
SELECT TOP(1) @company=CompanyID,@user=UserID FROM dbo.TDADUser WHERE IsActive=1 AND CompanyID IS NOT NULL ORDER BY UserID;
IF @user IS NULL THROW 55702,'No company user for test',1;
IF EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationMenu WHERE CompanyID=@company AND MenuCode=N'66001')
 UPDATE dbo.TDSTCompanyNotificationMenu SET IsEnabled=0 WHERE CompanyID=@company AND MenuCode=N'66001';
ELSE INSERT dbo.TDSTCompanyNotificationMenu(CompanyID,MenuCode,IsEnabled,UpdatedBy) VALUES(@company,N'66001',0,@user);
DELETE FROM #result;
''' + call + r'''
IF EXISTS(SELECT 1 FROM #result WHERE enabled<>0) THROW 55703,'Disabled switch must hide approval cards',1;
UPDATE dbo.TDSTCompanyNotificationMenu SET IsEnabled=1 WHERE CompanyID=@company AND MenuCode=N'66001';
DELETE FROM #result;
''' + call + r'''
IF NOT EXISTS(SELECT 1 FROM #result WHERE enabled=1) THROW 55704,'Enabled switch must show approval cards',1;
ROLLBACK;
PRINT 'Approval home switch tests passed; settings rolled back.';
'''
Path('tmp_approval_home_visibility_check.sql').write_text(setup, encoding='utf-8')
