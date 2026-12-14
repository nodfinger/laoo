using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Text.Json;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooPaperlessModule;

[ApiController, Authorize, Route("api/company/paperless/forms")]
public sealed class FormDesignerController(IConfiguration config) : ControllerBase
{
    public record Draft(string Title, JsonElement Layout, int ChangeNo, long? DocumentId, string? DocumentNo, string? RevisionNo, long? OwnerDepartmentId = null);
    private long Company => long.Parse(User.FindFirstValue("company_id")!);
    private long Actor => long.Parse(User.FindFirstValue("user_id")!);
    private SqlConnection Connection() => new(config.GetConnectionString("LaooDatabase"));
    private Task<bool> Can(SqlConnection db, string action, CancellationToken ct) =>
        CompanyMenuAccess.IsAllowedForProjectAsync(db, User, "LAOO_PAPERLESS", "82001", action, ct);
    const string Scope = "CompanyID=@company AND IsDeleted=0 AND (OwnerUserID=@user OR EXISTS(SELECT 1 FROM dbo.TDADUser u WHERE u.CompanyID=@company AND u.UserID=@user AND u.IsActive=1 AND u.IsCompanyAdmin=1))";
    SqlCommand Command(SqlConnection db, string sql, params (string, object?)[] args)
    {
        var cmd = new SqlCommand(sql, db);
        cmd.Parameters.AddWithValue("@company", Company);
        cmd.Parameters.AddWithValue("@user", Actor);
        foreach (var (key, value) in args) cmd.Parameters.AddWithValue(key, value ?? DBNull.Value);
        return cmd;
    }
    static async Task<List<Dictionary<string, object?>>> Rows(SqlCommand cmd, CancellationToken ct)
    {
        using var reader = await cmd.ExecuteReaderAsync(ct);
        var rows = new List<Dictionary<string, object?>>();
        while (await reader.ReadAsync(ct))
        {
            var row = new Dictionary<string, object?>();
            for (int i = 0; i < reader.FieldCount; i++) row[reader.GetName(i)] = reader.IsDBNull(i) ? null : reader.GetValue(i);
            rows.Add(row);
        }
        return rows;
    }
    static IEnumerable<JsonElement> LookupDatasets(JsonElement node)
    {
        if (node.ValueKind == JsonValueKind.Array)
        {
            foreach (var child in node.EnumerateArray())
                foreach (var key in LookupDatasets(child)) yield return key;
        }
        if (node.ValueKind != JsonValueKind.Object) yield break;
        if (node.TryGetProperty("source", out var source) && source.ValueKind == JsonValueKind.Object
            && source.TryGetProperty("mode", out var mode) && mode.ToString() == "lookup"
            && source.TryGetProperty("dataset", out var dataset)) yield return source;
        foreach (var property in node.EnumerateObject())
            foreach (var key in LookupDatasets(property.Value)) yield return key;
    }

    async Task<bool> SourcesAllowed(SqlConnection db, JsonElement layout, CancellationToken ct)
    {
        var requested = LookupDatasets(layout).ToHashSet();
        if (requested.Count == 0) return true;
        using var command = Command(db, "SELECT Dataset, ColumnsJson FROM dbo.TDPLSourceSetting WHERE CompanyID=@company");
        var columns = await SourceSettingsController.ReadColumns(command, ct);
        return requested.All(source =>
            columns.TryGetValue(source.GetProperty("dataset").ToString(), out var fields) &&
            source.TryGetProperty("column", out var column) && fields.Contains(column.ToString()) &&
            (!source.TryGetProperty("showCodeAndName", out var both) || both.ValueKind != JsonValueKind.True ||
             fields.Length == SourceSettingsController.Catalog[source.GetProperty("dataset").ToString()].Length) &&
            (!source.TryGetProperty("filter", out var filter) || filter.ValueKind == JsonValueKind.Null ||
             (filter.ValueKind == JsonValueKind.Object && filter.TryGetProperty("field", out var field) && fields.Contains(field.ToString()))));
    }
    [HttpGet]
    public async Task<IActionResult> List(CancellationToken ct)
    {
        await using var db = Connection(); await db.OpenAsync(ct);
        if (!await Can(db, "VIEW", ct)) return Forbid();
        using var cmd = Command(db, $"SELECT FormID id, Title title, ChangeNo changeNo, VersionNo versionNo, TODATETIMEOFFSET(UpdatedAt,'+00:00') updatedAt, (SELECT COALESCE(NULLIF(u.DisplayName,''),u.Username) FROM dbo.TDADUser u WHERE u.UserID=f.UpdatedBy AND u.CompanyID=@company) updatedByName, (SELECT NameTH FROM dbo.TDADOrganizationUnit WHERE OrgUnitID=f.OwnerDepartmentID AND CompanyID=@company) departmentName FROM dbo.TDPLForm f WHERE {Scope} ORDER BY UpdatedAt DESC,FormID DESC");
        using var departments = Command(db, "SELECT OrgUnitID id, NameTH name, IsActive active FROM dbo.TDADOrganizationUnit WHERE CompanyID=@company AND UnitType='DEP' ORDER BY NameTH,OrgUnitID");
        using var sources = Command(db, "SELECT Dataset, ColumnsJson FROM dbo.TDPLSourceSetting WHERE CompanyID=@company");
        var sourceColumns = await SourceSettingsController.ReadColumns(sources, ct);
        return Ok(new { enabledSources = sourceColumns.Keys, sourceColumns, departments = await Rows(departments, ct), forms = await Rows(cmd, ct), create = await Can(db, "CREATE", ct), edit = await Can(db, "EDIT", ct), delete = await Can(db, "DELETE", ct) });
    }
    [HttpGet("{id:long}")]
    public async Task<IActionResult> Read(long id, CancellationToken ct)
    {
        await using var db = Connection(); await db.OpenAsync(ct);
        if (!await Can(db, "VIEW", ct)) return Forbid();
        using var cmd = Command(db, $"SELECT FormID id, Title title, OwnerDepartmentID ownerDepartmentId, LayoutJson layoutJson, ChangeNo changeNo, VersionNo versionNo, DocumentID documentId, DocumentNo documentNo, RevisionNo revisionNo FROM dbo.TDPLForm WHERE {Scope} AND FormID=@id", ("@id", id));
        return (await Rows(cmd, ct)).SingleOrDefault() is { } row ? Ok(row) : NotFound();
    }
    [HttpPost]
    public Task<IActionResult> Create(Draft data, CancellationToken ct) => Save(null, data, ct);

    [HttpGet("{id:long}/versions/{number:int:min(1)}")]
    public async Task<IActionResult> ReadVersion(long id, int number, CancellationToken ct)
    {
        await using var db = Connection(); await db.OpenAsync(ct);
        if (!await Can(db, "VIEW", ct)) return Forbid();
        using var cmd = Command(db, $"""
            SELECT Title title, LayoutJson layoutJson, VersionNo versionNo, DocumentID documentId,
                   DocumentNo documentNo, RevisionNo revisionNo, DocumentTitle documentTitle,
                   PublishedBy publishedBy, PublishedEmployeeID publishedEmployeeId, TODATETIMEOFFSET(PublishedAt, '+00:00') publishedAt,
                   COALESCE((SELECT e.FullName FROM dbo.TDADEmployee e WHERE e.CompanyID=@company AND e.EmployeeID=TDPLFormVersion.PublishedEmployeeID),
                            (SELECT COALESCE(NULLIF(u.DisplayName,N''),u.Username) FROM dbo.TDADUser u WHERE u.CompanyID=@company AND u.UserID=TDPLFormVersion.PublishedBy)) publishedByName
            FROM dbo.TDPLFormVersion
            WHERE CompanyID=@company AND FormID=@id AND VersionNo=@number
              AND EXISTS(SELECT 1 FROM dbo.TDPLForm WHERE {Scope} AND FormID=@id)
            """, ("@id", id), ("@number", number));
        return (await Rows(cmd, ct)).SingleOrDefault() is { } row ? Ok(row) : NotFound();
    }
    [HttpPut("{id:long}")]
    public Task<IActionResult> Edit(long id, Draft data, CancellationToken ct) => Save(id, data, ct);
    async Task<IActionResult> Save(long? id, Draft data, CancellationToken ct)
    {
        await using var db = Connection(); await db.OpenAsync(ct);
        if (!await Can(db, "VIEW", ct) || !await Can(db, id.HasValue ? "EDIT" : "CREATE", ct)) return Forbid();
        if (string.IsNullOrWhiteSpace(data.Title) || data.Title.Trim().Length > 200 || !FormLayout.IsValid(data.Layout, false)
            || data.DocumentId is <= 0 || data.DocumentNo?.Length > 80 || data.RevisionNo?.Length > 30
            || (data.DocumentId.HasValue && (string.IsNullOrWhiteSpace(data.DocumentNo) || string.IsNullOrWhiteSpace(data.RevisionNo)))
            || (!data.DocumentId.HasValue && (data.DocumentNo != null || data.RevisionNo != null))) return BadRequest("ข้อมูลแม่แบบไม่ถูกต้อง");
        if (!await SourcesAllowed(db, data.Layout, ct)) return BadRequest("ชุดข้อมูลนี้ถูกปิดใช้งาน");
        if (data.OwnerDepartmentId.HasValue)
        {
            using var check = Command(db, "SELECT 1 FROM dbo.TDADOrganizationUnit d WHERE d.CompanyID=@company AND d.OrgUnitID=@dept AND d.UnitType='DEP' AND (d.IsActive=1 OR EXISTS(SELECT 1 FROM dbo.TDPLForm WHERE CompanyID=@company AND FormID=@id AND OwnerDepartmentID=@dept))", ("@dept", data.OwnerDepartmentId), ("@id", id));
            if (await check.ExecuteScalarAsync(ct) == null) return BadRequest("แผนกเจ้าของเอกสารไม่ถูกต้อง");
        }
        var result = "OUTPUT INSERTED.FormID id, INSERTED.ChangeNo changeNo, INSERTED.VersionNo versionNo ";
        var sql = id.HasValue ?
          $"UPDATE dbo.TDPLForm SET UpdatedBy=@user,OwnerDepartmentID=@dept,Title=@title,LayoutJson=@layout,DocumentID=@doc,DocumentNo=@no,RevisionNo=@rev,ChangeNo=ChangeNo+1,UpdatedAt=SYSUTCDATETIME() {result} WHERE {Scope} AND FormID=@id AND ChangeNo=@change" :
          $"INSERT dbo.TDPLForm(CompanyID,OwnerUserID,UpdatedBy,OwnerDepartmentID,Title,LayoutJson,DocumentID,DocumentNo,RevisionNo) {result} VALUES(@company,@user,@user,@dept,@title,@layout,@doc,@no,@rev)";
        using var cmd = Command(db, sql, ("@dept", data.OwnerDepartmentId), ("@id", id), ("@title", data.Title.Trim()), ("@layout", data.Layout.GetRawText()), ("@doc", data.DocumentId), ("@no", data.DocumentNo), ("@rev", data.RevisionNo), ("@change", data.ChangeNo));
        return (await Rows(cmd, ct)).SingleOrDefault() is { } row ? Ok(row) : Conflict("กรุณาเปิดแม่แบบใหม่");
    }
    [HttpDelete("{id:long}")]
    public async Task<IActionResult> Delete(long id, [FromQuery] int changeNo, CancellationToken ct)
    {
        await using var db = Connection(); await db.OpenAsync(ct);
        if (!await Can(db, "VIEW", ct) || !await Can(db, "DELETE", ct)) return Forbid();
        using var cmd = Command(db, $"UPDATE dbo.TDPLForm SET IsDeleted=1,ChangeNo=ChangeNo+1 WHERE {Scope} AND FormID=@id AND ChangeNo=@change", ("@id", id), ("@change", changeNo));
        return await cmd.ExecuteNonQueryAsync(ct) == 1 ? NoContent() : Conflict("กรุณาเปิดแม่แบบใหม่");
    }

    // The host address is trusted deployment configuration. Never forward identity to a request-supplied host.
    static readonly HttpClient LibraryClient = new(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false }) { Timeout = TimeSpan.FromSeconds(10) };
    [HttpPost("{id:long}/versions")]
    public async Task<IActionResult> Publish(long id, [FromQuery] int changeNo, CancellationToken ct)
    {
        await using var db = Connection(); await db.OpenAsync(ct);
        if (!await Can(db, "VIEW", ct) || !await Can(db, "EDIT", ct)) return Forbid();
        using var read = Command(db, $"SELECT DocumentID id, DocumentNo no, RevisionNo rev, LayoutJson layout FROM dbo.TDPLForm WHERE {Scope} AND FormID=@id AND ChangeNo=@change", ("@id", id), ("@change", changeNo));
        var draft = (await Rows(read, ct)).SingleOrDefault();
        if (draft == null) return Conflict("กรุณาเปิดแม่แบบใหม่");
        using var json = JsonDocument.Parse((string)draft["layout"]!);
        if (!await SourcesAllowed(db, json.RootElement, ct)) return BadRequest("ชุดข้อมูลนี้ถูกปิดใช้งาน");
        if (!FormLayout.IsValid(json.RootElement, true)) return BadRequest("กรุณาเพิ่มช่องกรอกก่อนประกาศ");
        string? title = null;
        if (draft["id"] is long docId)
        {
            var origin = new Uri(config["Paperless:CenterApiOrigin"] ?? "http://127.0.0.1:5080");
            if (!origin.IsLoopback && origin.Scheme != Uri.UriSchemeHttps) return StatusCode(503);
            var url = new Uri(origin, "/api/company/document-control/library?search=" + Uri.EscapeDataString((string)draft["no"]!));
            using var request = new HttpRequestMessage(HttpMethod.Get, url);
            if (!AuthenticationHeaderValue.TryParse(Request.Headers.Authorization.ToString(), out var auth) || auth.Scheme != "Bearer") return Forbid();
            request.Headers.Authorization = auth;
            using var response = await LibraryClient.SendAsync(request, ct);
            if (!response.IsSuccessStatusCode) return (int)response.StatusCode is 401 or 403 ? Forbid() : StatusCode(503);
            var docs = await response.Content.ReadFromJsonAsync<JsonElement>(ct);
            foreach (var doc in docs.EnumerateArray())
                if (doc.GetProperty("id").GetInt64() == docId && doc.GetProperty("revisionNo").GetString() == (string)draft["rev"]!
                    && doc.GetProperty("documentNo").GetString() == (string)draft["no"]!)
                    title = doc.GetProperty("title").GetString();
            if (title == null) return Conflict("เอกสารควบคุมเปลี่ยนรุ่นหรืออยู่นอกสิทธิ์ กรุณาเลือกใหม่");
        }
        using var tx = db.BeginTransaction();
        using var publish = Command(db, $"""
            UPDATE dbo.TDPLForm SET UpdatedBy=@user, ChangeNo=ChangeNo+1, VersionNo=VersionNo+1, UpdatedAt=SYSUTCDATETIME()
            WHERE {Scope} AND FormID=@id AND ChangeNo=@change;
            IF @@ROWCOUNT=1
            INSERT dbo.TDPLFormVersion(CompanyID,FormID,VersionNo,Title,LayoutJson,DocumentID,DocumentNo,RevisionNo,DocumentTitle,PublishedBy,PublishedEmployeeID)
            OUTPUT INSERTED.VersionNo versionNo
            SELECT CompanyID,FormID,VersionNo,Title,LayoutJson,DocumentID,DocumentNo,RevisionNo,@title,@user,
                   (SELECT TOP (1) e.EmployeeID FROM dbo.TDADUserEmployee ue
                    JOIN dbo.TDADEmployee e ON e.EmployeeID=ue.EmployeeID AND e.CompanyID=ue.CompanyID AND e.IsActive=1
                    WHERE ue.CompanyID=@company AND ue.UserID=@user ORDER BY e.EmployeeID)
            FROM dbo.TDPLForm WHERE CompanyID=@company AND FormID=@id;
            """, ("@id", id), ("@change", changeNo), ("@title", title));
        publish.Transaction = tx;
        var version = await publish.ExecuteScalarAsync(ct);
        if (version == null) return Conflict("กรุณาเปิดแม่แบบใหม่");
        await tx.CommitAsync(ct);
        return Ok(new { versionNo = version, changeNo = changeNo + 1 });
    }
}
