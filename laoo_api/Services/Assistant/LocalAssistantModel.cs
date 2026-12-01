using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace LaooApi.Services.Assistant;

/// <summary>Calls only an explicit IPv4 loopback address, never a remote model.</summary>
public sealed class LocalAssistantModel(IConfiguration configuration)
{
    private Uri Origin()
    {
        var raw = configuration["Assistant:Endpoint"] ?? "http://127.0.0.1:11434";
        if (!Uri.TryCreate(raw, UriKind.Absolute, out var endpoint) ||
            endpoint.Scheme != Uri.UriSchemeHttp || endpoint.Host != "127.0.0.1" ||
            !string.IsNullOrEmpty(endpoint.UserInfo) || endpoint.AbsolutePath != "/" ||
            !string.IsNullOrEmpty(endpoint.Query) || !string.IsNullOrEmpty(endpoint.Fragment))
            throw new InvalidOperationException("Local assistant endpoint must be an HTTP IPv4 loopback origin.");
        return endpoint;
    }

    private static readonly HttpClient Client = new(new HttpClientHandler { AllowAutoRedirect = false, UseProxy = false }) { Timeout = TimeSpan.FromSeconds(90) };

    public async Task<float[][]?> EmbedAsync(string[] inputs, CancellationToken token)
    {
        var model = configuration["Assistant:EmbeddingModel"]?.Trim();
        if (string.IsNullOrEmpty(model)) return null;
        using var response = await Client.PostAsJsonAsync(new Uri(Origin(), "/api/embed"), new { model, input = inputs, truncate = false }, token);
        response.EnsureSuccessStatusCode();
        using var json = await JsonDocument.ParseAsync(await response.Content.ReadAsStreamAsync(token), cancellationToken: token);
        var vectors = json.RootElement.GetProperty("embeddings").Deserialize<float[][]>();
        if (vectors is null || vectors.Length != inputs.Length || vectors.Any(v => v is null || v.Length == 0 || v.Length != vectors[0].Length || v.Any(x => !float.IsFinite(x)))) throw new InvalidDataException("Invalid embedding response");
        return vectors;
    }

    public async Task<string?> InterpretAsync(string prompt, CancellationToken cancellationToken, object? format = null)
    {
        var model = configuration["Assistant:Model"]?.Trim();
        if (string.IsNullOrEmpty(model)) return null;
        var endpoint = Origin();
        if (string.IsNullOrWhiteSpace(prompt) || prompt.Length > (format is not null ? 16000 : 4000))
            throw new ArgumentException("Invalid assistant prompt.", nameof(prompt));

        var body = new Dictionary<string,object> {
            ["model"] = model, ["prompt"] = prompt, ["stream"] = false, ["think"] = false,
            ["options"] = new { num_predict = format is not null ? 384 : 128, num_ctx = format is not null ? 4096 : 2048, temperature = 0 }
        };
        if (format is not null) body["format"] = format;
        using var response = await Client.PostAsJsonAsync(new Uri(endpoint, "/api/generate"), body, cancellationToken);
        response.EnsureSuccessStatusCode();
        await using var stream = await response.Content.ReadAsStreamAsync(cancellationToken);
        using var json = await JsonDocument.ParseAsync(stream, cancellationToken: cancellationToken);
        if (!json.RootElement.TryGetProperty("response", out var text) || text.ValueKind != JsonValueKind.String)
            return null;
        var result = text.GetString();
        return result is { Length: <= 8000 } ? result : null;
    }
}
