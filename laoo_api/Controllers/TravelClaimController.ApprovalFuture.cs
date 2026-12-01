using System.Data;
using LaooApi.Services;
using Microsoft.Data.SqlClient;

namespace LaooApi.Controllers;

public sealed partial class TravelClaimController
{
    private static async Task<bool> SpecialApprovalTableExistsAsync(SqlConnection db, CancellationToken token)
    {
        await using var command = new SqlCommand("SELECT CASE WHEN OBJECT_ID(N'dbo.TDSTSpecialApprovalInstance',N'U') IS NULL THEN 0 ELSE 1 END", db);
        return Convert.ToInt32(await command.ExecuteScalarAsync(token)) == 1;
    }

    private async Task<List<object>> DescribeFutureSpecialSegmentsAsync(
        SqlConnection db, SqlTransaction? tx, IReadOnlyList<SpecialApprovalPlan.Segment> segments,
        int start, int firstStep, CancellationToken token)
    {
        var result = new List<object>();
        var step = firstStep;
        for (var index = start; index < segments.Count; index++)
        {
            var segment = segments[index];
            if (segment.Type == SpecialApprovalPlan.Kind.Level)
            {
                for (var level = 0; level < segment.LevelsUp.GetValueOrDefault(); level++)
                    result.Add(new { step = step++, name = "ผู้บังคับบัญชา: รอคำนวณจากผู้อนุมัติขั้นก่อนหน้า", condition = "รอระบุผู้อนุมัติ" });
                continue;
            }
            var labels = new List<string>();
            if (segment.Type == SpecialApprovalPlan.Kind.Employee)
            {
                await using var employee = new SqlCommand("SELECT FullName FROM dbo.TDADEmployee WHERE CompanyID=@company AND EmployeeID=@id", db, tx);
                employee.Parameters.AddWithValue("@company", CompanyId);
                var id = employee.Parameters.Add("@id", SqlDbType.BigInt);
                foreach (var employeeId in segment.Employees)
                {
                    id.Value = employeeId;
                    labels.Add(Convert.ToString(await employee.ExecuteScalarAsync(token)) ?? "ไม่พบข้อมูลพนักงาน");
                }
            }
            else
            {
                await using var position = new SqlCommand("SELECT TOP(1) Name FROM dbo.TDSTMaster WHERE OwnerType=N'C' AND ISNULL(OwnerPartnerID,0)=0 AND OwnerCompanyID=@company AND MasterGroupCode=N'008' AND MasterCode=@code", db, tx);
                position.Parameters.AddWithValue("@company", CompanyId);
                var code = position.Parameters.Add("@code", SqlDbType.NVarChar, 20);
                foreach (var positionCode in segment.Positions)
                {
                    code.Value = positionCode;
                    labels.Add(Convert.ToString(await position.ExecuteScalarAsync(token)) ?? positionCode);
                }
            }
            result.Add(new { step = step++, name = string.Join(", ", labels), condition = segment.Type == SpecialApprovalPlan.Kind.Position
                ? "ตำแหน่งที่กำหนด · รายชื่อจะตรวจสอบเมื่อถึงขั้นนี้"
                : segment.Condition == "ALL" ? "อนุมัติครบทุกคน" : "อนุมัติคนใดคนหนึ่ง" });
        }
        return result;
    }
}
