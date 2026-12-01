IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'49003' AND IsActive=1)
    THROW 53041, 'Knowledge management menu not found', 1;
UPDATE dbo.TDADMenuGroup SET ShowPermissionPoint=1 WHERE MenuGroupCode=(SELECT MenuGroupCode FROM dbo.TDADMainMenu WHERE MenuCode=N'49003') AND ISNULL(ShowPermissionPoint,0)<>1;
UPDATE dbo.TDADMainMenu SET ShowPermissionPoint=1 WHERE MenuCode=N'49003' AND ISNULL(ShowPermissionPoint,0)<>1;
IF NOT EXISTS (SELECT 1 FROM dbo.TDADUserPermissionPointName WHERE MenuCode=N'49003' AND PermissionPointCode=N'REVIEW_KNOWLEDGE')
    INSERT dbo.TDADUserPermissionPointName(MenuCode,PermissionPointCode,PermissionPointName,PermissionPointDescription,SortOrder,IsActive)
    SELECT N'49003',N'REVIEW_KNOWLEDGE',N'การตรวจทาน',N'กำหนดพนักงานที่มีสิทธิ์ตรวจทานองค์ความรู้',ISNULL(MAX(SortOrder),0)+1,1 FROM dbo.TDADUserPermissionPointName WHERE MenuCode=N'49003';
