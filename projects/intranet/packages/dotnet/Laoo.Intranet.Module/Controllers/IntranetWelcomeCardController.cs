using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooIntranetModule.Controllers;

public sealed partial class IntranetController
{
    [HttpGet("welcome-cards")]
    public async Task<IActionResult> WelcomeCards(string? search, string? month, int? year, long? divisionId, long? departmentId, int page = 1, int pageSize = 10, CancellationToken token = default)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43008", "VIEW", token)) return Forbid();
        int? monthNumber = null;
        if (!string.IsNullOrEmpty(month) && month != "none") {
            if (!int.TryParse(month, out var parsed) || parsed is < 1 or > 12) return BadRequest();
            monthNumber = parsed;
        }
        page = Math.Max(page, 1); pageSize = Math.Clamp(pageSize, 1, 100);
        const string from = """
FROM dbo.TDADEmployee e
LEFT JOIN dbo.TDINWelcomeCard b ON b.CompanyID=e.CompanyID AND b.EmployeeID=e.EmployeeID
LEFT JOIN dbo.TDADOrganizationUnit dv ON dv.CompanyID=e.CompanyID AND dv.OrgUnitID=e.DivisionOrgUnitID
LEFT JOIN dbo.TDADOrganizationUnit dp ON dp.CompanyID=e.CompanyID AND dp.OrgUnitID=e.DepartmentOrgUnitID
LEFT JOIN dbo.TDSTMaster pos ON pos.OwnerType=N'C' AND ISNULL(pos.OwnerPartnerID,0)=0 AND pos.OwnerCompanyID=e.CompanyID AND pos.MasterGroupCode=N'008' AND pos.MasterCode=e.PositionCode
WHERE e.CompanyID=@co AND e.IsActive=1
 AND (@search IS NULL OR e.EmployeeCode LIKE N'%'+@search+N'%' OR e.FullName LIKE N'%'+@search+N'%' OR e.NickName LIKE N'%'+@search+N'%')
 AND (@division IS NULL OR e.DivisionOrgUnitID=@division) AND (@department IS NULL OR e.DepartmentOrgUnitID=@department)
 AND (@month IS NULL OR MONTH(e.StartWorkDate)=@month) AND (@year IS NULL OR YEAR(e.StartWorkDate)=@year)
""";
        var sql = $"""
SELECT e.EmployeeID id,e.EmployeeCode code,e.FullName name,e.NickName nickname,e.DivisionOrgUnitID divisionId,dv.NameTH division,e.DepartmentOrgUnitID departmentId,dp.NameTH department,pos.Name position,CONVERT(varchar(10),e.StartWorkDate,23) startDate,CASE WHEN b.PhotoData IS NULL THEN CAST(0 AS bit) ELSE CAST(1 AS bit) END hasPhoto
{from} ORDER BY e.EmployeeCode,e.EmployeeID OFFSET @offset ROWS FETCH NEXT @take ROWS ONLY;
SELECT COUNT(*) total {from};
SELECT DISTINCT dv.OrgUnitID id,dv.NameTH name FROM dbo.TDADEmployee e JOIN dbo.TDADOrganizationUnit dv ON dv.CompanyID=e.CompanyID AND dv.OrgUnitID=e.DivisionOrgUnitID WHERE e.CompanyID=@co AND e.IsActive=1 ORDER BY dv.NameTH;
SELECT DISTINCT dp.OrgUnitID id,dp.NameTH name,e.DivisionOrgUnitID divisionId FROM dbo.TDADEmployee e JOIN dbo.TDADOrganizationUnit dp ON dp.CompanyID=e.CompanyID AND dp.OrgUnitID=e.DepartmentOrgUnitID WHERE e.CompanyID=@co AND e.IsActive=1 ORDER BY dp.NameTH;
""";
        await using var q = new SqlCommand(sql, c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@search",SqlDbType.NVarChar,Clean(search),200);
        P(q,"@division",SqlDbType.BigInt,divisionId); P(q,"@department",SqlDbType.BigInt,departmentId);
        P(q,"@month",SqlDbType.Int,monthNumber); P(q,"@year",SqlDbType.Int,year);
        P(q,"@offset",SqlDbType.Int,(page-1)*pageSize); P(q,"@take",SqlDbType.Int,pageSize);
        var result=await Multi(q,token,["items","count","divisions","departments"]);
        result["total"]=((List<Dictionary<string,object?>>)result["count"]).FirstOrDefault()?.GetValueOrDefault("total") ?? 0;
        return Ok(result);
    }

    [HttpGet("welcome-cards/{id:long}")]
    public async Task<IActionResult> WelcomeCard(long id, CancellationToken token)
    {
        if (!Scope(out var company,out _)) return Forbid();
        await using var c=await Open(token);
        if (!await Can(c,"43008","VIEW",token)) return Forbid();
        await using var q=new SqlCommand("SELECT b.PhotoData photo FROM dbo.TDADEmployee e LEFT JOIN dbo.TDINWelcomeCard b ON b.CompanyID=e.CompanyID AND b.EmployeeID=e.EmployeeID WHERE e.CompanyID=@co AND e.EmployeeID=@id AND e.IsActive=1",c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id);
        await using var reader=await q.ExecuteReaderAsync(token);
        if (!await reader.ReadAsync(token)) return NotFound();
        return Ok(new { photo=reader.IsDBNull(0)?null:Convert.ToBase64String((byte[])reader[0]) });
    }

    [HttpPut("welcome-cards/{id:long}")]
    public async Task<IActionResult> SaveWelcomeCard(long id, WelcomeCardInput input, CancellationToken token)
    {
        if (!Scope(out var company,out var user)) return Forbid();
        byte[]? photo=null;
        if (!string.IsNullOrEmpty(input.Photo)) {
            if (input.Photo.Length > 4194304) return BadRequest(new { message="Image too large" });
            try { photo=Convert.FromBase64String(input.Photo); } catch(FormatException) { return BadRequest(new { message="Invalid image" }); }
            if (photo.Length > 3145728 || !(photo.Length>=3 && photo[0]==0xff && photo[1]==0xd8 && photo[2]==0xff || photo.Length>=8 && photo.AsSpan(0,8).SequenceEqual(new byte[]{137,80,78,71,13,10,26,10}) || photo.Length>=12 && System.Text.Encoding.ASCII.GetString(photo,0,4)=="RIFF" && System.Text.Encoding.ASCII.GetString(photo,8,4)=="WEBP")) return BadRequest(new { message="Invalid image" });
        }
        await using var c=await Open(token);
        if (!await Can(c,"43008","EDIT",token)) return Forbid();
        await using var tx = (SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDADEmployee WHERE CompanyID=@co AND EmployeeID=@id AND IsActive=1) BEGIN SELECT 0; RETURN; END;
UPDATE dbo.TDINWelcomeCard SET PhotoData=@photo,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@co AND EmployeeID=@id;
IF @@ROWCOUNT=0 INSERT dbo.TDINWelcomeCard(CompanyID,EmployeeID,PhotoData,UpdateBy) VALUES(@co,@id,@photo,@user);
SELECT 1;
""",c,tx);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@photo",SqlDbType.VarBinary,photo,-1); P(q,"@user",SqlDbType.BigInt,user);
        var saved = Convert.ToInt32(await q.ExecuteScalarAsync(token)) == 1;
        await tx.CommitAsync(token);
        return saved ? NoContent() : NotFound();
    }
}

public sealed record WelcomeCardInput(string? Photo);
