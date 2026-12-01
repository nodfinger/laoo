using System.Data;
using Microsoft.Data.SqlClient;

namespace LaooApi.Services;

/// <summary>
/// Tenant-scoped persistence for document adapters. The caller must authorize
/// access to the document and own the serializable transaction covering both
/// the approval decision and the next-stage creation.
/// </summary>
public static class SpecialApprovalInstanceStore
{
    public sealed record Instance(long Id, int SegmentIndex, int SegmentEndStep, long? FinalApproverEmployeeId,
        SpecialApprovalSnapshot.Snapshot Definition);

    public static async Task<long> CreateAsync(SqlConnection db, SqlTransaction tx, long companyId,
        string menuCode, long documentId, long userId, IReadOnlyList<SpecialApprovalPlan.Segment> segments, string levelOrderMethod,
        CancellationToken token)
    {
        if (companyId <= 0 || documentId <= 0 || userId <= 0 || string.IsNullOrWhiteSpace(menuCode) || menuCode.Length > 50)
            throw new ArgumentException("ข้อมูลเอกสารไม่ถูกต้อง");
        var json = SpecialApprovalSnapshot.Create(segments, levelOrderMethod);
        await using var command = new SqlCommand("""
INSERT dbo.TDSTSpecialApprovalInstance(CompanyID,MenuCode,DocumentID,DefinitionJson,CreatedBy)
OUTPUT INSERTED.InstanceID VALUES(@company,@menu,@document,@definition,@user);
""", db, tx);
        command.Parameters.Add("@company", SqlDbType.BigInt).Value = companyId;
        command.Parameters.Add("@menu", SqlDbType.NVarChar, 50).Value = menuCode;
        command.Parameters.Add("@document", SqlDbType.BigInt).Value = documentId;
        command.Parameters.Add("@definition", SqlDbType.NVarChar, -1).Value = json;
        command.Parameters.Add("@user", SqlDbType.BigInt).Value = userId;
        return Convert.ToInt64(await command.ExecuteScalarAsync(token));
    }

    public static async Task<Instance?> LockActiveAsync(SqlConnection db, SqlTransaction tx,
        long companyId, string menuCode, long documentId, CancellationToken token)
    {
        await using var command = new SqlCommand("""
SELECT InstanceID,SegmentIndex,SegmentEndStep,FinalApproverEmployeeID,DefinitionJson
FROM dbo.TDSTSpecialApprovalInstance WITH(UPDLOCK,HOLDLOCK)
WHERE CompanyID=@company AND MenuCode=@menu AND DocumentID=@document AND Status='ACTIVE';
""", db, tx);
        command.Parameters.Add("@company", SqlDbType.BigInt).Value = companyId;
        command.Parameters.Add("@menu", SqlDbType.NVarChar, 50).Value = menuCode;
        command.Parameters.Add("@document", SqlDbType.BigInt).Value = documentId;
        await using var reader = await command.ExecuteReaderAsync(token);
        if (!await reader.ReadAsync(token)) return null;
        var result = new Instance(reader.GetInt64(0), reader.GetInt32(1), reader.GetInt32(2),
            reader.IsDBNull(3) ? null : reader.GetInt64(3), SpecialApprovalSnapshot.Read(reader.GetString(4)));
        if (result.SegmentIndex >= result.Definition.Segments.Count)
            throw new InvalidOperationException("ลำดับอนุมัติที่บันทึกไว้ไม่ถูกต้อง");
        return result;
    }

    public static async Task AdvanceAsync(SqlConnection db, SqlTransaction tx, long companyId,
        string menuCode, long documentId, Instance instance, int completedStep, long actualFinalApproverEmployeeId,
        CancellationToken token)
    {
        if (actualFinalApproverEmployeeId <= 0) throw new ArgumentException("ไม่พบผู้อนุมัติคนสุดท้าย");
        if (instance.SegmentEndStep <= 0 || completedStep != instance.SegmentEndStep)
            throw new InvalidOperationException("ลำดับอนุมัติยังไม่ครบขั้นที่กำหนด");
        var next = instance.SegmentIndex + 1;
        await using var command = new SqlCommand("""
UPDATE dbo.TDSTSpecialApprovalInstance SET SegmentIndex=@next,SegmentEndStep=0,FinalApproverEmployeeID=@employee,Status=@status
WHERE InstanceID=@instance AND CompanyID=@company AND MenuCode=@menu AND DocumentID=@document
 AND SegmentIndex=@current AND SegmentEndStep=@completedStep AND Status='ACTIVE';
""", db, tx);
        command.Parameters.Add("@next", SqlDbType.Int).Value = next;
        command.Parameters.Add("@employee", SqlDbType.BigInt).Value = actualFinalApproverEmployeeId;
        command.Parameters.Add("@status", SqlDbType.VarChar, 12).Value = next == instance.Definition.Segments.Count ? "COMPLETED" : "ACTIVE";
        command.Parameters.Add("@instance", SqlDbType.BigInt).Value = instance.Id;
        command.Parameters.Add("@company", SqlDbType.BigInt).Value = companyId;
        command.Parameters.Add("@menu", SqlDbType.NVarChar, 50).Value = menuCode;
        command.Parameters.Add("@document", SqlDbType.BigInt).Value = documentId;
        command.Parameters.Add("@current", SqlDbType.Int).Value = instance.SegmentIndex;
        command.Parameters.Add("@completedStep", SqlDbType.Int).Value = completedStep;
        if (await command.ExecuteNonQueryAsync(token) != 1)
            throw new InvalidOperationException("ลำดับอนุมัติมีการเปลี่ยนแปลง กรุณาโหลดข้อมูลใหม่");
    }

    /// <summary>Record the last generated step after inserting the segment's stages.</summary>
    public static async Task SetSegmentEndAsync(SqlConnection db, SqlTransaction tx, long companyId,
        string menuCode, long documentId, Instance instance, int endStep, CancellationToken token)
    {
        if (endStep <= 0) throw new ArgumentOutOfRangeException(nameof(endStep));
        await using var command = new SqlCommand("""
UPDATE dbo.TDSTSpecialApprovalInstance SET SegmentEndStep=@end
WHERE InstanceID=@instance AND CompanyID=@company AND MenuCode=@menu AND DocumentID=@document
 AND SegmentIndex=@current AND SegmentEndStep=0 AND Status='ACTIVE';
""", db, tx);
        command.Parameters.Add("@end", SqlDbType.Int).Value = endStep;
        command.Parameters.Add("@instance", SqlDbType.BigInt).Value = instance.Id;
        command.Parameters.Add("@company", SqlDbType.BigInt).Value = companyId;
        command.Parameters.Add("@menu", SqlDbType.NVarChar, 50).Value = menuCode;
        command.Parameters.Add("@document", SqlDbType.BigInt).Value = documentId;
        command.Parameters.Add("@current", SqlDbType.Int).Value = instance.SegmentIndex;
        if (await command.ExecuteNonQueryAsync(token) != 1)
            throw new InvalidOperationException("ลำดับอนุมัติมีการเปลี่ยนแปลง กรุณาโหลดข้อมูลใหม่");
    }

    /// <summary>Close a route on return, withdrawal or cancellation without deleting its snapshot.</summary>
    public static async Task CloseAsync(SqlConnection db, SqlTransaction tx, long companyId,
        string menuCode, long documentId, Instance instance, string status, CancellationToken token)
    {
        if (status is not ("RETURNED" or "WITHDRAWN" or "CANCELLED" or "REJECTED"))
            throw new ArgumentException("สถานะการสิ้นสุดสายอนุมัติไม่ถูกต้อง", nameof(status));
        await using var command = new SqlCommand("""
UPDATE dbo.TDSTSpecialApprovalInstance SET Status=@status
WHERE InstanceID=@instance AND CompanyID=@company AND MenuCode=@menu AND DocumentID=@document
 AND SegmentIndex=@current AND Status='ACTIVE';
""", db, tx);
        command.Parameters.Add("@status", SqlDbType.VarChar, 12).Value = status;
        command.Parameters.Add("@instance", SqlDbType.BigInt).Value = instance.Id;
        command.Parameters.Add("@company", SqlDbType.BigInt).Value = companyId;
        command.Parameters.Add("@menu", SqlDbType.NVarChar, 50).Value = menuCode;
        command.Parameters.Add("@document", SqlDbType.BigInt).Value = documentId;
        command.Parameters.Add("@current", SqlDbType.Int).Value = instance.SegmentIndex;
        if (await command.ExecuteNonQueryAsync(token) != 1)
            throw new InvalidOperationException("ลำดับอนุมัติมีการเปลี่ยนแปลง กรุณาโหลดข้อมูลใหม่");
    }
}
