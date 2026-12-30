using System.Buffers.Text;
using System.Security.Cryptography;
using System.Text.Json;
using FCG.Gateway.Authorizer.Configuration;
using FCG.Gateway.Authorizer.Keys;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

namespace FCG.Gateway.Authorizer.Authentication;

internal sealed class JwtValidator(JwksCache cache, JwtOptions options, TimeProvider clock)
{
    private readonly JwtOptions _jwt = options.Validate();
    private readonly JsonWebTokenHandler _handler = new() { MapInboundClaims = false };
    private static readonly JsonDocumentOptions Strict = new() { AllowDuplicateProperties = false, MaxDepth = 16 };

    internal async Task<bool> ValidateAsync(string token)
    {
        // A leitura preliminar só pode recusar dados ou selecionar um kid local.
        var kid = Inspect(token);
        if (kid is null) return false;
        var key = await cache.ResolveAsync(kid);
        if (key is null) return false;

        using var rsa = RSA.Create();
        rsa.ImportSubjectPublicKeyInfo(Convert.FromBase64String(key.SubjectPublicKeyInfoBase64), out _);
        var parameters = new TokenValidationParameters
        {
            RequireSignedTokens = true,
            ValidateIssuerSigningKey = true,
            IssuerSigningKey = new RsaSecurityKey(rsa) { KeyId = kid },
            CryptoProviderFactory = new CryptoProviderFactory { CacheSignatureProviders = false },
            TryAllIssuerSigningKeys = false,
            ValidAlgorithms = [_jwt.Algorithm],
            ValidateIssuer = true, ValidIssuer = _jwt.Issuer,
            RequireAudience = true, ValidateAudience = true, ValidAudience = _jwt.Audience,
            IgnoreTrailingSlashWhenValidatingAudience = false,
            ValidateLifetime = true, RequireExpirationTime = true,
            ClockSkew = _jwt.ClockSkew,
            LifetimeValidator = (start, end, _, settings) =>
            {
                var now = clock.GetUtcNow().UtcDateTime;
                return end.HasValue && end.Value >= now - settings.ClockSkew &&
                    (!start.HasValue || (start <= end && start.Value <= now + settings.ClockSkew));
            },
            LogTokenId = false, IncludeTokenOnFailedValidation = false
        };
        var result = await _handler.ValidateTokenAsync(token, parameters);
        if (result.IsValid) return true;
        if (result.Exception is SecurityTokenException or ArgumentException or FormatException or JsonException)
            return false;
        throw new InvalidOperationException("Falha na validação da credencial.");
    }

    private string? Inspect(string token)
    {
        if (token.Length is 0 or > 8192) return null;
        var parts = token.Split('.');
        if (parts.Length != 3) return null;

        try
        {
            using var header = JsonDocument.Parse(Decode(parts[0]), Strict);
            using var payload = JsonDocument.Parse(Decode(parts[1]), Strict);
            _ = Decode(parts[2]);
            var h = header.RootElement;
            var p = payload.RootElement;
            if (!UniqueObject(h) || !UniqueObject(p) ||
                h.EnumerateObject().Any(f => f.Name is not ("kid" or "alg" or "typ")) ||
                Text(h, "alg") != _jwt.Algorithm ||
                (h.TryGetProperty("typ", out _) && Text(h, "typ") != "JWT")) return null;

            var kid = Text(h, "kid");
            return KeyId.IsValid(kid) && ValidClaims(p) ? kid : null;
        }
        catch (Exception ex) when (ex is JsonException or FormatException or InvalidOperationException or ArgumentException)
        {
            return null;
        }
    }

    private bool ValidClaims(JsonElement p)
    {
        if (Text(p, "iss") != _jwt.Issuer || Text(p, "aud") != _jwt.Audience ||
            !Guid.TryParse(Text(p, "sub"), out var sub) || sub == Guid.Empty ||
            Text(p, "role") is not ("Usuario" or "Administrador") ||
            string.IsNullOrWhiteSpace(Text(p, "jti"))) return false;

        if (!Timestamp(p, "iat", out var issued) || issued <= 0 ||
            !Timestamp(p, "exp", out var expires) || expires <= issued ||
            expires - issued > _jwt.AccessLifetime.TotalSeconds ||
            issued > (clock.GetUtcNow() + _jwt.ClockSkew).ToUnixTimeSeconds()) return false;

        return !p.TryGetProperty("nbf", out _) ||
            (Timestamp(p, "nbf", out var start) && start <= expires);
    }

    private static bool Timestamp(JsonElement p, string name, out long value)
    {
        value = 0;
        return p.TryGetProperty(name, out var field) && field.ValueKind == JsonValueKind.Number &&
            field.TryGetInt64(out value) && value >= DateTimeOffset.MinValue.ToUnixTimeSeconds() &&
            value <= DateTimeOffset.MaxValue.ToUnixTimeSeconds();
    }

    private static string? Text(JsonElement element, string name) =>
        element.TryGetProperty(name, out var field) && field.ValueKind == JsonValueKind.String
            ? field.GetString() : null;

    private static bool UniqueObject(JsonElement element)
    {
        var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        return element.ValueKind == JsonValueKind.Object && element.EnumerateObject().All(p => names.Add(p.Name));
    }

    private static byte[] Decode(string segment)
    {
        var bytes = Base64Url.DecodeFromChars(segment);
        if (bytes.Length == 0 || Base64Url.EncodeToString(bytes) != segment) throw new FormatException();
        return bytes;
    }
}
