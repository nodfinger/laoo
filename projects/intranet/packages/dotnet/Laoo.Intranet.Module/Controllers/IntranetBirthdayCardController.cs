using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooIntranetModule.Controllers;

public sealed partial class IntranetController
{
    [HttpGet("birthday-cards")]
    public async Task<IActionResult> BirthdayCards(string? search, string? month, long? divisionId, long? departmentId, int page = 1, int pageSize = 10, CancellationToken token = default)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43007", "VIEW", token)) return Forbid();
        int? monthNumber = null;
        if (!string.IsNullOrEmpty(month) && month != "none") {
            if (!int.TryParse(month, out var parsed) || parsed is < 1 or > 12) return BadRequest();
            monthNumber = parsed;
        }
        page = Math.Max(page, 1); pageSize = Math.Clamp(pageSize, 1, 100);
        const string from = """
FROM dbo.TDADEmployee e
LEFT JOIN dbo.TDINBirthdayCard b ON b.CompanyID=e.CompanyID AND b.EmployeeID=e.EmployeeID
LEFT JOIN dbo.TDADOrganizationUnit dv ON dv.CompanyID=e.CompanyID AND dv.OrgUnitID=e.DivisionOrgUnitID
LEFT JOIN dbo.TDADOrganizationUnit dp ON dp.CompanyID=e.CompanyID AND dp.OrgUnitID=e.DepartmentOrgUnitID
LEFT JOIN dbo.TDSTMaster pos ON pos.OwnerType=N'C' AND ISNULL(pos.OwnerPartnerID,0)=0 AND pos.OwnerCompanyID=e.CompanyID AND pos.MasterGroupCode=N'008' AND pos.MasterCode=e.PositionCode
WHERE e.CompanyID=@co AND e.IsActive=1
 AND (@search IS NULL OR e.EmployeeCode LIKE N'%'+@search+N'%' OR e.FullName LIKE N'%'+@search+N'%' OR e.NickName LIKE N'%'+@search+N'%')
 AND (@division IS NULL OR e.DivisionOrgUnitID=@division) AND (@department IS NULL OR e.DepartmentOrgUnitID=@department)
 AND (@month IS NULL OR b.BirthMonth=@month) AND (@none=0 OR b.BirthMonth IS NULL)
""";
        var sql = $"""
SELECT e.EmployeeID id,e.EmployeeCode code,e.FullName name,e.NickName nickname,e.DivisionOrgUnitID divisionId,dv.NameTH division,e.DepartmentOrgUnitID departmentId,dp.NameTH department,pos.Name position,b.BirthDay day,b.BirthMonth month,CASE WHEN b.PhotoData IS NULL THEN CAST(0 AS bit) ELSE CAST(1 AS bit) END hasPhoto
{from} ORDER BY e.EmployeeCode,e.EmployeeID OFFSET @offset ROWS FETCH NEXT @take ROWS ONLY;
SELECT COUNT(*) total {from};
SELECT DISTINCT dv.OrgUnitID id,dv.NameTH name FROM dbo.TDADEmployee e JOIN dbo.TDADOrganizationUnit dv ON dv.CompanyID=e.CompanyID AND dv.OrgUnitID=e.DivisionOrgUnitID WHERE e.CompanyID=@co AND e.IsActive=1 ORDER BY dv.NameTH;
SELECT DISTINCT dp.OrgUnitID id,dp.NameTH name,e.DivisionOrgUnitID divisionId FROM dbo.TDADEmployee e JOIN dbo.TDADOrganizationUnit dp ON dp.CompanyID=e.CompanyID AND dp.OrgUnitID=e.DepartmentOrgUnitID WHERE e.CompanyID=@co AND e.IsActive=1 ORDER BY dp.NameTH;
""";
        await using var q = new SqlCommand(sql, c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@search",SqlDbType.NVarChar,Clean(search),200);
        P(q,"@division",SqlDbType.BigInt,divisionId); P(q,"@department",SqlDbType.BigInt,departmentId);
        P(q,"@month",SqlDbType.Int,monthNumber); P(q,"@none",SqlDbType.Bit,month == "none");
        P(q,"@offset",SqlDbType.Int,(page-1)*pageSize); P(q,"@take",SqlDbType.Int,pageSize);
        var result=await Multi(q,token,["items","count","divisions","departments"]);
        result["total"]=((List<Dictionary<string,object?>>)result["count"]).FirstOrDefault()?.GetValueOrDefault("total") ?? 0;
        return Ok(result);
    }

    [HttpGet("birthday-cards/{id:long}")]
    public async Task<IActionResult> BirthdayCard(long id, CancellationToken token)
    {
        if (!Scope(out var company,out _)) return Forbid();
        await using var c=await Open(token);
        if (!await Can(c,"43007","VIEW",token)) return Forbid();
        await using var q=new SqlCommand("SELECT b.BirthDay day,b.BirthMonth month,b.PhotoData photo FROM dbo.TDADEmployee e LEFT JOIN dbo.TDINBirthdayCard b ON b.CompanyID=e.CompanyID AND b.EmployeeID=e.EmployeeID WHERE e.CompanyID=@co AND e.EmployeeID=@id AND e.IsActive=1",c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id);
        await using var reader=await q.ExecuteReaderAsync(token);
        if (!await reader.ReadAsync(token)) return NotFound();
        return Ok(new { day=reader.IsDBNull(0)?(int?)null:reader.GetByte(0), month=reader.IsDBNull(1)?(int?)null:reader.GetByte(1), photo=reader.IsDBNull(2)?null:Convert.ToBase64String((byte[])reader[2]) });
    }

    [HttpPut("birthday-cards/{id:long}")]
    public async Task<IActionResult> SaveBirthdayCard(long id, BirthdayCardInput input, CancellationToken token)
    {
        if (!Scope(out var company,out var user)) return Forbid();
        if (input.Day.HasValue != input.Month.HasValue || (input.Month is int month && (month is < 1 or > 12 || input.Day is not int day || day < 1 || day > DateTime.DaysInMonth(2000,month)))) return BadRequest(new { message="Invalid birthday" });
        byte[]? photo=null;
        if (!string.IsNullOrEmpty(input.Photo)) {
            if (input.Photo.Length > 4194304) return BadRequest(new { message="Image too large" });
            try { photo=Convert.FromBase64String(input.Photo); } catch(FormatException) { return BadRequest(new { message="Invalid image" }); }
            if (photo.Length > 3145728 || !(photo.Length>=3 && photo[0]==0xff && photo[1]==0xd8 && photo[2]==0xff || photo.Length>=8 && photo.AsSpan(0,8).SequenceEqual(new byte[]{137,80,78,71,13,10,26,10}) || photo.Length>=12 && System.Text.Encoding.ASCII.GetString(photo,0,4)=="RIFF" && System.Text.Encoding.ASCII.GetString(photo,8,4)=="WEBP")) return BadRequest(new { message="Invalid image" });
        }
        await using var c=await Open(token);
        if (!await Can(c,"43007","EDIT",token)) return Forbid();
        await using var tx = (SqlTransaction)await c.BeginTransactionAsync(IsolationLevel.Serializable, token);
        await using var q=new SqlCommand("""
IF NOT EXISTS(SELECT 1 FROM dbo.TDADEmployee WHERE CompanyID=@co AND EmployeeID=@id AND IsActive=1) BEGIN SELECT 0; RETURN; END;
UPDATE dbo.TDINBirthdayCard SET BirthDay=@day,BirthMonth=@month,PhotoData=@photo,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@co AND EmployeeID=@id;
IF @@ROWCOUNT=0 INSERT dbo.TDINBirthdayCard(CompanyID,EmployeeID,BirthDay,BirthMonth,PhotoData,UpdateBy) VALUES(@co,@id,@day,@month,@photo,@user);
SELECT 1;
""",c,tx);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@day",SqlDbType.TinyInt,input.Day); P(q,"@month",SqlDbType.TinyInt,input.Month); P(q,"@photo",SqlDbType.VarBinary,photo,-1); P(q,"@user",SqlDbType.BigInt,user);
        var saved = Convert.ToInt32(await q.ExecuteScalarAsync(token)) == 1;
        await tx.CommitAsync(token);
        return saved ? NoContent() : NotFound();
    }
}

public sealed record BirthdayCardInput(int? Day, int? Month, string? Photo);
