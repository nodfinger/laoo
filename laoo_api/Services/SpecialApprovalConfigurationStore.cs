using System.Data;
using Microsoft.Data.SqlClient;

namespace LaooApi.Services;

/// <summary>Reads a tenant's reusable route in a caller-owned transaction.</summary>
public static class SpecialApprovalConfigurationStore
{
    public static async Task<IReadOnlyList<SpecialApprovalPlan.Segment>> ReadAsync(
        SqlConnection db, SqlTransaction tx, long companyId, string patternCode, CancellationToken token)
    {
        await using var command = new SqlCommand("""
SELECT SegmentNo,SegmentType,LevelsUp,ApprovalCondition FROM dbo.TDSTSpecialApprovalSegment WITH(HOLDLOCK)
 WHERE CompanyID=@company AND PatternCode=@pattern ORDER BY SegmentNo;
SELECT SegmentNo,PositionCode FROM dbo.TDSTSpecialApprovalPosition WITH(HOLDLOCK)
 WHERE CompanyID=@company AND PatternCode=@pattern ORDER BY SegmentNo,ItemOrder;
SELECT SegmentNo,EmployeeID FROM dbo.TDSTSpecialApprovalEmployee WITH(HOLDLOCK)
 WHERE CompanyID=@company AND PatternCode=@pattern ORDER BY SegmentNo,ItemOrder;
""", db, tx);
        command.Parameters.Add("@company", SqlDbType.BigInt).Value = companyId;
        command.Parameters.Add("@pattern", SqlDbType.NVarChar, 50).Value = patternCode;
        var items = new List<(int Number, string Type, int? Levels, string Condition, List<string> Positions, List<long> Employees)>();
        await using var reader = await command.ExecuteReaderAsync(token);
        while (await reader.ReadAsync(token))
        {
            var number = reader.GetInt32(0);
            if (number != items.Count + 1) throw new InvalidOperationException("ลำดับแบบพิเศษไม่ครบ กรุณาตรวจสอบการตั้งค่า");
            items.Add((number, reader.GetString(1), reader.IsDBNull(2) ? null : reader.GetInt32(2), reader.GetString(3), [], []));
        }
        await reader.NextResultAsync(token);
        while (await reader.ReadAsync(token))
        {
            var index = reader.GetInt32(0) - 1;
            if (index < 0 || index >= items.Count) throw new InvalidOperationException("ข้อมูลตำแหน่งอนุมัติไม่ถูกต้อง");
            items[index].Positions.Add(reader.GetString(1));
        }
        await reader.NextResultAsync(token);
        while (await reader.ReadAsync(token))
        {
            var index = reader.GetInt32(0) - 1;
            if (index < 0 || index >= items.Count) throw new InvalidOperationException("ข้อมูลพนักงานอนุมัติไม่ถูกต้อง");
            items[index].Employees.Add(reader.GetInt64(1));
        }
        var segments = items.Select(item => new SpecialApprovalPlan.Segment(item.Type switch
        {
            "LEVEL" => SpecialApprovalPlan.Kind.Level,
            "POSITION" => SpecialApprovalPlan.Kind.Position,
            "EMPLOYEE" => SpecialApprovalPlan.Kind.Employee,
            _ => throw new InvalidOperationException("ไม่รู้จักประเภทลำดับอนุมัติ")
        }, item.Levels, item.Condition, item.Positions, item.Employees)).ToArray();
        try { SpecialApprovalPlan.Validate(segments); }
        catch (ArgumentException ex) { throw new InvalidOperationException(ex.Message); }
        return segments;
    }
}
