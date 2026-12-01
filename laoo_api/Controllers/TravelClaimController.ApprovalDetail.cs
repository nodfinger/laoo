using System.Data;
using Laoo.Shared.Contracts;
using LaooApi.Security;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

public sealed partial class TravelClaimController
{
    private async Task<bool> IsCurrentApprover(SqlConnection db, long id, CancellationToken token)
    {
        if (CompanyId<=0 || UserId<=0 || !await Allowed(db,"VIEW",token) ||
            !await CompanyApprovalAvailability.IsEnabledAsync(db,null,CompanyId,"66001",token,includeDisabledMenu:true)) return false;
        await using var q=new SqlCommand("SELECT COUNT_BIG(*) " + InboxFrom + " AND C.Id=@id",db);
        q.Parameters.AddWithValue("@company",CompanyId); q.Parameters.AddWithValue("@user",UserId); q.Parameters.AddWithValue("@id",id);
        return Convert.ToInt64(await q.ExecuteScalarAsync(token))>0;
    }

    private async Task<bool> CanViewApprovalDetail(SqlConnection db, long id, CancellationToken token)
    {
        if (await IsCurrentApprover(db,id,token)) return true;
        if (CompanyId<=0 || UserId<=0 || !await Allowed(db,"VIEW",token)) return false;
        var documentOwner = await ClaimOwner(db, null, id, false, token);
        if (documentOwner is not null && await RowAllowed(db, null, documentOwner.Value, "VIEW", token)) return true;
        if (await CompanyProjectPermission.IsAllowedAsync(db,User,"67003","VIEW",token))
        {
            await using var approved = new SqlCommand("SELECT UserID FROM dbo.TDSTTravelClaim WHERE CompanyID=@company AND Id=@id AND ApprovalStatus='APPROVED'",db);
            approved.Parameters.AddWithValue("@company",CompanyId); approved.Parameters.AddWithValue("@id",id);
            var owner = await approved.ExecuteScalarAsync(token);
            if (owner is not null and not DBNull && await RowAllowed(db,null,Convert.ToInt64(owner),"VIEW",token)) return true;
        }
        await using var q=new SqlCommand("SELECT COUNT_BIG(*) FROM dbo.TDSTTravelClaim WHERE CompanyID=@company AND Id=@id AND UserID=@user AND ApprovalStatus IN ('PENDING','RETURNED','CANCELLED','HOLD')",db);
        q.Parameters.AddWithValue("@company",CompanyId); q.Parameters.AddWithValue("@user",UserId); q.Parameters.AddWithValue("@id",id);
        return Convert.ToInt64(await q.ExecuteScalarAsync(token))>0;
    }

    [HttpGet("{id:long}/approval-detail")]
    public async Task<IActionResult> ApprovalDetail(long id,CancellationToken token)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,token);
        if (!await CanViewApprovalDetail(db,id,token)) return Forbid();
        await using var q=new SqlCommand("""
SELECT C.ClaimNo,C.ClaimDate,C.Origin,C.Destination,C.Purpose,C.WorkPlace,C.MapUrl,C.DistanceKm,C.StartDate,C.EndDate,C.StartTime,C.EndTime,COALESCE((SELECT TOP(1) M.Name FROM dbo.TDSTMaster M WHERE M.OwnerType=N'C' AND ISNULL(M.OwnerPartnerID,0)=0 AND M.OwnerCompanyID=C.CompanyID AND M.MasterGroupCode=N'009' AND M.MasterCode=C.VehicleTypeCode),C.VehicleTypeCode),C.VehicleRegistration,C.Nights,C.Toll,C.Parking,C.PublicTransport,C.FuelAmount,C.LodgingAmount,C.TotalAmount,C.CreatedAt,C.RatePerKm,C.FlatFare,C.LodgingRate,C.IsInterbranch
FROM dbo.TDSTTravelClaim C WHERE C.CompanyID=@company AND C.Id=@id;
SELECT Id,FileName,ContentType FROM dbo.TDSTTravelClaimAttachment WHERE CompanyID=@company AND ClaimID=@id ORDER BY Id;
SELECT H.EventCode,H.EventAt,H.StepNo,H.Reason,COALESCE(E.FullName,U.Username,N'')
FROM dbo.TDSTTravelApprovalHistory H LEFT JOIN dbo.TDADUser U ON U.CompanyID=H.CompanyID AND U.UserID=H.ActorUserID
OUTER APPLY(SELECT TOP(1) E.FullName FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID WHERE UE.CompanyID=H.CompanyID AND UE.UserID=H.ActorUserID ORDER BY UE.IsActive DESC,E.EmployeeID) E
WHERE H.CompanyID=@company AND H.ClaimID=@id ORDER BY H.EventAt,H.HistoryID;
SELECT S.StepNo,COALESCE(E.FullName,N''),S.Decision,S.DecidedAt,S.Reason,CAST(NULL AS nvarchar(10)) AS ApprovalCondition,1 AS PositionCount FROM dbo.TDSTTravelApprovalStep S
LEFT JOIN dbo.TDADEmployee E ON E.CompanyID=S.CompanyID AND E.EmployeeID=S.ApproverEmployeeID
WHERE S.CompanyID=@company AND S.ClaimID=@id
UNION ALL
SELECT P.StepNo,STRING_AGG(CONVERT(nvarchar(max),E.FullName),N', ') WITHIN GROUP(ORDER BY E.EmployeeID),P.Decision,P.DecidedAt,NULL,
 (SELECT S.ApprovalCondition FROM dbo.TDSTTravelApprovalStage S WHERE S.CompanyID=P.CompanyID AND S.ClaimID=P.ClaimID AND S.StepNo=P.StepNo),
 (SELECT COUNT(*) FROM dbo.TDSTTravelApprovalStagePosition X WHERE X.CompanyID=P.CompanyID AND X.ClaimID=P.ClaimID AND X.StepNo=P.StepNo)
FROM dbo.TDSTTravelApprovalStagePosition P
JOIN dbo.TDSTTravelApprovalStageCandidate C ON C.CompanyID=P.CompanyID AND C.ClaimID=P.ClaimID AND C.StepNo=P.StepNo AND C.PositionCode=P.PositionCode
JOIN dbo.TDADEmployee E ON E.CompanyID=C.CompanyID AND E.EmployeeID=C.EmployeeID
WHERE P.CompanyID=@company AND P.ClaimID=@id AND (P.Decision IS NOT NULL OR NOT EXISTS(
 SELECT 1 FROM dbo.TDSTTravelApprovalStage S JOIN dbo.TDSTTravelApprovalStagePosition A ON A.CompanyID=S.CompanyID AND A.ClaimID=S.ClaimID AND A.StepNo=S.StepNo
 WHERE S.CompanyID=P.CompanyID AND S.ClaimID=P.ClaimID AND S.StepNo=P.StepNo AND S.ApprovalCondition='ANY' AND A.Decision='APPROVED'))
GROUP BY P.CompanyID,P.ClaimID,P.StepNo,P.PositionCode,P.Decision,P.DecidedAt ORDER BY 1,2;
SELECT DISTINCT V.PositionCode FROM dbo.VTravelCurrentApprover V
JOIN dbo.TDADUserEmployee U ON U.CompanyID=V.CompanyID AND U.EmployeeID=V.ApproverEmployeeID AND U.IsActive=1
JOIN dbo.TDADEmployee E ON E.CompanyID=V.CompanyID AND E.EmployeeID=V.ApproverEmployeeID AND E.IsActive=1
WHERE V.CompanyID=@company AND V.ClaimID=@id AND U.UserID=@user AND V.PositionCode IS NOT NULL ORDER BY V.PositionCode;
""",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@id",id);
        q.Parameters.AddWithValue("@user",UserId);
        await using var r=await q.ExecuteReaderAsync(token); if(!await r.ReadAsync(token)) return NotFound();
        var item=new { number=r.GetString(0),date=r.GetDateTime(1),origin=r.GetString(2),destination=r.GetString(3),purpose=r.GetString(4),workPlace=r.GetString(5),mapUrl=r.IsDBNull(6)?null:r.GetString(6),distance=r.GetDecimal(7),start=r.GetDateTime(8),end=r.GetDateTime(9),startTime=r.IsDBNull(10)?null:r.GetTimeSpan(10).ToString(@"hh\:mm"),endTime=r.IsDBNull(11)?null:r.GetTimeSpan(11).ToString(@"hh\:mm"),vehicle=r.GetString(12),registration=r.GetString(13),nights=r.GetInt32(14),toll=r.GetDecimal(15),parking=r.GetDecimal(16),transport=r.GetDecimal(17),fuel=r.GetDecimal(18),lodging=r.GetDecimal(19),total=r.GetDecimal(20),createdAt=DateTime.SpecifyKind(r.GetDateTime(21),DateTimeKind.Utc),rate=r.IsDBNull(22)?(decimal?)null:r.GetDecimal(22),flat=r.IsDBNull(23)?(decimal?)null:r.GetDecimal(23),lodgingRate=r.GetDecimal(24),isInterbranch=r.GetBoolean(25) };
        await r.NextResultAsync(token);var files=new List<object>();while(await r.ReadAsync(token)) files.Add(new { id=r.GetInt64(0),name=r.GetString(1),contentType=r.GetString(2) });
        await r.NextResultAsync(token);var history=new List<object>();while(await r.ReadAsync(token)) history.Add(new { code=r.GetString(0),at=DateTime.SpecifyKind(r.GetDateTime(1),DateTimeKind.Utc),step=r.IsDBNull(2)?(int?)null:r.GetInt32(2),reason=r.IsDBNull(3)?null:r.GetString(3),actor=r.GetString(4) });
        await r.NextResultAsync(token);var steps=new List<object>();while(await r.ReadAsync(token)) steps.Add(new { step=r.GetInt32(0),name=r.GetString(1),decision=r.IsDBNull(2)?null:r.GetString(2),at=r.IsDBNull(3)?(DateTime?)null:DateTime.SpecifyKind(r.GetDateTime(3),DateTimeKind.Utc),reason=r.IsDBNull(4)?null:r.GetString(4),condition=r.IsDBNull(5)?null:r.GetString(5),positionCount=r.GetInt32(6) });
        await r.NextResultAsync(token);
        var positions = new List<string>();
        while (await r.ReadAsync(token)) positions.Add(r.GetString(0));
        return Ok(new { item,files,history,steps,positions });
    }

    [HttpGet("{id:long}/approval-attachments/{attachment:long}")]
    public async Task<IActionResult> ApprovalAttachment(long id,long attachment,CancellationToken token)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,token);
        if (!await CanViewApprovalDetail(db,id,token)) return Forbid();
        await using var q=new SqlCommand("SELECT FileData,ContentType,FileName FROM dbo.TDSTTravelClaimAttachment WHERE CompanyID=@company AND ClaimID=@id AND Id=@attachment",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@id",id);q.Parameters.AddWithValue("@attachment",attachment);
        await using var r=await q.ExecuteReaderAsync(token);if(!await r.ReadAsync(token)) return NotFound();
        return File((byte[])r.GetValue(0),r.GetString(1),r.GetString(2));
    }
}
