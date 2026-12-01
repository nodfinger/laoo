using System.Data;
using Microsoft.Data.SqlClient;

namespace LaooApi.Services;

/// <summary>Resolves configured positions against the document owner's organization.</summary>
public static class ApprovalPositionResolver
{
    public sealed record Position(string Code, string Scope, IReadOnlyList<long> Employees);
    public sealed record Stage(int Number, string Condition, IReadOnlyList<Position> Positions);

    public static async Task<IReadOnlyList<Stage>> ResolveAsync(
        SqlConnection db, SqlTransaction tx, long companyId, long ownerId,
        string patternCode, CancellationToken token)
    {
        await using var query = new SqlCommand("""
SELECT S.StepNo,S.ApprovalCondition,P.PositionCode,P.UnitScope
FROM dbo.TDSTApprovalPatternCatalogStep S
JOIN dbo.TDSTApprovalPatternCatalogPosition P
 ON P.CompanyID=S.CompanyID AND P.PatternCode=S.PatternCode AND P.StepNo=S.StepNo
WHERE S.CompanyID=@company AND S.PatternCode=@pattern
ORDER BY S.StepNo,P.PositionCode;
SELECT E.EmployeeID,E.PositionCode,E.DepartmentOrgUnitID,E.DivisionOrgUnitID
FROM dbo.TDADEmployee E
WHERE E.CompanyID=@company AND E.IsActive=1
 AND EXISTS (SELECT 1 FROM dbo.TDADUserEmployee UE
  JOIN dbo.TDADUser U ON U.CompanyID=UE.CompanyID AND U.UserID=UE.UserID AND U.IsActive=1
  WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.IsActive=1 AND UE.UserID<>@owner)
 AND NOT EXISTS (SELECT 1 FROM dbo.TDADUserEmployee UE WHERE UE.CompanyID=E.CompanyID AND UE.EmployeeID=E.EmployeeID AND UE.UserID=@owner AND UE.IsActive=1);
SELECT E.DepartmentOrgUnitID,E.DivisionOrgUnitID
FROM dbo.TDADUserEmployee UE JOIN dbo.TDADEmployee E ON E.CompanyID=UE.CompanyID AND E.EmployeeID=UE.EmployeeID
WHERE UE.CompanyID=@company AND UE.UserID=@owner AND UE.IsActive=1 AND E.IsActive=1;
""",db,tx);
        query.Parameters.AddWithValue("@company",companyId);
        query.Parameters.AddWithValue("@owner",ownerId);
        query.Parameters.Add("@pattern",SqlDbType.NVarChar,50).Value=patternCode;
        var definitions = new List<(int Step,string Condition,string Code,string Scope)>();
        var employees = new List<(long Id,string Code,long? Department,long? Division)>();
        var organizations = new List<(long? Department,long? Division)>();
        await using (var r=await query.ExecuteReaderAsync(token))
        {
            while(await r.ReadAsync(token)) definitions.Add((r.GetInt32(0),r.GetString(1),r.GetString(2),r.GetString(3)));
            await r.NextResultAsync(token);
            while(await r.ReadAsync(token)) employees.Add((r.GetInt64(0),r.IsDBNull(1)?"":r.GetString(1),r.IsDBNull(2)?null:Convert.ToInt64(r.GetValue(2)),r.IsDBNull(3)?null:Convert.ToInt64(r.GetValue(3))));
            await r.NextResultAsync(token);
            while(await r.ReadAsync(token)) organizations.Add((r.IsDBNull(0)?null:Convert.ToInt64(r.GetValue(0)),r.IsDBNull(1)?null:Convert.ToInt64(r.GetValue(1))));
        }
        // Never guess the owner's organization when more than one active
        // employee record has a different department or division.
        var ownerOrganizations=organizations.Distinct().ToList();
        if(ownerOrganizations.Count!=1) throw new InvalidOperationException("ไม่พบหน่วยงานของผู้จัดทำที่ชัดเจน");
        var owner=ownerOrganizations[0];
        var result=new List<Stage>();
        foreach(var group in definitions.GroupBy(x=>x.Step).OrderBy(x=>x.Key))
        {
            if(group.Key!=result.Count+1 || group.Select(x=>x.Condition).Distinct().Count()!=1)
                throw new InvalidOperationException("ลำดับหรือเงื่อนไขการอนุมัติไม่ถูกต้อง");
            var condition=group.First().Condition;
            if(condition is not ("ANY" or "ALL")) throw new InvalidOperationException("ไม่รู้จักเงื่อนไขการอนุมัติ");
            var positions=new List<Position>();
            foreach(var definition in group)
            {
                if(definition.Scope is not ("ANY" or "DEPARTMENT" or "DIVISION"))
                    throw new InvalidOperationException("ไม่รู้จักขอบเขตตำแหน่ง");
                if((definition.Scope=="DEPARTMENT" && owner.Department is not > 0) ||
                   (definition.Scope=="DIVISION" && owner.Division is not > 0))
                    throw new InvalidOperationException("ผู้จัดทำไม่มีข้อมูลหน่วยงานสำหรับลำดับอนุมัติ");
                var candidates=employees.Where(e=>string.Equals(e.Code,definition.Code,StringComparison.OrdinalIgnoreCase)
                    && (definition.Scope=="ANY" || (definition.Scope=="DEPARTMENT" && e.Department==owner.Department)
                        || (definition.Scope=="DIVISION" && e.Division==owner.Division)))
                    .Select(e=>e.Id).Distinct().Order().ToArray();
                if(candidates.Length==0) throw new InvalidOperationException("ไม่พบพนักงานที่ใช้งานได้สำหรับตำแหน่งอนุมัติ");
                positions.Add(new Position(definition.Code,definition.Scope,candidates));
            }
            result.Add(new Stage(group.Key,condition,positions));
        }
        if(result.Count==0) throw new InvalidOperationException("ยังไม่ได้กำหนดลำดับตำแหน่งอนุมัติ");
        return result;
    }
}
