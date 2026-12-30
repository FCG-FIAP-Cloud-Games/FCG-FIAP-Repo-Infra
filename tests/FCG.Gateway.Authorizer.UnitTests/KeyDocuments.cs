using System.Buffers.Text;
using System.Security.Cryptography;
using System.Text.Json;
using FCG.Gateway.Authorizer.Configuration;

namespace FCG.Gateway.Authorizer.UnitTests;

internal static class KeyDocuments
{
    public static readonly JwksOptions Options = new("fcg-test", "jwks/current.json", "us-east-1");
    private static readonly RSAParameters First = Generate(2048);
    private static readonly RSAParameters Second = Generate(2048);

    private static RSAParameters Generate(int bits)
    {
        using var rsa = RSA.Create(bits);
        return rsa.ExportParameters(false);
    }

    public static Dictionary<string, string> Key(string id = "a", bool weak = false)
    {
        var p = weak ? Generate(1024) : id == "b" ? Second : First;
        return new()
        {
            ["kid"] = id, ["kty"] = "RSA", ["use"] = "sig", ["alg"] = "RS256",
            ["n"] = Base64Url.EncodeToString(p.Modulus!), ["e"] = Base64Url.EncodeToString(p.Exponent!)
        };
    }

    public static byte[] Document(params string[] ids) =>
        JsonSerializer.SerializeToUtf8Bytes(new { keys = ids.Select(id => Key(id)) });

    public static byte[] Single(Dictionary<string, string> key) =>
        JsonSerializer.SerializeToUtf8Bytes(new { keys = new[] { key } });
}
