using System.Data;
using Laoo.Shared.Contracts;
using LaooApi.Security;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

/// <summary>Company-specific overrides for menus that opt in to data scoping.</summary>
[ApiController, Authorize, Route("api/company/menu-data-access")]
public sealed class CompanyMenuDataAccessController(IConfiguration configuration) : ControllerBase
{
    private long CompanyId => RegistryControllerSupport.ClaimLong(User, "company_id");
    private long UserId => RegistryControllerSupport.ClaimLong(User, "user_id");
    private static readonly HashSet<string> Scopes = ["SELF", "DEPARTMENT", "DIVISION", "ALL"];

    public sealed record PolicyRequest(string ViewScope, string EditScope, string DeleteScope,
        bool ViewHead, bool ViewManager, bool EditHead, bool EditManager, bool DeleteHead, bool DeleteManager,
        bool? ViewStaff = null, bool? EditStaff = null, bool? DeleteStaff = null,
        bool? ViewExcludeSupervisorOwned = null, bool? EditExcludeSupervisorOwned = null, bool? DeleteExcludeSupervisorOwned = null);

    private Task<bool> Can(SqlConnection db, string menu, string action, CancellationToken token) =>
        CompanyProjectPermission.IsAllowedAsync(db, User, menu, action, token);

    public sealed record ResponsibleOrgUnit(long DivisionId, long? DepartmentId);

    [HttpGet("{menuCode}/responsible-employees")]
    public async Task<IActionResult> ResponsibleEmployees(string menuCode, CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Can(db, menuCode, "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("""
SELECT E.EmployeeID,E.FullName,COALESCE(E.NickName,N''),E.DivisionOrgUnitID,E.DepartmentOrgUnitID
FROM dbo.TDADEmployee E
JOIN dbo.TDADMainMenu M ON CONVERT(nvarchar(20),M.MenuCode)=@menu AND M.IsActive=1 AND M.AllowResponsibleOrgUnit=1
WHERE E.CompanyID=@company AND E.IsActive=1
AND EXISTS (SELECT 1 FROM dbo.TDSTMenuResponsibleOrgUnit R WHERE R.CompanyID=E.CompanyID AND R.MenuCode=@menu
            AND R.DivisionID=E.DivisionOrgUnitID AND (R.DepartmentID IS NULL OR R.DepartmentID=E.DepartmentOrgUnitID))
ORDER BY E.FullName,E.EmployeeID;
""", db);
        q.Parameters.AddWithValue("@company", CompanyId); q.Parameters.AddWithValue("@menu", menuCode);
        var employees = new List<object>();
        await using var r = await q.ExecuteReaderAsync(token);
        while (await r.ReadAsync(token)) employees.Add(new { id=r.GetInt64(0), name=r.GetString(1), nickname=r.GetString(2), divisionId=r.IsDBNull(3)?(long?)null:r.GetInt64(3), departmentId=r.IsDBNull(4)?(long?)null:r.GetInt64(4) });
        return Ok(employees);
    }

    [HttpGet("{menuCode}/responsible-org-units")]
    public async Task<IActionResult> ResponsibleOrgUnits(string menuCode, CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Can(db, "10010", "VIEW", token) || !await Can(db, menuCode, "VIEW", token)) return Forbid();
        await using var q = new SqlCommand("""
SELECT OrgUnitID, UnitType, NameTH, ParentOrgUnitID FROM dbo.TDADOrganizationUnit
WHERE CompanyID=@company AND OwnerType='C' AND IsActive=1 AND UnitType IN ('DIV','DEP') ORDER BY NameTH, OrgUnitID;
SELECT DivisionID, DepartmentID FROM dbo.TDSTMenuResponsibleOrgUnit WHERE CompanyID=@company AND MenuCode=@menu;
""", db);
        q.Parameters.AddWithValue("@company", CompanyId); q.Parameters.AddWithValue("@menu", menuCode);
        var units = new List<object>(); var selected = new List<object>();
        await using var r = await q.ExecuteReaderAsync(token);
        while (await r.ReadAsync(token)) units.Add(new { id=r.GetInt64(0), type=r.GetString(1), name=r.GetString(2), parentId=r.IsDBNull(3)?(long?)null:r.GetInt64(3) });
        if (await r.NextResultAsync(token)) while (await r.ReadAsync(token)) selected.Add(new { divisionId=r.GetInt64(0), departmentId=r.IsDBNull(1)?(long?)null:r.GetInt64(1) });
        return Ok(new { units, selected });
    }

    [HttpPut("{menuCode}/responsible-org-units")]
    public async Task<IActionResult> SaveResponsibleOrgUnits(string menuCode, List<ResponsibleOrgUnit> items, CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Can(db, "10010", "VIEW", token) || !await Can(db, "10004", "EDIT", token) || !await Can(db, menuCode, "VIEW", token)) return Forbid();
        if (items is null || items.Count > 500 || items.Any(x => x.DivisionId <= 0 || x.DepartmentId is <= 0) || items.Distinct().Count() != items.Count || items.GroupBy(x => x.DivisionId).Any(g => g.Any(x => x.DepartmentId is null) && g.Count() > 1))
            return BadRequest(new { message="กรุณาตรวจสอบฝ่ายและแผนกที่เลือก" });
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var check = new SqlCommand("SELECT COUNT(1) FROM dbo.TDADMainMenu WHERE MenuCode=@menu AND IsActive=1 AND AllowResponsibleOrgUnit=1", db, tx);
        check.Parameters.AddWithValue("@menu", menuCode);
        if (Convert.ToInt32(await check.ExecuteScalarAsync(token)) != 1) return BadRequest(new { message="เมนูนี้ไม่รองรับการกำหนดผู้รับผิดชอบ" });
        foreach (var item in items)
        {
            await using var validate = new SqlCommand("SELECT COUNT(1) FROM dbo.TDADOrganizationUnit d WHERE d.CompanyID=@company AND d.OrgUnitID=@division AND d.OwnerType='C' AND d.IsActive=1 AND d.UnitType='DIV' AND (@department IS NULL OR EXISTS (SELECT 1 FROM dbo.TDADOrganizationUnit p WHERE p.CompanyID=d.CompanyID AND p.OrgUnitID=@department AND p.ParentOrgUnitID=d.OrgUnitID AND p.OwnerType='C' AND p.IsActive=1 AND p.UnitType='DEP'))", db, tx);
            validate.Parameters.AddWithValue("@company", CompanyId); validate.Parameters.AddWithValue("@division", item.DivisionId); validate.Parameters.AddWithValue("@department", item.DepartmentId ?? (object)DBNull.Value);
            if (Convert.ToInt32(await validate.ExecuteScalarAsync(token)) != 1) return BadRequest(new { message="ไม่พบฝ่ายหรือแผนกที่สังกัดฝ่ายที่เลือก" });
        }
        await using var clear = new SqlCommand("DELETE FROM dbo.TDSTMenuResponsibleOrgUnit WHERE CompanyID=@company AND MenuCode=@menu", db, tx);
        clear.Parameters.AddWithValue("@company", CompanyId); clear.Parameters.AddWithValue("@menu", menuCode); await clear.ExecuteNonQueryAsync(token);
        foreach (var item in items)
        {
            await using var insert = new SqlCommand("INSERT dbo.TDSTMenuResponsibleOrgUnit(CompanyID,MenuCode,DivisionID,DepartmentID,CreateBy) VALUES(@company,@menu,@division,@department,@user)", db, tx);
            insert.Parameters.AddWithValue("@company", CompanyId); insert.Parameters.AddWithValue("@menu", menuCode); insert.Parameters.AddWithValue("@division", item.DivisionId); insert.Parameters.AddWithValue("@department", item.DepartmentId ?? (object)DBNull.Value); insert.Parameters.AddWithValue("@user", UserId); await insert.ExecuteNonQueryAsync(token);
        }
        await tx.CommitAsync(token); return Ok(new { saved=true });
    }

    [HttpGet]
    public async Task<IActionResult> List(CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Can(db, "10010", "VIEW", token)) return Forbid();
        var canManage = await Can(db, "10004", "EDIT", token);
        const string sql = """
SELECT DISTINCT CONVERT(nvarchar(20),M.MenuCode),M.MenuName,G.MenuGroupName,
 P.ProjectNameTH,CASE WHEN A.MenuCode IS NULL THEN 0 ELSE 1 END,
 A.ViewScope,A.EditScope,A.DeleteScope,A.ViewHead,A.ViewManager,A.EditHead,A.EditManager,A.DeleteHead,A.DeleteManager,A.ViewStaff,A.EditStaff,A.DeleteStaff,
 COALESCE(E.FullName,N''),COALESCE(E.NickName,N''),COALESCE(C.EmployeeNameDisplay,'FULL'),Audit.UpdateDate,
 A.ViewExcludeSupervisorOwned,A.EditExcludeSupervisorOwned,A.DeleteExcludeSupervisorOwned,M.AllowResponsibleOrgUnit
FROM dbo.TDADMainMenu M
JOIN dbo.TDADProjectMenu PM ON PM.MenuCode=M.MenuCode AND PM.IsActive=1
JOIN dbo.TDADProject P ON P.ProjectID=PM.ProjectID AND P.IsActive=1
JOIN dbo.TDADMenuGroup G ON G.MenuGroupCode=PM.MenuGroupCode AND G.IsActive=1
LEFT JOIN dbo.TDSTMenuDataAccessPolicy A ON A.CompanyID=@company AND A.MenuCode=CONVERT(nvarchar(20),M.MenuCode)
LEFT JOIN dbo.TDSTMenuDataAccessAudit Audit ON Audit.CompanyID=@company AND Audit.MenuCode=CONVERT(nvarchar(20),M.MenuCode)
OUTER APPLY (SELECT TOP(1) e.FullName,e.NickName FROM dbo.TDADUserEmployee ue JOIN dbo.TDADEmployee e ON e.CompanyID=ue.CompanyID AND e.EmployeeID=ue.EmployeeID WHERE ue.CompanyID=@company AND ue.UserID=Audit.UpdateBy ORDER BY ue.IsActive DESC,e.IsActive DESC,e.EmployeeID) E
OUTER APPLY (SELECT TOP(1) EmployeeNameDisplay FROM dbo.TDSTCompanySetUp WHERE CompanyID=@company AND OwnerType='C' AND IsActive=1) C
WHERE M.IsActive=1 AND M.IsVisible=1 AND M.AllowDataAccessSettings=1
ORDER BY P.ProjectNameTH,G.MenuGroupName,M.MenuName;
""";
        var candidates = new List<(string Code,string Name,string Group,string Project,bool Override,PolicyRequest? Policy,string Editor,DateTime? EditedAt,bool Responsible)>();
        await using (var q = new SqlCommand(sql, db))
        {
            q.Parameters.AddWithValue("@company", CompanyId);
            await using var r = await q.ExecuteReaderAsync(token);
            while (await r.ReadAsync(token))
            {
                var hasOverride = Convert.ToInt32(r.GetValue(4)) == 1;
                var policy = hasOverride ? new PolicyRequest(r.GetString(5),r.GetString(6),r.GetString(7),
                    r.GetBoolean(8),r.GetBoolean(9),r.GetBoolean(10),r.GetBoolean(11),r.GetBoolean(12),r.GetBoolean(13),r.GetBoolean(14),r.GetBoolean(15),r.GetBoolean(16),r.GetBoolean(21),r.GetBoolean(22),r.GetBoolean(23)) : null;
                var full=r.GetString(17).Trim();var nick=r.GetString(18).Trim();var mode=r.GetString(19);
                var editor=mode=="NICK" && nick.Length>0 ? nick : mode=="BOTH" && full.Length>0 && nick.Length>0 ? $"{full} ({nick})" : full.Length>0 ? full : nick.Length>0 ? nick : "-";
                candidates.Add((r.GetString(0).Trim(),r.GetString(1),r.GetString(2),r.GetString(3),hasOverride,policy,editor,r.IsDBNull(20)?null:DateTime.SpecifyKind(r.GetDateTime(20),DateTimeKind.Utc),!r.IsDBNull(24) && r.GetBoolean(24)));
            }
        }
        var rows = new List<object>();
        foreach (var row in candidates)
            if (await Can(db, row.Code, "VIEW", token))
            {
                var view=await MenuDataAccessResolver.ReadRuleAsync(db,null,CompanyId,row.Code,"VIEW",token);
                var edit=await MenuDataAccessResolver.ReadRuleAsync(db,null,CompanyId,row.Code,"EDIT",token);
                var delete=await MenuDataAccessResolver.ReadRuleAsync(db,null,CompanyId,row.Code,"DELETE",token);
                var effective = view is null || edit is null || delete is null ? null :
                    new PolicyRequest(view.Scope,edit.Scope,delete.Scope,view.AllowDepartmentHead,view.AllowDivisionManager,
                        edit.AllowDepartmentHead,edit.AllowDivisionManager,delete.AllowDepartmentHead,delete.AllowDivisionManager,
                        view.AllowStaff,edit.AllowStaff,delete.AllowStaff,view.ExcludeSupervisorOwned,edit.ExcludeSupervisorOwned,delete.ExcludeSupervisorOwned);
                if (row.Code == "69003" && !row.Override)
                    effective = new PolicyRequest("SELF","SELF","SELF",false,false,false,false,false,false,false,false,false,false,false,false);
                rows.Add(new { code=row.Code,name=row.Name,group=row.Group,project=row.Project,hasOverride=row.Override,policy=row.Policy,effective,updatedByName=row.Editor,updatedAt=row.EditedAt,allowResponsibleOrgUnit=row.Responsible });
            }
        return Ok(new { rows, canManage });
    }

    [HttpPut("{menuCode}")]
    public async Task<IActionResult> Save(string menuCode, PolicyRequest request, CancellationToken token)
    {
        if (request is null || !Scopes.Contains(request.ViewScope) || !Scopes.Contains(request.EditScope) || !Scopes.Contains(request.DeleteScope))
            return BadRequest(new { message="เงื่อนไขการเข้าถึงข้อมูลไม่ถูกต้อง" });
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Can(db,"10010","VIEW",token) ||
            !await Can(db,"10004","EDIT",token) || !await Can(db,menuCode,"VIEW",token)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,token);
        await using var q = new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDADMainMenu WITH(UPDLOCK,HOLDLOCK) WHERE MenuCode=@menu AND IsActive=1 AND AllowDataAccessSettings=1)
 THROW 54210,N'Menu does not allow data access settings.',1;
UPDATE dbo.TDSTMenuDataAccessPolicy SET ViewScope=@view,EditScope=@edit,DeleteScope=@delete,
 ViewHead=@vh,ViewManager=@vm,EditHead=@eh,EditManager=@em,DeleteHead=@dh,DeleteManager=@dm,ViewStaff=@vs,EditStaff=@es,DeleteStaff=@ds,
 ViewExcludeSupervisorOwned=COALESCE(@vx,ViewExcludeSupervisorOwned),EditExcludeSupervisorOwned=COALESCE(@ex,EditExcludeSupervisorOwned),DeleteExcludeSupervisorOwned=COALESCE(@dx,DeleteExcludeSupervisorOwned),
 UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND MenuCode=@menu;
IF @@ROWCOUNT=0 INSERT dbo.TDSTMenuDataAccessPolicy
 (CompanyID,MenuCode,ViewScope,EditScope,DeleteScope,ViewHead,ViewManager,EditHead,EditManager,DeleteHead,DeleteManager,ViewStaff,EditStaff,DeleteStaff,ViewExcludeSupervisorOwned,EditExcludeSupervisorOwned,DeleteExcludeSupervisorOwned,UpdateBy)
 VALUES(@company,@menu,@view,@edit,@delete,@vh,@vm,@eh,@em,@dh,@dm,@vs,@es,@ds,COALESCE(@vx,0),COALESCE(@ex,0),COALESCE(@dx,0),@user);
UPDATE dbo.TDSTMenuDataAccessAudit SET UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND MenuCode=@menu;
IF @@ROWCOUNT=0 INSERT dbo.TDSTMenuDataAccessAudit(CompanyID,MenuCode,UpdateBy,UpdateDate) VALUES(@company,@menu,@user,SYSUTCDATETIME());
""",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@user",UserId);q.Parameters.AddWithValue("@menu",menuCode);
        q.Parameters.AddWithValue("@view",request.ViewScope);q.Parameters.AddWithValue("@edit",request.EditScope);q.Parameters.AddWithValue("@delete",request.DeleteScope);
        q.Parameters.AddWithValue("@vh",request.ViewScope is not ("SELF" or "DIVISION") && request.ViewHead);q.Parameters.AddWithValue("@vm",request.ViewScope!="SELF" && request.ViewManager);
        q.Parameters.AddWithValue("@eh",request.EditScope is not ("SELF" or "DIVISION") && request.EditHead);q.Parameters.AddWithValue("@em",request.EditScope!="SELF" && request.EditManager);
        q.Parameters.AddWithValue("@dh",request.DeleteScope is not ("SELF" or "DIVISION") && request.DeleteHead);q.Parameters.AddWithValue("@dm",request.DeleteScope!="SELF" && request.DeleteManager);
        q.Parameters.AddWithValue("@vs",request.ViewScope!="SELF" && (request.ViewStaff ?? true));
        q.Parameters.AddWithValue("@es",request.EditScope!="SELF" && (request.EditStaff ?? true));
        q.Parameters.AddWithValue("@ds",request.DeleteScope!="SELF" && (request.DeleteStaff ?? true));
        void Exclusion(string name,string scope,bool? staff,bool? excluded) { q.Parameters.Add(name,SqlDbType.Bit).Value=scope=="SELF" || staff==false ? false : excluded.HasValue ? excluded.Value : DBNull.Value; }
        Exclusion("@vx",request.ViewScope,request.ViewStaff,request.ViewExcludeSupervisorOwned);
        Exclusion("@ex",request.EditScope,request.EditStaff,request.EditExcludeSupervisorOwned);
        Exclusion("@dx",request.DeleteScope,request.DeleteStaff,request.DeleteExcludeSupervisorOwned);
        try { await q.ExecuteNonQueryAsync(token); await tx.CommitAsync(token); return Ok(new { saved=true }); }
        catch(SqlException ex) when(ex.Number==54210) { return BadRequest(new { message="เมนูนี้ไม่รองรับการกำหนดการเข้าถึงข้อมูล" }); }
    }

    [HttpDelete("{menuCode}")]
    public async Task<IActionResult> Reset(string menuCode, CancellationToken token)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, token);
        if (CompanyId <= 0 || UserId <= 0 || !await Can(db,"10010","VIEW",token) ||
            !await Can(db,"10004","EDIT",token) || !await Can(db,menuCode,"VIEW",token)) return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,token);
        await using var q = new SqlCommand("IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WITH(UPDLOCK,HOLDLOCK) WHERE MenuCode=@menu AND IsActive=1 AND AllowDataAccessSettings=1) THROW 54210,N'Menu does not allow data access settings.',1; DELETE FROM dbo.TDSTMenuDataAccessPolicy WHERE CompanyID=@company AND MenuCode=@menu; UPDATE dbo.TDSTMenuDataAccessAudit SET UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@company AND MenuCode=@menu; IF @@ROWCOUNT=0 INSERT dbo.TDSTMenuDataAccessAudit(CompanyID,MenuCode,UpdateBy,UpdateDate) VALUES(@company,@menu,@user,SYSUTCDATETIME());",db,tx);
        q.Parameters.AddWithValue("@company",CompanyId);q.Parameters.AddWithValue("@menu",menuCode);
        q.Parameters.AddWithValue("@user",UserId);
        try { await q.ExecuteNonQueryAsync(token); await tx.CommitAsync(token); }
        catch(SqlException ex) when(ex.Number==54210) { return BadRequest(new { message="เมนูนี้ไม่รองรับการกำหนดการเข้าถึงข้อมูล" }); }
        return Ok(new { reset=true });
    }
}
