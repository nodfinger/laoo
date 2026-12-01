IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'10001' AND IsActive=1)
    THROW 53041, 'Employee menu not found', 1;
UPDATE dbo.TDADMenuGroup SET ShowPermissionPoint=1 WHERE MenuGroupCode=N'10' AND ISNULL(ShowPermissionPoint,0)<>1;
UPDATE dbo.TDADMainMenu SET ShowPermissionPoint=1 WHERE MenuCode=N'10001' AND ISNULL(ShowPermissionPoint,0)<>1;
IF NOT EXISTS (SELECT 1 FROM dbo.TDADUserPermissionPointName WHERE MenuCode=N'10001' AND PermissionPointCode=N'CHECK_EMPLOYEE_BIRTHDAY')
    INSERT dbo.TDADUserPermissionPointName(MenuCode,PermissionPointCode,PermissionPointName,PermissionPointDescription,SortOrder,IsActive)
    SELECT N'10001',N'CHECK_EMPLOYEE_BIRTHDAY',N'ตรวจสอบวันเกิด',N'อนุญาตให้ค้นหาพนักงานตามเดือนเกิด',ISNULL(MAX(SortOrder),0)+1,1 FROM dbo.TDADUserPermissionPointName WHERE MenuCode=N'10001';
