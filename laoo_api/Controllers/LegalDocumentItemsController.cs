using System.Data;
using System.Security.Claims;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

[ApiController]
[Authorize]
[Route("api/legal-document-items")]
public sealed class LegalDocumentItemsController(IConfiguration configuration) : ControllerBase
{
    public sealed record ItemRequest(string Name, int Seq);

    [HttpGet("counts")]
    public async Task<IActionResult> Counts(CancellationToken token)
    {
        var (connection, company) = await OpenAsync(token);
        await using (connection)
        {
            if (!await CompanyMenuAccess.IsAllowedForProjectAsync(connection, User, "LAOO_MY", "70003", "VIEW", token)) return Forbid();
            await using var command = new SqlCommand("SELECT GroupCode, COUNT(*) FROM dbo.TDSTLegalDocumentItem WHERE CompanyID=@company GROUP BY GroupCode", connection);
            command.Parameters.AddWithValue("@company", company);
            await using var reader = await command.ExecuteReaderAsync(token);
            var counts = new Dictionary<string, int>();
            while (await reader.ReadAsync(token)) counts[reader.GetString(0)] = reader.GetInt32(1);
            return Ok(counts);
        }
    }

    private async Task<(SqlConnection Connection, long Company)> OpenAsync(CancellationToken token)
    {
        if (!long.TryParse(User.FindFirstValue("company_id"), out var company))
            throw new UnauthorizedAccessException();
        var connection = new SqlConnection(configuration.GetConnectionString("LaooDatabase"));
        await connection.OpenAsync(token);
        return (connection, company);
    }

    [HttpGet("{group}")]
    public async Task<IActionResult> List(string group, CancellationToken token)
    {
        var (connection, company) = await OpenAsync(token);
        await using (connection)
        {
            if (!await CompanyMenuAccess.IsAllowedForProjectAsync(connection, User, "LAOO_MY", "70003", "VIEW", token)) return Forbid();
            await using var cmd = new SqlCommand("SELECT ItemID, Name, Seq FROM dbo.TDSTLegalDocumentItem WHERE CompanyID=@company AND GroupCode=@group ORDER BY Seq, ItemID", connection);
            cmd.Parameters.AddWithValue("@company", company);
            cmd.Parameters.Add("@group", SqlDbType.NVarChar, 10).Value = group;
            await using var reader = await cmd.ExecuteReaderAsync(token);
            var items = new List<object>();
            while (await reader.ReadAsync(token))
                items.Add(new { id = reader.GetInt64(0), name = reader.GetString(1), seq = reader.GetInt32(2) });
            return Ok(items);
        }
    }

    [HttpPost("{group}")]
    [HttpPut("{group}/{id:long}")]
    public async Task<IActionResult> Save(string group, ItemRequest request, CancellationToken token, long? id = null)
    {
        if (string.IsNullOrWhiteSpace(request.Name) || request.Name.Trim().Length > 250 || request.Seq < 1 || group.Length > 10)
            return BadRequest(new { message = "กรุณาระบุชื่อเอกสารและลำดับให้ถูกต้อง" });
        var (connection, company) = await OpenAsync(token);
        await using (connection)
        {
            if (!await CompanyMenuAccess.IsAllowedForProjectAsync(connection, User, "LAOO_MY", "70003", id.HasValue ? "EDIT" : "CREATE", token)) return Forbid();
            await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(token);
            await using var lockCommand = new SqlCommand("DECLARE @result int; EXEC @result=sys.sp_getapplock @Resource=@resource,@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000; SELECT @result;", connection, transaction);
            lockCommand.Parameters.AddWithValue("@resource", $"legal-document-group:{company}:{group}");
            if (Convert.ToInt32(await lockCommand.ExecuteScalarAsync(token)) < 0)
                return Conflict(new { message = "ข้อมูลกำลังถูกแก้ไข กรุณาลองใหม่" });
            var sql = id.HasValue
                ? "UPDATE dbo.TDSTLegalDocumentItem SET Name=@name, Seq=@seq WHERE ItemID=@id AND CompanyID=@company AND GroupCode=@group"
                : "INSERT INTO dbo.TDSTLegalDocumentItem(CompanyID,GroupCode,Name,Seq) SELECT @company,@group,@name,@seq WHERE EXISTS (SELECT 1 FROM dbo.TDSTMaster WHERE MasterGroupCode=N'017' AND MasterCode=@group AND OwnerType=N'C' AND OwnerCompanyID=@company)";
            await using var cmd = new SqlCommand(sql, connection, transaction);
            cmd.Parameters.AddWithValue("@company", company);
            cmd.Parameters.Add("@group", SqlDbType.NVarChar, 10).Value = group;
            cmd.Parameters.Add("@name", SqlDbType.NVarChar, 250).Value = request.Name.Trim();
            cmd.Parameters.AddWithValue("@seq", request.Seq);
            if (id.HasValue) cmd.Parameters.AddWithValue("@id", id.Value);
            try
            {
                if (await cmd.ExecuteNonQueryAsync(token) == 0) return NotFound();
                await transaction.CommitAsync(token);
                return Ok();
            }
            catch (SqlException ex) when (ex.Number is 2601 or 2627)
            {
                return Conflict(new { message = "ชื่อเอกสารซ้ำในกลุ่ม" });
            }
        }
    }

    [HttpDelete("{group}/{id:long}")]
    public async Task<IActionResult> Delete(string group, long id, CancellationToken token)
    {
        var (connection, company) = await OpenAsync(token);
        await using (connection)
        {
            if (!await CompanyMenuAccess.IsAllowedForProjectAsync(connection, User, "LAOO_MY", "70003", "DELETE", token)) return Forbid();
            await using var cmd = new SqlCommand("DELETE FROM dbo.TDSTLegalDocumentItem WHERE ItemID=@id AND CompanyID=@company AND GroupCode=@group", connection);
            cmd.Parameters.AddWithValue("@id", id);
            cmd.Parameters.AddWithValue("@company", company);
            cmd.Parameters.Add("@group", SqlDbType.NVarChar, 10).Value = group;
            return await cmd.ExecuteNonQueryAsync(token) == 0 ? NotFound() : NoContent();
        }
    }
}
