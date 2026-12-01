-- Remove only the KM review sub-permission and its assignments; the permission tables are shared.
DELETE FROM dbo.TDADUserPermissionPoint
WHERE MenuCode = N'49003' AND PermissionPointCode = N'REVIEW_KNOWLEDGE';

DELETE FROM dbo.TDADUserPermissionPointName
WHERE MenuCode = N'49003' AND PermissionPointCode = N'REVIEW_KNOWLEDGE';

UPDATE dbo.TDADMainMenu SET ShowPermissionPoint = 0
WHERE MenuCode = N'49003'
  AND NOT EXISTS (SELECT 1 FROM dbo.TDADUserPermissionPointName WHERE MenuCode = N'49003' AND IsActive = 1);

UPDATE g SET ShowPermissionPoint = 0
FROM dbo.TDADMenuGroup g
WHERE g.MenuGroupCode = (SELECT MenuGroupCode FROM dbo.TDADMainMenu WHERE MenuCode = N'49003')
  AND NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu m WHERE m.MenuGroupCode = g.MenuGroupCode AND ISNULL(m.ShowPermissionPoint, 0) = 1);
