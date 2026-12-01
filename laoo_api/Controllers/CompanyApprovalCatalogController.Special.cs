using System.Data;
using LaooApi.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

public sealed partial class CompanyApprovalCatalogController
{
    public sealed record SpecialSegmentInput(string Type, int? LevelsUp, string Condition, List<string>? Positions, List<long>? Employees);
    public sealed record SpecialInput(List<SpecialSegmentInput> Segments);

    [HttpGet("{code}/special")]
    public async Task<IActionResult> GetSpecial(string code, CancellationToken ct)
    {
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (!await Can(db, "VIEW", ct)) return Forbid();
        await using (var exists = new SqlCommand("SELECT COUNT(*) FROM dbo.TDSTApprovalPatternCatalog WHERE CompanyID=@company AND PatternCode=@code", db))
        {
            exists.Parameters.AddWithValue("@company", CompanyId);
            exists.Parameters.AddWithValue("@code", code);
            if (Convert.ToInt32(await exists.ExecuteScalarAsync(ct)) != 1) return NotFound();
        }
        await using var query = new SqlCommand("""
SELECT SegmentNo,SegmentType,LevelsUp,ApprovalCondition FROM dbo.TDSTSpecialApprovalSegment
 WHERE CompanyID=@company AND PatternCode=@code ORDER BY SegmentNo;
SELECT SegmentNo,PositionCode FROM dbo.TDSTSpecialApprovalPosition
 WHERE CompanyID=@company AND PatternCode=@code ORDER BY SegmentNo,ItemOrder;
SELECT SegmentNo,EmployeeID FROM dbo.TDSTSpecialApprovalEmployee
 WHERE CompanyID=@company AND PatternCode=@code ORDER BY SegmentNo,ItemOrder;
SELECT E.EmployeeID,E.FullName,COALESCE(E.NickName,N''),COALESCE(D.NameTH,N'')
 FROM dbo.TDADEmployee E LEFT JOIN dbo.TDADOrganizationUnit D ON D.CompanyID=E.CompanyID AND D.OrgUnitID=E.DepartmentOrgUnitID
 WHERE E.CompanyID=@company AND E.IsActive=1 ORDER BY E.FullName,E.EmployeeID;
""", db);
        query.Parameters.AddWithValue("@company", CompanyId);
        query.Parameters.AddWithValue("@code", code);
        var segments = new List<SpecialSegmentResult>();
        await using var reader = await query.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct))
            segments.Add(new(reader.GetInt32(0),reader.GetString(1),reader.IsDBNull(2)?null:reader.GetInt32(2),reader.GetString(3),[],[]));
        await reader.NextResultAsync(ct);
        while (await reader.ReadAsync(ct)) segments.Single(s => s.Number==reader.GetInt32(0)).Positions.Add(reader.GetString(1));
        await reader.NextResultAsync(ct);
        while (await reader.ReadAsync(ct)) segments.Single(s => s.Number==reader.GetInt32(0)).Employees.Add(reader.GetInt64(1));
        await reader.NextResultAsync(ct);
        var employees = new List<object>();
        while (await reader.ReadAsync(ct)) employees.Add(new { id=reader.GetInt64(0),name=reader.GetString(1),nickname=reader.GetString(2),department=reader.GetString(3) });
        return Ok(new { segments, employees });
    }

    private sealed record SpecialSegmentResult(int Number,string Type,int? LevelsUp,string Condition,List<string> Positions,List<long> Employees);

    [HttpPut("{code}/special")]
    public async Task<IActionResult> SaveSpecial(string code, SpecialInput input, CancellationToken ct)
    {
        if (input?.Segments is null || input.Segments.Count==0 || input.Segments.Count>100 ||
            input.Segments.Any(s => s is null || s.Condition is not ("ANY" or "ALL") ||
                (s.Type=="LEVEL" ? s.LevelsUp is null or <=0 || s.LevelsUp>50 :
                 s.Type=="POSITION" ? s.LevelsUp is not null || s.Positions is null || s.Positions.Count==0 || s.Positions.Any(string.IsNullOrWhiteSpace) :
                 s.Type=="EMPLOYEE" ? s.LevelsUp is not null || s.Employees is null || s.Employees.Count==0 || s.Employees.Any(id=>id<=0) : true)))
            return BadRequest(new { message="กรุณาระบุแต่ละลำดับให้ครบถ้วน" });
        var positionCodes = input.Segments.Where(s=>s.Type=="POSITION").SelectMany(s=>s.Positions!).Select(s=>s.Trim()).ToArray();
        var employeeIds = input.Segments.Where(s=>s.Type=="EMPLOYEE").SelectMany(s=>s.Employees!).ToArray();
        try
        {
            SpecialApprovalPlan.Validate(input.Segments.Select(s => new SpecialApprovalPlan.Segment(
                s.Type switch { "LEVEL" => SpecialApprovalPlan.Kind.Level, "POSITION" => SpecialApprovalPlan.Kind.Position, _ => SpecialApprovalPlan.Kind.Employee },
                s.LevelsUp, s.Condition, s.Positions ?? [], s.Employees ?? [])).ToArray());
        }
        catch (ArgumentException ex) { return BadRequest(new { message = ex.Message }); }
        await using var db = await RegistryControllerSupport.Open(configuration, ct);
        if (!await Can(db, "EDIT", ct)) return Forbid();
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        await using (var exists = new SqlCommand("SELECT COUNT(*) FROM dbo.TDSTApprovalPatternCatalog WITH(UPDLOCK,HOLDLOCK) WHERE CompanyID=@company AND PatternCode=@code",db,tx))
        {
            exists.Parameters.AddWithValue("@company",CompanyId); exists.Parameters.AddWithValue("@code",code);
            if (Convert.ToInt32(await exists.ExecuteScalarAsync(ct))!=1) return NotFound();
        }
        await using (var unsupported = new SqlCommand("SELECT COUNT(*) FROM dbo.TDSTMenuApprovalAssignment WITH(HOLDLOCK) WHERE CompanyID=@company AND PatternCode=@code AND MenuCode NOT IN(N'66001',N'69002')", db, tx))
        {
            unsupported.Parameters.AddWithValue("@company", CompanyId); unsupported.Parameters.AddWithValue("@code", code);
            if (Convert.ToInt32(await unsupported.ExecuteScalarAsync(ct)) > 0)
                return Conflict(new { message = "แบบพิเศษยังรองรับการเชื่อมใบเบิกค่าเดินทางเท่านั้น กรุณาแยกรูปแบบจากเอกสารอื่น" });
        }
        foreach (var position in positionCodes)
        {
            await using var check = new SqlCommand("SELECT COUNT(*) FROM dbo.TDSTMaster WITH(HOLDLOCK) WHERE OwnerType='C' AND ISNULL(OwnerPartnerID,0)=0 AND OwnerCompanyID=@company AND MasterGroupCode='008' AND MasterCode=@position",db,tx);
            check.Parameters.AddWithValue("@company",CompanyId); check.Parameters.AddWithValue("@position",position);
            if (Convert.ToInt32(await check.ExecuteScalarAsync(ct))!=1) return BadRequest(new { message="ไม่พบตำแหน่งงานของบริษัท" });
        }
        foreach (var employee in employeeIds)
        {
            await using var check = new SqlCommand("SELECT COUNT(*) FROM dbo.TDADEmployee WITH(HOLDLOCK) WHERE CompanyID=@company AND EmployeeID=@employee AND IsActive=1",db,tx);
            check.Parameters.AddWithValue("@company",CompanyId); check.Parameters.AddWithValue("@employee",employee);
            if (Convert.ToInt32(await check.ExecuteScalarAsync(ct))!=1) return BadRequest(new { message="ไม่พบพนักงานที่ใช้งานได้" });
        }
        var seenEmployees = new HashSet<long>();
        foreach (var segment in input.Segments)
        {
            var segmentEmployees = new HashSet<long>();
            if (segment.Type == "EMPLOYEE") segmentEmployees.UnionWith(segment.Employees!);
            if (segment.Type == "POSITION")
            {
                foreach (var position in segment.Positions!)
                {
                    await using var lookup = new SqlCommand("SELECT EmployeeID FROM dbo.TDADEmployee WITH(HOLDLOCK) WHERE CompanyID=@company AND PositionCode=@position AND IsActive=1", db, tx);
                    lookup.Parameters.AddWithValue("@company", CompanyId); lookup.Parameters.Add("@position", SqlDbType.NVarChar, 20).Value = position.Trim();
                    await using var reader = await lookup.ExecuteReaderAsync(ct);
                    while (await reader.ReadAsync(ct)) segmentEmployees.Add(reader.GetInt64(0));
                }
            }
            if (segmentEmployees.Overlaps(seenEmployees))
                return BadRequest(new { message = "พบพนักงานซ้ำในหลายขั้น กรุณาตรวจสอบตำแหน่งและรายชื่อ" });
            seenEmployees.UnionWith(segmentEmployees);
        }
        await using (var clear = new SqlCommand("DELETE dbo.TDSTSpecialApprovalSegment WHERE CompanyID=@company AND PatternCode=@code",db,tx))
        {
            clear.Parameters.AddWithValue("@company",CompanyId);clear.Parameters.AddWithValue("@code",code);
            await clear.ExecuteNonQueryAsync(ct);
        }
        for (var i=0;i<input.Segments.Count;i++)
        {
            var segment=input.Segments[i];
            await using (var insert = new SqlCommand("INSERT dbo.TDSTSpecialApprovalSegment(CompanyID,PatternCode,SegmentNo,SegmentType,LevelsUp,ApprovalCondition) VALUES(@company,@code,@number,@type,@levels,@condition)",db,tx))
            {
                insert.Parameters.AddWithValue("@company",CompanyId);insert.Parameters.AddWithValue("@code",code);insert.Parameters.AddWithValue("@number",i+1);
                insert.Parameters.AddWithValue("@type",segment.Type);insert.Parameters.AddWithValue("@levels",(object?)segment.LevelsUp ?? DBNull.Value);insert.Parameters.AddWithValue("@condition",segment.Condition);
                await insert.ExecuteNonQueryAsync(ct);
            }
            if (segment.Type=="POSITION")
                for (var j=0;j<segment.Positions!.Count;j++)
                {
                    await using var insert = new SqlCommand("INSERT dbo.TDSTSpecialApprovalPosition(CompanyID,PatternCode,SegmentNo,PositionCode,ItemOrder) VALUES(@company,@code,@number,@value,@order)",db,tx);
                    insert.Parameters.AddWithValue("@company",CompanyId);insert.Parameters.AddWithValue("@code",code);insert.Parameters.AddWithValue("@number",i+1);insert.Parameters.AddWithValue("@value",segment.Positions[j].Trim());insert.Parameters.AddWithValue("@order",j+1);
                    await insert.ExecuteNonQueryAsync(ct);
                }
            if (segment.Type=="EMPLOYEE")
                for (var j=0;j<segment.Employees!.Count;j++)
                {
                    await using var insert = new SqlCommand("INSERT dbo.TDSTSpecialApprovalEmployee(CompanyID,PatternCode,SegmentNo,EmployeeID,ItemOrder) VALUES(@company,@code,@number,@value,@order)",db,tx);
                    insert.Parameters.AddWithValue("@company",CompanyId);insert.Parameters.AddWithValue("@code",code);insert.Parameters.AddWithValue("@number",i+1);insert.Parameters.AddWithValue("@value",segment.Employees[j]);insert.Parameters.AddWithValue("@order",j+1);
                    await insert.ExecuteNonQueryAsync(ct);
                }
        }
        await using (var activate = new SqlCommand("""
DELETE dbo.TDSTApprovalImmediateEmployee WHERE CompanyID=@company AND PatternCode=@code;
DELETE dbo.TDSTApprovalImmediatePattern WHERE CompanyID=@company AND PatternCode=@code;
DELETE dbo.TDSTApprovalPatternCatalogStep WHERE CompanyID=@company AND PatternCode=@code;
UPDATE dbo.TDSTApprovalPatternCatalog SET PatternType='SPECIAL',LevelsUp=NULL,LevelOrderMethod=NULL,UpdateBy=@user,UpdateDate=SYSUTCDATETIME()
WHERE CompanyID=@company AND PatternCode=@code;
""", db, tx))
        {
            activate.Parameters.AddWithValue("@company", CompanyId); activate.Parameters.AddWithValue("@code", code); activate.Parameters.AddWithValue("@user", UserId);
            await activate.ExecuteNonQueryAsync(ct);
        }
        await tx.CommitAsync(ct);
        return Ok(new { saved=true });
    }
}
