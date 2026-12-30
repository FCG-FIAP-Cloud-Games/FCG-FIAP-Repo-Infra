using System.Collections.Frozen;
using System.Security.Cryptography;
using System.Text.Json;
using FCG.Gateway.Authorizer.Authentication;
using FCG.Gateway.Authorizer.Configuration;

namespace FCG.Gateway.Authorizer.Keys;

public sealed class JwksValidator(JwksOptions options)
{
    private readonly JwksOptions _limits = options.Validate();

    public FrozenDictionary<string, PublicKey> Validate(ReadOnlyMemory<byte> data)
    {
        if (data.Length > _limits.MaxBytes) throw Invalid();
        try
        {
            using var doc = JsonDocument.Parse(data, new JsonDocumentOptions { MaxDepth = 4, AllowDuplicateProperties = false });
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object || root.EnumerateObject().Count() != 1 ||
                !root.TryGetProperty("keys", out var keys) || keys.ValueKind != JsonValueKind.Array ||
                keys.GetArrayLength() < 1 || keys.GetArrayLength() > _limits.MaxKeys)
                throw Invalid();

            var result = new Dictionary<string, PublicKey>(StringComparer.Ordinal);
            foreach (var entry in keys.EnumerateArray())
            {
                var key = ParseKey(entry);
                if (!result.TryAdd(key.Kid, key)) throw Invalid();
            }
            return result.ToFrozenDictionary(StringComparer.Ordinal);
        }
        catch (Exception ex) when (ex is JsonException or CryptographicException or FormatException
            or ArgumentException or InvalidOperationException)
        {
            throw Invalid();
        }
    }

    private static PublicKey ParseKey(JsonElement entry)
    {
        // Contrato fechado do Users. Exclui material privado, certificados e URLs.
        if (entry.ValueKind != JsonValueKind.Object || entry.EnumerateObject().Any(p =>
            p.Name is not ("kty" or "use" or "alg" or "kid" or "n" or "e"))) throw Invalid();

        string Field(string name) => entry.TryGetProperty(name, out var field) &&
            field.ValueKind == JsonValueKind.String ? field.GetString()! : throw Invalid();

        string kid = Field("kid");
        if (Field("kty") != "RSA" || Field("use") != "sig" || Field("alg") != "RS256" ||
            !KeyId.IsValid(kid)) throw Invalid();

        var modulus = Decode(Field("n"));
        var exponent = Decode(Field("e"));
        if (modulus.Length < 256 || (modulus.Length == 256 && modulus[0] < 128) ||
            modulus[^1] % 2 == 0 || exponent[^1] % 2 == 0 ||
            (exponent.Length == 1 && exponent[0] < 3) || exponent.Length >= modulus.Length) throw Invalid();

        using var rsa = RSA.Create();
        rsa.ImportParameters(new RSAParameters { Modulus = modulus, Exponent = exponent });
        if (rsa.KeySize < 2048) throw Invalid();
        return new PublicKey(kid, Convert.ToBase64String(rsa.ExportSubjectPublicKeyInfo()));
    }

    private static byte[] Decode(string text)
    {
        var bytes = System.Buffers.Text.Base64Url.DecodeFromChars(text);
        if (bytes.Length == 0 || bytes[0] == 0 || System.Buffers.Text.Base64Url.EncodeToString(bytes) != text)
            throw Invalid();
        return bytes;
    }

    private static InvalidDataException Invalid() => new("Conjunto JWKS inválido.");
}
