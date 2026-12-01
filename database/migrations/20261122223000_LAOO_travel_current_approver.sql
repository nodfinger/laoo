CREATE OR ALTER VIEW dbo.VTravelCurrentApprover AS
SELECT C.CompanyID,C.Id AS ClaimID,Step.StepNo,Step.PositionCode,Step.ApproverEmployeeID
FROM dbo.TDSTTravelClaim C
CROSS APPLY (
 SELECT legacy.StepNo,CAST(NULL AS nvarchar(20)) AS PositionCode,legacy.ApproverEmployeeID
 FROM (SELECT TOP(1) S.StepNo,S.ApproverEmployeeID FROM dbo.TDSTTravelApprovalStep S
   WHERE S.CompanyID=C.CompanyID AND S.ClaimID=C.Id AND S.Decision IS NULL ORDER BY S.StepNo) legacy
 WHERE NOT EXISTS(SELECT 1 FROM dbo.TDSTTravelApprovalStage ST WHERE ST.CompanyID=C.CompanyID AND ST.ClaimID=C.Id)
 UNION ALL
 SELECT candidate.StepNo,candidate.PositionCode,candidate.EmployeeID
 FROM dbo.TDSTTravelApprovalStageCandidate candidate
 JOIN dbo.TDSTTravelApprovalStagePosition pos
   ON pos.CompanyID=candidate.CompanyID AND pos.ClaimID=candidate.ClaimID AND pos.StepNo=candidate.StepNo AND pos.PositionCode=candidate.PositionCode
 WHERE candidate.CompanyID=C.CompanyID AND candidate.ClaimID=C.Id AND pos.Decision IS NULL
   AND candidate.StepNo=(
     SELECT TOP(1) stage.StepNo FROM dbo.TDSTTravelApprovalStage stage
     WHERE stage.CompanyID=C.CompanyID AND stage.ClaimID=C.Id
       AND ((stage.ApprovalCondition='ANY' AND NOT EXISTS(
         SELECT 1 FROM dbo.TDSTTravelApprovalStagePosition p
         WHERE p.CompanyID=stage.CompanyID AND p.ClaimID=stage.ClaimID AND p.StepNo=stage.StepNo AND p.Decision='APPROVED'))
        OR (stage.ApprovalCondition='ALL' AND EXISTS(
         SELECT 1 FROM dbo.TDSTTravelApprovalStagePosition p
         WHERE p.CompanyID=stage.CompanyID AND p.ClaimID=stage.ClaimID AND p.StepNo=stage.StepNo AND p.Decision IS NULL)))
     ORDER BY stage.StepNo)
) Step;
