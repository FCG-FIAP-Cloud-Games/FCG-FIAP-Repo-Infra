using System.Text.Json;

namespace FCG.Gateway.Authorizer.Authentication;

internal static class BearerTokenReader
{
    internal static string? Read(JsonElement request)
    {
        if (request.ValueKind != JsonValueKind.Object) return null;
        var fields = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var field in request.EnumerateObject())
            if (!fields.Add(field.Name) || field.Name.Equals("multiValueHeaders", StringComparison.OrdinalIgnoreCase))
                return null;

        if (!request.TryGetProperty("version", out var version) || version.ValueKind != JsonValueKind.String || !version.ValueEquals("2.0") ||
            !request.TryGetProperty("type", out var type) || type.ValueKind != JsonValueKind.String || !type.ValueEquals("REQUEST") ||
            !request.TryGetProperty("headers", out var headers) || headers.ValueKind != JsonValueKind.Object)
            return null;

        string? token = null;
        foreach (var header in headers.EnumerateObject())
        {
            if (!header.Name.Equals("Authorization", StringComparison.OrdinalIgnoreCase)) continue;
            if (token != null || header.Value.ValueKind != JsonValueKind.String) return null;
            var value = header.Value.GetString()!;
            if (!value.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase)) return null;
            token = value[7..];
            if (token.Length is 0 or > 8192 || token.Any(c =>
                !char.IsAsciiLetterOrDigit(c) && c is not ('-' or '_' or '.'))) return null;
        }
        return token;
    }
}
