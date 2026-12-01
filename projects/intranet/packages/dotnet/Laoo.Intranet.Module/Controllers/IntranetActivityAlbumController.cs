using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooIntranetModule.Controllers;
public sealed partial class IntranetController
{
    [HttpGet("approvals/{id:long}/album")]
    public Task<IActionResult> ApprovalAlbum(long id, CancellationToken token) => ReadApprovalAlbum(id, null, token);

    [HttpGet("approvals/{id:long}/album/{imageId:long}")]
    public Task<IActionResult> ApprovalAlbumImage(long id, long imageId, CancellationToken token) => ReadApprovalAlbum(id, imageId, token);

    async Task<IActionResult> ReadApprovalAlbum(long id, long? imageId, CancellationToken token)
    {
        if (!Scope(out var company, out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c, "43003", "VIEW", token)) return Forbid();
        var employee = await CurrentEmployee(c, company, user, token);
        var admin = await IsCompanyAdmin(c, company, user, token);
        if (!admin && !await ApproverPermission(c, company, employee, token)) return Forbid();
        var projection = imageId is null ? "a.ActivityAlbumImageID id" : "a.ActivityAlbumImageID id,a.ImageData imageData";
        await using var q = new SqlCommand($"""
SELECT {projection}
FROM dbo.TDINActivityAlbumImage a JOIN dbo.TDINContent c ON c.CompanyID=a.CompanyID AND c.ContentID=a.ContentID
WHERE c.CompanyID=@co AND c.ContentID=@id AND c.IsActive=1 AND c.ContentTypeCode=N'ACTIVITY'
 AND c.StatusCode IN(N'PENDING_APPROVAL',N'RETURNED',N'PUBLISHED') AND (@admin=1 OR c.ApproverEmployeeID=@employee OR (c.ApproverEmployeeID IS NULL AND (c.StatusCode=N'PENDING_APPROVAL' OR EXISTS (SELECT 1 FROM dbo.TDINContentApprovalHistory h WHERE h.CompanyID=c.CompanyID AND h.ContentID=c.ContentID AND h.ActionBy=@user))))
 AND (@image IS NULL OR a.ActivityAlbumImageID=@image)
ORDER BY a.ActivityAlbumImageID;
""", c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@image",SqlDbType.BigInt,imageId);
        P(q,"@admin",SqlDbType.Bit,admin); P(q,"@employee",SqlDbType.BigInt,employee); P(q,"@user",SqlDbType.BigInt,user);
        var rows = await Rows(q, token);
        if (imageId is not null) return rows.Count == 0 ? NotFound() : Ok(rows[0]);
        return Ok(new { items = rows.Select(r => new { id = r["id"] }) });
    }
    [HttpGet("home/{id:long}/album")]
    public async Task<IActionResult> PublishedActivityAlbum(long id, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c=await Open(token);
        if (!await Can(c,"43004","VIEW",token)) return Forbid();
        await using var q=new SqlCommand("""
SELECT a.ActivityAlbumImageID id FROM dbo.TDINActivityAlbumImage a
JOIN dbo.TDINContent c ON c.CompanyID=a.CompanyID AND c.ContentID=a.ContentID
JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=c.CompanyID
WHERE a.CompanyID=@co AND a.ContentID=@id
 AND c.IsActive=1 AND c.IsDisplayed=1 AND c.ContentTypeCode=N'ACTIVITY' AND c.TargetMode=N'ALL'
 AND c.StatusCode=N'PUBLISHED' AND c.PublishAt<=SYSUTCDATETIME() AND (c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME())
ORDER BY a.ActivityAlbumImageID;
""",c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id);
        return Ok(new { items=await Rows(q,token) });
    }
    [HttpGet("home/{id:long}/album/{imageId:long}")]
    public async Task<IActionResult> PublishedActivityAlbumImage(long id,long imageId,CancellationToken token)
    {
        if (!Scope(out var company,out _)) return Forbid();
        await using var c=await Open(token);
        if (!await Can(c,"43004","VIEW",token)) return Forbid();
        await using var q=new SqlCommand("""
SELECT a.ImageData FROM dbo.TDINActivityAlbumImage a
JOIN dbo.TDINContent c ON c.CompanyID=a.CompanyID AND c.ContentID=a.ContentID
JOIN dbo.TDSTCompanySetupSystemIntranet cfg ON cfg.CompanyID=c.CompanyID
WHERE a.CompanyID=@co AND a.ContentID=@id AND a.ActivityAlbumImageID=@image
 AND c.IsActive=1 AND c.IsDisplayed=1
 AND c.ContentTypeCode=N'ACTIVITY' AND c.TargetMode=N'ALL' AND c.StatusCode=N'PUBLISHED'
 AND c.PublishAt<=SYSUTCDATETIME() AND (c.ExpireAt IS NULL OR c.ExpireAt>SYSUTCDATETIME());
""",c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@image",SqlDbType.BigInt,imageId);
        var data=await q.ExecuteScalarAsync(token) as byte[];
        return data is null ? NotFound() : Ok(new { imageData=Convert.ToBase64String(data) });
    }
    [HttpGet("contents/{id:long}/album")]
    public async Task<IActionResult> ActivityAlbum(long id, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c,"43002","VIEW",token)) return Forbid();
        await using var q = new SqlCommand("SELECT a.ActivityAlbumImageID id FROM dbo.TDINActivityAlbumImage a JOIN dbo.TDINContent c ON c.ContentID=a.ContentID AND c.CompanyID=a.CompanyID WHERE a.CompanyID=@co AND a.ContentID=@id AND c.ContentTypeCode=N'ACTIVITY' AND c.IsActive=1 ORDER BY a.ActivityAlbumImageID",c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id);
        return Ok(new { items = await Rows(q,token) });
    }
    [HttpGet("contents/{id:long}/album/{imageId:long}")]
    public async Task<IActionResult> ActivityAlbumImage(long id, long imageId, CancellationToken token)
    {
        if (!Scope(out var company, out _)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c,"43002","VIEW",token)) return Forbid();
        await using var q = new SqlCommand("SELECT a.ImageData FROM dbo.TDINActivityAlbumImage a JOIN dbo.TDINContent c ON c.ContentID=a.ContentID AND c.CompanyID=a.CompanyID WHERE a.CompanyID=@co AND a.ContentID=@id AND a.ActivityAlbumImageID=@image AND c.IsActive=1 AND c.ContentTypeCode=N'ACTIVITY'",c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@image",SqlDbType.BigInt,imageId);
        var data = await q.ExecuteScalarAsync(token) as byte[];
        return data is null ? NotFound() : Ok(new { imageData = Convert.ToBase64String(data) });
    }
    [HttpPost("contents/{id:long}/album")]
    public async Task<IActionResult> AddActivityAlbumImage(long id, ActivityAlbumImageInput input, CancellationToken token)
    {
        if (!Scope(out var company,out var user)) return Forbid();
        await using var c = await Open(token);
        if (!await Can(c,"43002","EDIT",token) && !await Can(c,"43002","CREATE",token)) return Forbid();
        if (string.IsNullOrEmpty(input.ImageData) || input.ImageData.Length > 13981016) return Bad("รูปอัลบั้มไม่ถูกต้อง","เลือกรูป JPG หรือ PNG ตามขนาดที่กำหนด");
        byte[] image; try { image=Convert.FromBase64String(input.ImageData); } catch (FormatException) { return Bad("รูปอัลบั้มไม่ถูกต้อง","กรุณาเลือกรูปใหม่"); }
        await using var q = new SqlCommand("""
DECLARE @limit int=(SELECT ActivityImageMaxMb FROM dbo.TDSTCompanySetupSystemIntranet WHERE CompanyID=@co);
IF @limit IS NULL OR DATALENGTH(@image)>@limit*1048576 THROW 54320,N'รูปมีขนาดเกินที่กำหนด',1;
INSERT dbo.TDINActivityAlbumImage(CompanyID,ContentID,ImageData,CreateBy)
OUTPUT INSERTED.ActivityAlbumImageID
SELECT @co,ContentID,@image,@user FROM dbo.TDINContent WHERE CompanyID=@co AND ContentID=@id AND CreateBy=@user AND ContentTypeCode=N'ACTIVITY' AND StatusCode IN(N'DRAFT',N'RETURNED') AND IsActive=1;
""",c);
        if (!(image.Length>=3 && image[0]==255 && image[1]==216 && image[2]==255 || image.Length>=8 && image.AsSpan(0,8).SequenceEqual(new byte[]{137,80,78,71,13,10,26,10}))) return Bad("รูปอัลบั้มไม่ถูกต้อง","รองรับเฉพาะ JPG หรือ PNG");
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@user",SqlDbType.BigInt,user); P(q,"@image",SqlDbType.VarBinary,image,-1);
        try { var result=await q.ExecuteScalarAsync(token); return result is null ? Conflict(new { message="เพิ่มรูปไม่ได้",description="เพิ่มรูปได้เฉพาะฉบับร่างกิจกรรมของผู้สร้าง" }) : Ok(new { id=Convert.ToInt64(result) }); }
        catch (SqlException e) when (e.Number==54320) { return Bad("รูปอัลบั้มมีขนาดเกินกำหนด","กรุณาเลือกรูปตามขนาดที่ตั้งค่าไว้"); }
    }
    [HttpDelete("contents/{id:long}/album/{imageId:long}")]
    public async Task<IActionResult> DeleteActivityAlbumImage(long id,long imageId,CancellationToken token)
    {
        if (!Scope(out var company,out var user)) return Forbid();
        await using var c=await Open(token);
        if (!await Can(c,"43002","EDIT",token)) return Forbid();
        await using var q=new SqlCommand("DELETE a FROM dbo.TDINActivityAlbumImage a JOIN dbo.TDINContent c ON c.CompanyID=a.CompanyID AND c.ContentID=a.ContentID WHERE a.CompanyID=@co AND a.ContentID=@id AND a.ActivityAlbumImageID=@image AND c.CreateBy=@user AND c.ContentTypeCode=N'ACTIVITY' AND c.StatusCode IN(N'DRAFT',N'RETURNED') AND c.IsActive=1",c);
        P(q,"@co",SqlDbType.BigInt,company); P(q,"@id",SqlDbType.BigInt,id); P(q,"@image",SqlDbType.BigInt,imageId); P(q,"@user",SqlDbType.BigInt,user);
        return await q.ExecuteNonQueryAsync(token)==1 ? NoContent() : Conflict(new { message="ลบรูปไม่ได้",description="รายการถูกแก้ไขหรือไม่ใช่ฉบับร่างของผู้สร้าง กรุณาโหลดใหม่" });
    }
}
public sealed record ActivityAlbumImageInput(string ImageData);
