CREATE OR ALTER FUNCTION dbo.PurchasingQueueItems(@company bigint,@actor bigint,@request bigint)
RETURNS TABLE AS RETURN
SELECT d.DetailID, owner.UserID AS OwnerID,
 CAST(CASE WHEN member.Allowed=0 OR p.MenuCode IS NULL THEN 0
 WHEN owner.UserID IS NOT NULL THEN dbo.LaooMenuDataAccessAllowed(@company,@actor,owner.UserID,N'69003',N'EDIT')
 WHEN p.EditScope='SELF' THEN 1
 WHEN roles.IsManager=1 THEN p.EditManager
 WHEN roles.IsHead=1 THEN p.EditHead ELSE p.EditStaff END AS bit) AS CanEdit
FROM dbo.TDAPPurchaseRequest h
JOIN dbo.TDAPPurchaseRequestDetail d ON d.RequestID=h.RequestID
LEFT JOIN dbo.TDSTDocumentWork w ON w.CompanyID=h.CompanyID AND w.DocumentID=h.RequestID AND w.MenuCode='69002'
LEFT JOIN dbo.TDSTDocumentWorkHistory seed ON seed.CompanyID=h.CompanyID AND seed.DocumentID=h.RequestID AND seed.MenuCode='69002' AND seed.Revision=0
LEFT JOIN dbo.TDSTMenuDataAccessPolicy p ON p.CompanyID=h.CompanyID AND p.MenuCode='69003'
OUTER APPLY (SELECT j.value FROM OPENJSON(w.StateJson,'$.Tasks') j WHERE j.[key]=CONVERT(nvarchar(30),d.DetailID)) task
CROSS APPLY (SELECT COALESCE(task.value,w.StateJson) AS jsonState) s
CROSS APPLY (SELECT CASE WHEN seed.PolicyJson IS NULL THEN
 CASE WHEN EXISTS(SELECT 1 FROM dbo.TDSTCompanyNotificationPostApprovalEvent e WHERE e.CompanyID=h.CompanyID AND e.MenuCode='69002' AND e.EventCode='ASSIGN_RESPONSIBILITY') THEN 1 ELSE 0 END
 WHEN EXISTS(SELECT 1 FROM OPENJSON(seed.PolicyJson) WHERE value='ASSIGN_RESPONSIBILITY') THEN 1 ELSE 0 END AS explicitAssignment) policy
CROSS APPLY (SELECT CASE WHEN policy.explicitAssignment=1 AND NOT EXISTS(SELECT 1 FROM OPENJSON(s.jsonState,'$.Done') WHERE value='ASSIGN_RESPONSIBILITY') THEN NULL
 ELSE COALESCE(CONVERT(bigint,JSON_VALUE(s.jsonState,'$.ResponsibleUserId')),CASE WHEN policy.explicitAssignment=0 THEN h.ResponsibleUserID END) END AS UserID) owner
OUTER APPLY (SELECT MAX(CASE WHEN su.SupervisorType='DIVISION_MANAGER' AND su.OrgUnitID=e.DivisionOrgUnitID THEN 1 ELSE 0 END) IsManager,
 MAX(CASE WHEN su.SupervisorType='DEPARTMENT_HEAD' AND su.OrgUnitID=e.DepartmentOrgUnitID THEN 1 ELSE 0 END) IsHead
 FROM dbo.TDADUserEmployee ue JOIN dbo.TDADEmployee e ON ue.CompanyID=e.CompanyID AND ue.EmployeeID=e.EmployeeID AND e.IsActive=1
 JOIN dbo.TDADOrganizationSupervisor su ON su.CompanyID=e.CompanyID AND su.EmployeeID=e.EmployeeID AND su.IsActive=1
 WHERE ue.CompanyID=@company AND ue.UserID=@actor AND ue.IsActive=1) roles
CROSS APPLY (SELECT CASE WHEN EXISTS(
 SELECT 1 FROM dbo.TDAPPurchasePrimaryOrganization div
 JOIN dbo.TDADUserEmployee ue ON ue.CompanyID=div.CompanyID AND ue.UserID=@actor AND ue.IsActive=1
 JOIN dbo.TDADEmployee e ON e.CompanyID=ue.CompanyID AND e.EmployeeID=ue.EmployeeID AND e.IsActive=1
 WHERE div.CompanyID=h.CompanyID AND div.UnitType='DIV' AND div.OrgUnitID=e.DivisionOrgUnitID
 AND (NOT EXISTS(SELECT 1 FROM dbo.TDAPPurchasePrimaryOrganization dep WHERE dep.CompanyID=h.CompanyID AND dep.UnitType='DEP')
 OR EXISTS(SELECT 1 FROM dbo.TDAPPurchasePrimaryOrganization dep WHERE dep.CompanyID=h.CompanyID AND dep.UnitType='DEP' AND dep.OrgUnitID=e.DepartmentOrgUnitID))
) THEN 1 ELSE 0 END AS Allowed) member
WHERE h.CompanyID=@company AND h.RequestID=@request AND h.StatusCode='APPROVED'
AND (owner.UserID IS NULL OR (member.Allowed=1 AND p.MenuCode IS NOT NULL AND dbo.LaooMenuDataAccessAllowed(@company,@actor,owner.UserID,'69003','VIEW')=1));
GO
UPDATE dbo.TDADMainMenu SET AllowDataAccessSettings=1 WHERE MenuCode='69003' AND AllowDataAccessSettings=0;
