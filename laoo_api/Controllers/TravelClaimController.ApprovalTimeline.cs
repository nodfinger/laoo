using System.Data;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

public sealed partial class TravelClaimController
{
    [HttpGet("{id:long}/approval-timeline")]
    public async Task<IActionResult> ApprovalTimeline(long id, CancellationToken token)
    {
        await using var db=await RegistryControllerSupport.Open(configuration,token);
        if(CompanyId<=0 || UserId<=0 || !await Allowed(db,"VIEW",token)) return Forbid();
        var owner=await ClaimOwner(db,null,id,false,token);
        if(owner is null) return NotFound();
        if(!await RowAllowed(db,null,owner.Value,"VIEW",token)) return Forbid();
        await using var q=new SqlCommand("""
SELECT C.ClaimNo,COALESCE(C.ApprovalStatus,'DRAFT'),C.CreatedAt,COALESCE(E.FullName,U.Username,N''),
 P.PatternCode,P.PatternName,P.PatternType,P.LevelsUp,COALESCE(P.LevelOrderMethod,O.OrderMethod,'SEQUENCE')
FROM dbo.TDSTTravelClaim C
LEFT JOIN dbo.TDADUser U ON U.CompanyID=C.CompanyID AND U.UserID=C.UserID
OUTER APPLY(SELECT TOP(1) E.FullName FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID WHERE UE.CompanyID=C.CompanyID AND UE.UserID=C.UserID ORDER BY UE.IsActive DESC,E.EmployeeID) E
LEFT JOIN dbo.TDSTMenuApprovalAssignment A ON A.CompanyID=C.CompanyID AND A.MenuCode=N'66001'
LEFT JOIN dbo.TDSTApprovalPatternCatalog P ON P.CompanyID=A.CompanyID AND P.PatternCode=A.PatternCode
LEFT JOIN dbo.TDSTCompanyApprovalLevelOrder O ON O.CompanyID=C.CompanyID
WHERE C.CompanyID=@company AND C.Id=@id;
SELECT S.StepNo,COALESCE(E.FullName,N''),S.Decision,S.DecidedAt,S.Reason
FROM dbo.TDSTTravelApprovalStep S LEFT JOIN dbo.TDADEmployee E ON E.CompanyID=S.CompanyID AND E.EmployeeID=S.ApproverEmployeeID
WHERE S.CompanyID=@company AND S.ClaimID=@id ORDER BY S.StepNo;
SELECT H.EventCode,H.EventAt,H.StepNo,H.Reason,COALESCE(E.FullName,U.Username,N'')
FROM dbo.TDSTTravelApprovalHistory H LEFT JOIN dbo.TDADUser U ON U.CompanyID=H.CompanyID AND U.UserID=H.ActorUserID
OUTER APPLY(SELECT TOP(1) E.FullName FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID WHERE UE.CompanyID=H.CompanyID AND UE.UserID=H.ActorUserID ORDER BY UE.IsActive DESC,E.EmployeeID) E
WHERE H.CompanyID=@company AND H.ClaimID=@id ORDER BY H.EventAt,H.HistoryID;
""",db);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@id",id);
        string number,status,ownerName,order; string? patternCode,patternName,patternType; int levels; DateTime created;
        var steps=new List<object>();var history=new List<object>();
        await using(var r=await q.ExecuteReaderAsync(token)) {
            if(!await r.ReadAsync(token))return NotFound();
            number=r.GetString(0);status=r.GetString(1);created=DateTime.SpecifyKind(r.GetDateTime(2),DateTimeKind.Utc);ownerName=r.GetString(3);
            patternCode=r.IsDBNull(4)?null:r.GetString(4);patternName=r.IsDBNull(5)?null:r.GetString(5);patternType=r.IsDBNull(6)?null:r.GetString(6);levels=r.IsDBNull(7)?0:r.GetInt32(7);order=r.GetString(8);
            await r.NextResultAsync(token);
            while(await r.ReadAsync(token))steps.Add(new {step=r.GetInt32(0),name=r.GetString(1),decision=r.IsDBNull(2)?null:r.GetString(2),at=r.IsDBNull(3)?(DateTime?)null:DateTime.SpecifyKind(r.GetDateTime(3),DateTimeKind.Utc),reason=r.IsDBNull(4)?null:r.GetString(4)});
            await r.NextResultAsync(token);
            while(await r.ReadAsync(token))history.Add(new {code=r.GetString(0),at=DateTime.SpecifyKind(r.GetDateTime(1),DateTimeKind.Utc),step=r.IsDBNull(2)?(int?)null:r.GetInt32(2),reason=r.IsDBNull(3)?null:r.GetString(3),actor=r.GetString(4)});
        }
        string? notice=null;var source="บันทึกเมื่อส่งอนุมัติ";
        var retainReturnedSteps=false;
        if(status=="RETURNED") {
            await using var returnQuery=new SqlCommand("SELECT TOP(1) ReturnRestartMode FROM dbo.TDSTTravelApprovalHistory WHERE CompanyID=@company AND ClaimID=@id AND EventCode='RETURN' ORDER BY HistoryID DESC",db);
            returnQuery.Parameters.AddWithValue("@company",CompanyId);returnQuery.Parameters.AddWithValue("@id",id);
            retainReturnedSteps=Convert.ToString(await returnQuery.ExecuteScalarAsync(token))=="CONTINUE";
            if(retainReturnedSteps)source="ลำดับเดิม ส่งใหม่จากผู้ตีกลับ";
        }
        if(status=="DRAFT" || (status=="RETURNED" && !retainReturnedSteps) || (status=="HOLD" && steps.Count==0)) {
            steps.Clear(); source="การตั้งค่าปัจจุบัน";
            try {
                var ids=await PersonalApprovalResolver.ReadAsync(db,null,CompanyId,owner.Value,"66001",token);
                if(ids is not null) patternName="กำหนดผู้อนุมัติเฉพาะบุคคล";
                else if(patternType=="LEVEL") ids=await ResolveLevelApprovers(db,null!,owner.Value,levels,order,token);
                if(ids is not null) {
                    await using var names=new SqlCommand("SELECT FullName FROM dbo.TDADEmployee WHERE CompanyID=@company AND EmployeeID=@employee",db);
                    names.Parameters.AddWithValue("@company",CompanyId);var employee=names.Parameters.Add("@employee",SqlDbType.BigInt);
                    for(var i=0;i<ids.Count;i++){employee.Value=ids[i];steps.Add(new {step=i+1,name=Convert.ToString(await names.ExecuteScalarAsync(token)) ?? "",decision=(string?)null,at=(DateTime?)null,reason=(string?)null});}
                } else if(patternCode is not null && (patternType is "POSITION" or "SPECIFIC")) {
                    await using var configured=new SqlCommand("""
SELECT S.StepNo,S.ApprovalCondition,COALESCE(M.Name,P.PositionCode),P.UnitScope
FROM dbo.TDSTApprovalPatternCatalogStep S JOIN dbo.TDSTApprovalPatternCatalogPosition P ON P.CompanyID=S.CompanyID AND P.PatternCode=S.PatternCode AND P.StepNo=S.StepNo
LEFT JOIN dbo.TDSTMaster M ON M.OwnerType=N'C' AND ISNULL(M.OwnerPartnerID,0)=0 AND M.OwnerCompanyID=S.CompanyID AND M.MasterGroupCode=N'008' AND M.MasterCode=P.PositionCode
WHERE S.CompanyID=@company AND S.PatternCode=@pattern ORDER BY S.StepNo,P.PositionCode
""",db);
                    configured.Parameters.AddWithValue("@company",CompanyId);configured.Parameters.AddWithValue("@pattern",patternCode);
                    await using var r=await configured.ExecuteReaderAsync(token);
                    var groups=new SortedDictionary<int,List<string>>();var conditions=new Dictionary<int,string>();
                    while(await r.ReadAsync(token)){var step=r.GetInt32(0);if(!groups.TryGetValue(step,out var group)){group=[];groups[step]=group;} group.Add(r.GetString(2)+ (r.GetString(3)=="DEPARTMENT"?" (แผนกเดียวกัน)":r.GetString(3)=="DIVISION"?" (ฝ่ายเดียวกัน)":""));conditions[step]=r.GetString(1);}
                    foreach(var group in groups) steps.Add(new {step=group.Key,name=string.Join(", ",group.Value),decision=(string?)null,at=(DateTime?)null,reason=(string?)null,condition=conditions[group.Key]=="ALL"?"ทุกตำแหน่ง":"ตำแหน่งใดตำแหน่งหนึ่ง"});
                    notice="แสดงตำแหน่งตามการตั้งค่า ยังไม่ได้ระบุรายชื่อผู้อนุมัติจริง";
                } else notice="ยังไม่สามารถระบุลำดับผู้อนุมัติจากการตั้งค่าปัจจุบัน";
            } catch(InvalidOperationException ex){notice=ex.Message;}
        }
        if(source=="บันทึกเมื่อส่งอนุมัติ" && patternName is not null) patternName+=" (การตั้งค่าปัจจุบัน)";
        return Ok(new {number,status,createdAt=created,ownerName,patternName=patternName??"ยังไม่กำหนด",source,notice,steps,history});
    }
}
