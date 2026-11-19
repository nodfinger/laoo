using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooIntranetModule.Controllers;

public sealed partial class IntranetController
{
    [HttpGet("annual-holidays")]
    public async Task<IActionResult> AnnualHolidays(string? search, long? branchId, int page = 1, int pageSize = 10, CancellationToken token = default)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await CanIntranetMenu(c, "43006", "VIEW", token)) return Forbid();
        page = Math.Max(1, page); pageSize = Math.Clamp(pageSize, 1, 100);
        await using var q = new SqlCommand("""
SELECT h.AnnualHolidayID id,CONCAT(N'H',FORMAT(h.AnnualHolidayID,'000000')) code,h.BranchID branchId,
 COALESCE(b.BranchNameTH,N'ทุกสาขา') branchName,h.HolidayDate holidayDate,h.HolidayName holidayName,h.IsActive isActive,CONVERT(varchar(16),CONVERT(binary(8),h.RowVersion),2) rowVersion
FROM dbo.TDINAnnualHoliday h LEFT JOIN dbo.TDADBranch b ON b.CompanyID=h.CompanyID AND b.BranchID=h.BranchID
WHERE h.CompanyID=@co AND (@branch IS NULL OR h.BranchID=@branch OR h.BranchID IS NULL)
 AND (@search IS NULL OR h.HolidayName LIKE N'%'+@search+N'%' OR CONCAT(N'H',FORMAT(h.AnnualHolidayID,'000000')) LIKE N'%'+@search+N'%')
ORDER BY h.HolidayDate DESC,h.AnnualHolidayID DESC OFFSET @offset ROWS FETCH NEXT @take ROWS ONLY;
SELECT COUNT(*) total FROM dbo.TDINAnnualHoliday h WHERE h.CompanyID=@co AND (@branch IS NULL OR h.BranchID=@branch OR h.BranchID IS NULL)
 AND (@search IS NULL OR h.HolidayName LIKE N'%'+@search+N'%' OR CONCAT(N'H',FORMAT(h.AnnualHolidayID,'000000')) LIKE N'%'+@search+N'%');
SELECT BranchID id,BranchNameTH name FROM dbo.TDADBranch WHERE CompanyID=@co AND IsActive=1 ORDER BY BranchCode;
""", c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@branch",SqlDbType.BigInt,branchId); P(q,"@search",SqlDbType.NVarChar,Clean(search),200); P(q,"@offset",SqlDbType.Int,(page-1)*pageSize); P(q,"@take",SqlDbType.Int,pageSize);
        var data = await Multi(q, token, ["items", "count", "branches"]);
        var counts = (List<Dictionary<string, object?>>)data["count"];
        data["total"] = counts.FirstOrDefault()?.GetValueOrDefault("total") ?? 0;
        return Ok(data);
    }

    [HttpPost("annual-holidays")]
    public Task<IActionResult> CreateHoliday(AnnualHolidayInput input, CancellationToken token) => SaveHoliday(null, input, token);
    [HttpPut("annual-holidays/{id:long}")]
    public Task<IActionResult> EditHoliday(long id, AnnualHolidayInput input, CancellationToken token) => SaveHoliday(id, input, token);

    async Task<IActionResult> SaveHoliday(long? id, AnnualHolidayInput input, CancellationToken token)
    {
        if (string.IsNullOrWhiteSpace(input.HolidayName) || input.HolidayName.Trim().Length > 200 || input.HolidayDate == default)
            return Bad("ข้อมูลวันหยุดไม่ถูกต้อง", "กรุณาระบุชื่อไม่เกิน 200 ตัวอักษรและวันที่วันหยุด");
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await CanIntranetMenu(c, "43006", id is null ? "CREATE" : "EDIT", token)) return Forbid();
        if (input.BranchId is long branch)
        {
            await using var check = new SqlCommand("SELECT COUNT(*) FROM dbo.TDADBranch WHERE CompanyID=@co AND BranchID=@branch AND IsActive=1", c);
            P(check,"@co",SqlDbType.BigInt,company); P(check,"@branch",SqlDbType.BigInt,branch);
            if (Convert.ToInt32(await check.ExecuteScalarAsync(token)) != 1) return Bad("สาขาไม่ถูกต้อง", "กรุณาเลือกสาขาที่เปิดใช้งานในบริษัท");
        }
        if (id is not null && (input.RowVersion is null || input.RowVersion.Length != 16 || !input.RowVersion.All(Uri.IsHexDigit))) return Bad("ข้อมูลไม่สมบูรณ์", "กรุณาโหลดรายการใหม่ก่อนแก้ไข");
        var sql = id is null ? "INSERT dbo.TDINAnnualHoliday(CompanyID,BranchID,HolidayDate,HolidayName,IsActive,CreateBy) VALUES(@co,@branch,@date,@name,@active,@user); SELECT CAST(SCOPE_IDENTITY() AS bigint);" :
            "UPDATE dbo.TDINAnnualHoliday SET BranchID=@branch,HolidayDate=@date,HolidayName=@name,IsActive=@active,UpdateBy=@user,UpdateDate=SYSUTCDATETIME() WHERE CompanyID=@co AND AnnualHolidayID=@id AND RowVersion=CONVERT(binary(8),@version,2); SELECT @@ROWCOUNT;";
        await using var q = new SqlCommand(sql, c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@user",SqlDbType.BigInt,user); P(q,"@branch",SqlDbType.BigInt,input.BranchId); P(q,"@date",SqlDbType.Date,input.HolidayDate.ToDateTime(TimeOnly.MinValue)); P(q,"@name",SqlDbType.NVarChar,input.HolidayName.Trim(),200); P(q,"@active",SqlDbType.Bit,input.IsActive);
        if (id is not null) { P(q,"@id",SqlDbType.BigInt,id); P(q,"@version",SqlDbType.VarChar,input.RowVersion,16); }
        var result = Convert.ToInt64(await q.ExecuteScalarAsync(token));
        if (id is not null && result == 0) return Conflict(new { message = "บันทึกวันหยุดไม่ได้", description = "ข้อมูลถูกแก้ไขหรือลบแล้ว กรุณาโหลดรายการใหม่" });
        return Ok(new { id = id ?? result });
    }

    [HttpDelete("annual-holidays/{id:long}")]
    public async Task<IActionResult> DeleteHoliday(long id, string? rowVersion, CancellationToken token)
    {
        if (rowVersion is null || rowVersion.Length != 16 || !rowVersion.All(Uri.IsHexDigit)) return Bad("ลบวันหยุดไม่ได้", "กรุณาโหลดรายการใหม่ก่อนลบ");
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await CanIntranetMenu(c,"43006","DELETE",token)) return Forbid();
        await using var q = new SqlCommand("DELETE dbo.TDINAnnualHoliday WHERE CompanyID=@co AND AnnualHolidayID=@id AND RowVersion=CONVERT(binary(8),@version,2)",c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@version",SqlDbType.VarChar,rowVersion,16);
        return await q.ExecuteNonQueryAsync(token) == 1 ? Ok() : Conflict(new { message = "ลบวันหยุดไม่ได้", description = "ข้อมูลถูกแก้ไขหรือลบแล้ว กรุณาโหลดรายการใหม่" });
    }
}

public sealed record AnnualHolidayInput(long? BranchId, DateOnly HolidayDate, string HolidayName, bool IsActive, string? RowVersion);
