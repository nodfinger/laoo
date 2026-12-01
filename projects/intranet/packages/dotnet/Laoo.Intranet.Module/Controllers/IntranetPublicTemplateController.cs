using System.Data;
using System.IO.Compression;
using System.Net;
using System.Net.Sockets;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Laoo.Shared.Contracts;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LaooIntranetModule.Controllers;

public sealed record PublicTemplateImportInput(string FileName, string Html);

[ApiController, Route("api/intranet-public/templates"), Authorize]
public sealed class IntranetPublicTemplateController(IConfiguration config) : ControllerBase
{
    private static readonly Regex ResourceTag = new("<(?:script|link)\\b[^>]*?\\b(?:src|href)\\s*=\\s*([\"'])(?<url>.*?)\\1[^>]*>", RegexOptions.IgnoreCase | RegexOptions.Singleline, TimeSpan.FromSeconds(2));
    private static readonly Regex CssUrl = new("(?:url\\(\\s*[\"']?(?<url>[^\\s)\"']+)[\"']?\\s*\\)|@import\\s+[\"'](?<url>[^\"']+)[\"'])", RegexOptions.IgnoreCase, TimeSpan.FromSeconds(2));
    private static readonly Regex PlaceholderImage = new("(<img\\b[^>]*?\\bsrc\\s*=\\s*)([\"'])(?:https?:)?//.*?\\2", RegexOptions.IgnoreCase | RegexOptions.Singleline, TimeSpan.FromSeconds(2));
    private const int MaxAssetBytes = 5 * 1024 * 1024;
    private const int MaxTotalBytes = 20 * 1024 * 1024;
    private static readonly string[] AllowedHosts = ["cdn.tailwindcss.com", "fonts.googleapis.com", "fonts.gstatic.com", "unpkg.com", "cdn.jsdelivr.net", "api.iconify.design"];

    private bool Scope(out long company, out long user) {
        company=0; user=0;
        return User.FindFirstValue("user_type")=="COMPANY_USER" && long.TryParse(User.FindFirstValue("company_id"),out company) && long.TryParse(User.FindFirstValue("user_id"),out user);
    }
    private async Task<SqlConnection> Open(CancellationToken token) { var db=new SqlConnection(config.GetConnectionString("LaooDatabase")); await db.OpenAsync(token); return db; }
    private async Task<bool> Allowed(SqlConnection db,string action,CancellationToken token) => await CompanyMenuAccess.IsAllowedAsync(db,User,"43001",action,token);

    [HttpGet]
    public async Task<IActionResult> List(CancellationToken token) {
        if(!Scope(out _,out _)) return Forbid();
        await using var db=await Open(token); if(!await Allowed(db,"VIEW",token))return Forbid();
        await using var q=new SqlCommand("SELECT Slot,RevisionID,OriginalFileName,CreatedAt,HasOriginal FROM (SELECT Slot,RevisionID,OriginalFileName,CreatedAt,CONVERT(bit,CASE WHEN OriginalHtml IS NULL THEN 0 ELSE 1 END) HasOriginal,ROW_NUMBER() OVER(PARTITION BY Slot ORDER BY RevisionID DESC) AS n FROM dbo.TDINPublicTemplateRevision) x WHERE n=1 ORDER BY Slot",db);
        await using var r=await q.ExecuteReaderAsync(token); var result=new List<object>();
        while(await r.ReadAsync(token)) result.Add(new {slot=Convert.ToInt32(r.GetValue(0)),revisionId=r.GetInt64(1),fileName=r.GetString(2),createdAt=r.GetDateTime(3),hasOriginal=r.GetBoolean(4)});
        return Ok(result);
    }

    [HttpGet("{slot:int}/original")]
    public async Task<IActionResult> Original(int slot,CancellationToken token) {
        if(slot is < 1 or > 10)return NotFound();
        if(!Scope(out _,out _))return Forbid();
        await using var db=await Open(token);if(!await Allowed(db,"VIEW",token))return Forbid();
        await using var q=new SqlCommand("SELECT TOP(1) OriginalHtml FROM dbo.TDINPublicTemplateRevision WHERE Slot=@slot ORDER BY RevisionID DESC",db);
        q.Parameters.Add("@slot",SqlDbType.TinyInt).Value=slot;
        var value=await q.ExecuteScalarAsync(token);
        return value is string original ? Ok(new {html=original}) : NotFound(new {message="กรุณาเลือกไฟล์ต้นแบบอีกครั้ง"});
    }

    [HttpDelete("{slot:int}")]
    public async Task<IActionResult> Remove(int slot,CancellationToken token) {
        if(slot is < 1 or > 10)return NotFound();
        if(!Scope(out _,out _))return Forbid();
        await using var db=await Open(token);if(!await Allowed(db,"EDIT",token))return Forbid();
        await using var tx=(SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable,token);
        await using var q=new SqlCommand("""
DECLARE @draft nvarchar(max), @published nvarchar(max);
SELECT @draft=DraftJson,@published=PublishedJson FROM dbo.TDINPublicLayout WITH(UPDLOCK,HOLDLOCK) WHERE LayoutID=1;
IF JSON_VALUE(@draft,'$.templateMode')='CUSTOM' SET @draft=NULL;
IF JSON_VALUE(@published,'$.templateMode')='CUSTOM' SET @published=NULL;
IF EXISTS(SELECT 1 FROM dbo.TDINPublicTemplateRevision r WITH(UPDLOCK,HOLDLOCK)
  WHERE r.Slot=@slot AND (r.RevisionID=TRY_CONVERT(bigint,JSON_VALUE(CASE WHEN ISJSON(@draft)=1 THEN @draft ELSE N'{}' END,'$.templateSelection.revisionId'))
  OR r.RevisionID=TRY_CONVERT(bigint,JSON_VALUE(CASE WHEN ISJSON(@published)=1 THEN @published ELSE N'{}' END,'$.templateSelection.revisionId'))))
BEGIN SELECT -1; RETURN; END;
DELETE a FROM dbo.TDINPublicTemplateAsset a JOIN dbo.TDINPublicTemplateRevision r ON r.RevisionID=a.RevisionID WHERE r.Slot=@slot;
DELETE FROM dbo.TDINPublicTemplateRevision WHERE Slot=@slot;
SELECT @@ROWCOUNT;
""",db,tx);
        q.Parameters.Add("@slot",SqlDbType.TinyInt).Value=slot;
        var result=Convert.ToInt32(await q.ExecuteScalarAsync(token));
        if(result<0) {await tx.RollbackAsync(token);return Conflict(new {message="ต้นแบบนี้ยังใช้ในฉบับร่างหรือฉบับเผยแพร่ กรุณาเปลี่ยนรูปแบบและบันทึกก่อน"});}
        await tx.CommitAsync(token);return result==0?NotFound():NoContent();
    }

    [HttpGet("{slot:int}/latest"), HttpPost("{slot:int}/latest")]
    public async Task<IActionResult> Latest(int slot,CancellationToken token) {
        if(slot is < 1 or > 10)return NotFound();
        if(!Scope(out _,out _))return Forbid();
        await using var db=await Open(token);if(!await Allowed(db,"VIEW",token))return Forbid();
        await using var q=new SqlCommand("SELECT TOP(1) RevisionID,COMPRESS(CONVERT(varbinary(max),HtmlDocument)) FROM dbo.TDINPublicTemplateRevision WHERE Slot=@slot ORDER BY RevisionID DESC",db);
        q.Parameters.Add("@slot",SqlDbType.TinyInt).Value=slot;
        await using var r=await q.ExecuteReaderAsync(token);
        if(!await r.ReadAsync(token))return NotFound();
        var id=r.GetInt64(0);
        var compressed=(byte[])r.GetValue(1);
        using var source=new MemoryStream(compressed);
        using var unzip=new GZipStream(source,CompressionMode.Decompress);
        using var reader=new StreamReader(unzip,Encoding.Unicode);
        var document=await reader.ReadToEndAsync(token);
        return Ok(new {revisionId=id,html=document});
    }

    [HttpPost("revisions/{revisionId:long}")]
    public async Task<IActionResult> Revision(long revisionId,CancellationToken token) {
        if(revisionId<=0)return NotFound();
        if(!Scope(out _,out _))return Forbid();
        await using var db=await Open(token);if(!await Allowed(db,"VIEW",token))return Forbid();
        await using var q=new SqlCommand("SELECT COMPRESS(CONVERT(varbinary(max),HtmlDocument)) FROM dbo.TDINPublicTemplateRevision WHERE RevisionID=@id",db);
        q.Parameters.Add("@id",SqlDbType.BigInt).Value=revisionId;
        var value=await q.ExecuteScalarAsync(token);if(value is not byte[] compressed)return NotFound();
        using var unzip=new GZipStream(new MemoryStream(compressed),CompressionMode.Decompress);
        using var reader=new StreamReader(unzip,Encoding.Unicode);
        return Ok(new {revisionId,html=await reader.ReadToEndAsync(token)});
    }

    [HttpPost("{slot:int}/import")]
    [RequestSizeLimit(3 * 1024 * 1024)]
    public async Task<IActionResult> Import(int slot,PublicTemplateImportInput input,CancellationToken token) {
        if(!Scope(out var company,out var user))return Forbid();
        if(slot is < 1 or > 10 || input.Html is null || Encoding.UTF8.GetByteCount(input.Html)>2*1024*1024 || string.IsNullOrWhiteSpace(input.FileName) || input.FileName.Length>255 || !input.FileName.EndsWith(".html",StringComparison.OrdinalIgnoreCase) && !input.FileName.EndsWith(".htm",StringComparison.OrdinalIgnoreCase))return BadRequest(new {message="กรุณาเลือกไฟล์ HTML ขนาดไม่เกิน 2 MB"});
        await using var db=await Open(token); if(!await Allowed(db,"EDIT",token))return Forbid();
        try {
            var importer=new OfflineResourceImporter();
            var html=await importer.Import(input.Html,token);
            await using var tx=(SqlTransaction)await db.BeginTransactionAsync(token);
            await using var q=new SqlCommand("INSERT dbo.TDINPublicTemplateRevision(Slot,OriginalFileName,HtmlDocument,OriginalHtml,CreatedBy,CreatedCompanyID) OUTPUT INSERTED.RevisionID VALUES(@slot,@name,@html,@original,@user,@co)",db,tx);
            q.Parameters.Add("@slot",SqlDbType.TinyInt).Value=slot; q.Parameters.Add("@name",SqlDbType.NVarChar,255).Value=Path.GetFileName(input.FileName);q.Parameters.Add("@html",SqlDbType.NVarChar,-1).Value=html;q.Parameters.Add("@original",SqlDbType.NVarChar,-1).Value=input.Html;q.Parameters.Add("@user",SqlDbType.BigInt).Value=user;q.Parameters.Add("@co",SqlDbType.BigInt).Value=company;
            var id=Convert.ToInt64(await q.ExecuteScalarAsync(token));
            foreach(var asset in importer.Assets) { await using var a=new SqlCommand("INSERT dbo.TDINPublicTemplateAsset(RevisionID,AssetKey,ContentType,Data) VALUES(@id,@key,@type,@data)",db,tx);a.Parameters.Add("@id",SqlDbType.BigInt).Value=id;a.Parameters.Add("@key",SqlDbType.VarChar,64).Value=asset.Key;a.Parameters.Add("@type",SqlDbType.VarChar,128).Value=asset.Value.Type;a.Parameters.Add("@data",SqlDbType.VarBinary,-1).Value=asset.Value.Bytes;await a.ExecuteNonQueryAsync(token); }
            await tx.CommitAsync(token); return Ok(new {revisionId=id,assets=importer.Assets.Count});
        } catch(TemplateImportException e) {return BadRequest(new {message=e.Message});}
          catch(HttpRequestException) {return BadRequest(new {message="ดาวน์โหลดไฟล์ประกอบไม่สำเร็จ กรุณาตรวจสอบการเชื่อมต่ออินเทอร์เน็ต"});}
          catch(TaskCanceledException) when(!token.IsCancellationRequested) {return BadRequest(new {message="ดาวน์โหลดไฟล์ประกอบหมดเวลา กรุณาลองใหม่"});}
    }

    private sealed class TemplateImportException(string message):Exception(message);
    private sealed class OfflineResourceImporter {
        public Dictionary<string,(string Type,byte[] Bytes)> Assets {get;} = new();
        private readonly Dictionary<string,string> cache=new();
        private string[] iconWeights = ["regular"];
        private int total;
        private static bool IsPublic(IPAddress address) {
            if(address.IsIPv4MappedToIPv6) address=address.MapToIPv4();
            if(IPAddress.IsLoopback(address) || address.Equals(IPAddress.Any) || address.Equals(IPAddress.IPv6Any) || address.IsIPv6LinkLocal || address.IsIPv6SiteLocal || address.IsIPv6Multicast)return false;
            var b=address.GetAddressBytes();
            if(address.AddressFamily==AddressFamily.InterNetworkV6) return (b[0]&0xfe)!=0xfc;
            return b[0] is not (0 or 10 or 127) && !(b[0]==169 && b[1]==254) && !(b[0]==172 && b[1]>=16 && b[1]<=31) && !(b[0]==192 && b[1]==168) && !(b[0]==100 && b[1]>=64 && b[1]<=127) && b[0]<224;
        }
        private static HttpClient Client() {
            var handler=new SocketsHttpHandler {AllowAutoRedirect=false, ConnectTimeout=TimeSpan.FromSeconds(10),ConnectCallback=async (ctx,ct)=> {
                var ips=await Dns.GetHostAddressesAsync(ctx.DnsEndPoint.Host,ct); if(ips.Length==0 || ips.Any(ip=>!IsPublic(ip)))throw new TemplateImportException("ปลายทางไฟล์ประกอบไม่อนุญาต");
                var socket=new Socket(SocketType.Stream,ProtocolType.Tcp);try {await socket.ConnectAsync(new IPEndPoint(ips[0],ctx.DnsEndPoint.Port),ct);return new NetworkStream(socket,ownsSocket:true);} catch {socket.Dispose();throw;}
            }};
            return new HttpClient(handler) {Timeout=TimeSpan.FromSeconds(30)};
        }
        public async Task<string> Import(string source,CancellationToken token) {
            iconWeights=new[]{"regular","thin","light","bold","fill","duotone"}.Where(w=>Regex.IsMatch(source,@"\bph-"+w+@"\b",RegexOptions.IgnoreCase,TimeSpan.FromSeconds(2))).ToArray();
            if(iconWeights.Length==0)iconWeights=["regular"];
            var matches=ResourceTag.Matches(source).Cast<Match>().ToArray();
            if(matches.Length>100)throw new TemplateImportException("ไฟล์อ้างอิงทรัพยากรมากเกินไป");
            foreach(var m in matches.Reverse()) {
                if(m.Value.StartsWith("<link",StringComparison.OrdinalIgnoreCase) && !Regex.IsMatch(m.Value,"\\brel\\s*=\\s*[\"']stylesheet[\"']",RegexOptions.IgnoreCase,TimeSpan.FromSeconds(2))) {
                    source=source.Remove(m.Index,m.Length);
                    continue;
                }
                var url=WebUtility.HtmlDecode(m.Groups["url"].Value); if(url.StartsWith("data:",StringComparison.OrdinalIgnoreCase))continue;
                if(!Uri.TryCreate(url.StartsWith("//")?"https:"+url:url,UriKind.Absolute,out var uri))throw new TemplateImportException("พบไฟล์ประกอบแบบอ้างอิงภายใน กรุณาแนบเป็นข้อมูลใน HTML");
                string replacement;
                if(uri.Host.Equals("code.iconify.design",StringComparison.OrdinalIgnoreCase) && uri.AbsolutePath.StartsWith("/iconify-icon/",StringComparison.OrdinalIgnoreCase)) {
                    replacement=await ImportIconify(source,token);
                } else replacement=await Fetch(uri,0,token);
                var group=m.Groups["url"];source=source.Remove(group.Index,group.Length).Insert(group.Index,replacement);
            }
            return PlaceholderImage.Replace(source,"$1$2$2");
        }
        private async Task<string> ImportIconify(string source,CancellationToken token) {
            var names=Regex.Matches(source,"\\bicon\\s*(?:=|:)\\s*[\"'](?<icon>[a-z0-9]+(?:-[a-z0-9]+)*:[a-z0-9]+(?:-[a-z0-9]+)*)[\"']",RegexOptions.IgnoreCase,TimeSpan.FromSeconds(2))
                .Select(m=>m.Groups["icon"].Value.ToLowerInvariant()).Distinct().ToArray();
            if(names.Length>100)throw new TemplateImportException("จำนวนไอคอนในต้นแบบมากเกินไป");
            var icons=new Dictionary<string,string>();
            foreach(var name in names) {
                var parts=name.Split(':');
                var data=await Fetch(new Uri($"https://api.iconify.design/{parts[0]}/{parts[1]}.svg"),0,token);
                icons[name]=Encoding.UTF8.GetString(Convert.FromBase64String(data[(data.IndexOf(',')+1)..]));
            }
            var script="const icons="+JsonSerializer.Serialize(icons)+";if(!customElements.get('iconify-icon'))customElements.define('iconify-icon',class extends HTMLElement{static get observedAttributes(){return ['icon'];}connectedCallback(){this.render()}attributeChangedCallback(){this.render()}render(){const svg=icons[(this.getAttribute('icon')||'').toLowerCase()];const root=this.shadowRoot||this.attachShadow({mode:'open'});root.innerHTML=svg?'<style>:host{display:inline-block;width:1em;height:1em;vertical-align:-.125em}svg{width:100%;height:100%}</style>'+svg:'';}});";
            return "data:application/javascript;base64,"+Convert.ToBase64String(Encoding.UTF8.GetBytes(script));
        }
        private async Task<string> Fetch(Uri uri,int depth,CancellationToken token) {
            if(uri.Scheme!=Uri.UriSchemeHttps || !uri.IsDefaultPort || !AllowedHosts.Contains(uri.Host,StringComparer.OrdinalIgnoreCase))throw new TemplateImportException("พบแหล่งไฟล์ที่ยังไม่รองรับ: "+uri.Host);
            if(depth>4 || cache.Count>100)throw new TemplateImportException("ไฟล์ประกอบซ้อนกันมากเกินไป");
            if(cache.TryGetValue(uri.AbsoluteUri,out var existing))return existing;
            using var client=Client(); using var request=new HttpRequestMessage(HttpMethod.Get,uri);request.Headers.TryAddWithoutValidation("User-Agent","Mozilla/5.0");
            using var response=await client.SendAsync(request,HttpCompletionOption.ResponseHeadersRead,token);
            if((int)response.StatusCode is >= 300 and < 400 && response.Headers.Location is not null) {
                var redirected=new Uri(uri,response.Headers.Location);
                return await Fetch(redirected,depth+1,token);
            }
            if(!response.IsSuccessStatusCode)throw new TemplateImportException("ดาวน์โหลดไฟล์ประกอบไม่สำเร็จ: "+uri.Host);
            if(response.Content.Headers.ContentLength>MaxAssetBytes)throw new TemplateImportException("ไฟล์ประกอบใหญ่เกินกำหนด");
            await using var stream=await response.Content.ReadAsStreamAsync(token);using var buffer=new MemoryStream();var chunk=new byte[16384];int read;
            while((read=await stream.ReadAsync(chunk,token))>0){if(buffer.Length+read>MaxAssetBytes || total+buffer.Length+read>MaxTotalBytes)throw new TemplateImportException("ไฟล์ประกอบมีขนาดรวมเกินกำหนด");await buffer.WriteAsync(chunk.AsMemory(0,read),token);}
            var bytes=buffer.ToArray();total+=bytes.Length;var type=response.Content.Headers.ContentType?.MediaType ?? "application/octet-stream";
            if(uri.Host.Equals("unpkg.com",StringComparison.OrdinalIgnoreCase) && uri.AbsolutePath.Contains("@phosphor-icons/web",StringComparison.OrdinalIgnoreCase) && uri.AbsolutePath.EndsWith("/src/index.js",StringComparison.OrdinalIgnoreCase)) {
                var version=Regex.Match(uri.AbsolutePath,"web@(?<v>[0-9]+\\.[0-9]+\\.[0-9]+)",RegexOptions.None,TimeSpan.FromSeconds(2));
                if(!version.Success)throw new TemplateImportException("ไม่สามารถระบุรุ่นไอคอนสำหรับใช้ออฟไลน์");
                var links=new List<string>();
                foreach(var weight in iconWeights) links.Add(await Fetch(new Uri($"https://cdn.jsdelivr.net/npm/@phosphor-icons/web@{version.Groups["v"].Value}/src/{weight}/style.css"),depth+1,token));
                bytes=Encoding.UTF8.GetBytes("for(const href of "+JsonSerializer.Serialize(links)+"){const l=document.createElement('link');l.rel='stylesheet';l.href=href;document.head.appendChild(l);}");
                type="application/javascript";
            }
            if(type.Equals("text/css",StringComparison.OrdinalIgnoreCase)) {
                var css=Encoding.UTF8.GetString(bytes);foreach(var m in CssUrl.Matches(css).Cast<Match>().Reverse()) {var g=m.Groups["url"];var value=g.Value;if(value.StartsWith("data:") || value.StartsWith('#'))continue;var nested=new Uri(uri,value);var data=await Fetch(nested,depth+1,token);css=css.Remove(g.Index,g.Length).Insert(g.Index,data);}bytes=Encoding.UTF8.GetBytes(css);
            }
            var key=Convert.ToHexString(SHA256.HashData(bytes));Assets[key]=(type,bytes);var encoded="data:"+type+";base64,"+Convert.ToBase64String(bytes);cache[uri.AbsoluteUri]=encoded;return encoded;
        }
    }
}
