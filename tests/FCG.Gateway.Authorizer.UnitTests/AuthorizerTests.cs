using System.Buffers.Text;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Amazon.Lambda.Serialization.SystemTextJson;
using FCG.Gateway.Authorizer.Authentication;
using FCG.Gateway.Authorizer.Configuration;
using FCG.Gateway.Authorizer.Keys;
using Microsoft.IdentityModel.Tokens;
using Xunit;

namespace FCG.Gateway.Authorizer.UnitTests;

public sealed class TestIssuer : IDisposable
{
    private readonly RSA _rsa = RSA.Create(2048);
    public const long Epoch = 1800000000;
    public const string User = "5356b10a-bcac-4197-82b5-fad652bfaecc";
    public const string Header = """{"alg":"RS256","kid":"users-demo-v1","typ":"JWT"}""";

    public byte[] Jwks()
    {
        var key = _rsa.ExportParameters(false);
        return JsonSerializer.SerializeToUtf8Bytes(new { keys = new[] { new {
            kid = "users-demo-v1", kty = "RSA", use = "sig", alg = "RS256",
            n = Base64Url.EncodeToString(key.Modulus!), e = Base64Url.EncodeToString(key.Exponent!)
        } } });
    }

    // Mesmo construtor, tipos e nomes usados por ServicoTokenJwt da UsersAPI.
    public string UsersToken(string role = "Usuario", string algorithm = "RS256")
    {
        var start = DateTimeOffset.FromUnixTimeSeconds(Epoch).UtcDateTime;
        var credentials = new SigningCredentials(new RsaSecurityKey(_rsa)
        {
            KeyId = "users-demo-v1", CryptoProviderFactory = new() { CacheSignatureProviders = false }
        }, algorithm);
        var jwt = new JwtSecurityToken("FIAP.CloudGames", "FIAP.CloudGames.Api",
            [new Claim("sub", User), new Claim("role", role), new Claim("jti", Guid.NewGuid().ToString()),
             new Claim("iat", Epoch.ToString(), ClaimValueTypes.Integer64)],
            start, start.AddMinutes(15), credentials);
        return new JwtSecurityTokenHandler().WriteToken(jwt);
    }

    public static Dictionary<string, object> Claims() => new()
    {
        ["iss"] = "FIAP.CloudGames", ["aud"] = "FIAP.CloudGames.Api",
        ["sub"] = User, ["role"] = "Usuario", ["jti"] = "test-id",
        ["iat"] = Epoch, ["exp"] = Epoch + 900
    };

    // Assina fixtures com JSON bruto para preservar duplicatas no documento de teste.
    public string Signed(string payload, string header = Header)
    {
        static string Encode(string s) => Base64Url.EncodeToString(Encoding.UTF8.GetBytes(s));
        var message = Encode(header) + "." + Encode(payload);
        var signature = _rsa.SignData(Encoding.ASCII.GetBytes(message), HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        return message + "." + Base64Url.EncodeToString(signature);
    }

    public void Dispose() => _rsa.Dispose();
}

public class AuthorizerTests : IClassFixture<TestIssuer>
{
    private sealed class Clock : TimeProvider
    {
        public long Seconds = TestIssuer.Epoch;
        public override DateTimeOffset GetUtcNow() => DateTimeOffset.FromUnixTimeSeconds(Seconds);
    }

    private sealed class Source(TestIssuer issuer) : IPublicKeyProvider
    {
        public Exception? Failure;
        public int Calls;
        public Task<ReadOnlyMemory<byte>> ReadAsync(CancellationToken ct)
        {
            Calls++;
            if (Failure != null) throw Failure;
            return Task.FromResult<ReadOnlyMemory<byte>>(issuer.Jwks());
        }
    }

    private readonly Clock _clock = new();
    private readonly Source _source;
    private readonly TestIssuer _issuer;
    private readonly List<string> _logs = [];
    private readonly Function _function;
    private static readonly DefaultLambdaJsonSerializer Serializer = new();

    public AuthorizerTests(TestIssuer issuer)
    {
        _issuer = issuer;
        _source = new Source(issuer);
        var cache = new JwksCache(_source, KeyDocuments.Options, _clock);
        _function = new Function(new JwtValidator(cache, new JwtOptions(), _clock), _logs.Add);
    }

    private async Task<string> Invoke(string headers, string version = "2.0")
    {
        var json = "{\"version\":\"" + version + "\",\"type\":\"REQUEST\",\"headers\":" + headers + "}";
        using var input = new MemoryStream(Encoding.UTF8.GetBytes(json));
        var response = await _function.FunctionHandler(Serializer.Deserialize<JsonElement>(input));
        using var output = new MemoryStream();
        Serializer.Serialize(response, output);
        return Encoding.UTF8.GetString(output.ToArray());
    }

    private Task<string> Send(string token) => Invoke(JsonSerializer.Serialize(new { authorization = "Bearer " + token }));
    private const string Allow = """{"isAuthorized":true}""";
    private const string Deny = """{"errorMessage":"Unauthorized"}""";

    [Theory]
    [InlineData("Usuario")]
    [InlineData("Administrador")]
    public async Task MatchesUsersEmissionAndReusesOnlyKeys(string role)
    {
        var jwt = _issuer.UsersToken(role);
        Assert.Equal(Allow, await Send(jwt));
        Assert.Equal(Allow, await Invoke(JsonSerializer.Serialize(new Dictionary<string,string> {
            ["Authorization"] = "bearer " + jwt, ["X-User-Role"] = "Administrador", ["X-User-Id"] = "injected" })));
        Assert.Equal(1, _source.Calls);
        Assert.Equal(Deny, await Invoke("""{"X-User-Role":"Administrador","X-User-Id":"injected"}"""));
        Assert.Equal(["jwt.invalid"], _logs);
    }

    [Theory]
    [InlineData("{}")]
    [InlineData("null")]
    [InlineData("{\"Authorization\":null}")]
    [InlineData("{\"Authorization\":\"\"}")]
    [InlineData("{\"Authorization\":[\"Bearer a.b.c\"]}")]
    [InlineData("{\"Authorization\":\"Basic abc\"}")]
    [InlineData("{\"Authorization\":\"Bearer \"}")]
    [InlineData("{\"Authorization\":\"Bearer a.b\"}")]
    [InlineData("{\"Authorization\":\"Bearer e30.e30.XX\"}")]
    [InlineData("{\"Authorization\":\"Bearer a.b.c, Bearer d.e.f\"}")]
    public async Task RejectsBadCredentialsWithoutFetchingKeys(string headers)
    {
        Assert.Equal(Deny, await Invoke(headers));
        Assert.Equal(0, _source.Calls);
        Assert.Equal(["jwt.invalid"], _logs);
    }

    [Fact]
    public async Task RejectsRepeatedHeadersAndOtherVersions()
    {
        var jwt = _issuer.UsersToken();
        var field = "\"Authorization\":\"Bearer " + jwt + "\"";
        Assert.Equal(Deny, await Invoke("{" + field + "," + field + "}"));
        Assert.Equal(Deny, await Invoke("{" + field + "," + field.Replace("Authorization","authorization") + "}"));
        Assert.Equal(Deny, await Invoke("{" + field + "}", "1.0"));
        Assert.Equal(Deny, await Send(jwt + ",Bearer " + jwt));
        Assert.Equal(0, _source.Calls);
    }

    [Fact]
    public async Task RejectsTamperingAndDifferentSignerWithSameKid()
    {
        var token = _issuer.UsersToken();
        var parts = token.Split('.');
        var bytes = Base64Url.DecodeFromChars(parts[2]);
        bytes[0] ^= 1;
        parts[2] = Base64Url.EncodeToString(bytes);
        Assert.Equal(Deny, await Send(string.Join(".", parts)));
        using var other = new TestIssuer();
        Assert.Equal(Deny, await Send(other.UsersToken()));
        Assert.Equal(Allow, await Send(token));
        Assert.Equal(["jwt.invalid", "jwt.invalid"], _logs);
    }

    [Fact]
    public async Task RejectsOtherAlgorithms()
    {
        var start = _clock.GetUtcNow().UtcDateTime;
        var credentials = new SigningCredentials(new SymmetricSecurityKey(RandomNumberGenerator.GetBytes(32))
            { KeyId = "users-demo-v1" }, "HS256");
        foreach (var signing in new[] { credentials, null })
        {
            var jwt = new JwtSecurityToken("FIAP.CloudGames", "FIAP.CloudGames.Api",
                [new Claim("sub", TestIssuer.User), new Claim("role", "Usuario"),
                 new Claim("iat", TestIssuer.Epoch.ToString(), ClaimValueTypes.Integer64), new Claim("jti", "j")],
                start, start.AddMinutes(15), signing);
            Assert.Equal(Deny, await Send(new JwtSecurityTokenHandler().WriteToken(jwt)));
        }
        Assert.Equal(Deny, await Send(_issuer.UsersToken(algorithm: "RS512")));
        Assert.Equal(0, _source.Calls);
    }

    [Theory]
    [InlineData("iss")]
    [InlineData("aud")]
    [InlineData("sub")]
    [InlineData("role")]
    [InlineData("jti")]
    [InlineData("iat")]
    [InlineData("exp")]
    public async Task RejectsMissingOrDuplicateClaims(string name)
    {
        var claims = TestIssuer.Claims();
        var original = JsonSerializer.Serialize(claims);
        claims.Remove(name);
        Assert.Equal(Deny, await Send(_issuer.Signed(JsonSerializer.Serialize(claims))));
        Assert.Equal(Deny, await Send(_issuer.Signed("{\"" + name + "\":null," + original[1..])));
    }

    [Theory]
    [InlineData("iss", "other")]
    [InlineData("aud", "FIAP.CloudGames.Api/")]
    [InlineData("aud", "other")]
    [InlineData("sub", "not-guid")]
    [InlineData("sub", "00000000-0000-0000-0000-000000000000")]
    [InlineData("role", "Admin")]
    [InlineData("jti", " ")]
    [InlineData("iat", "1800000000")]
    [InlineData("iat", 0)]
    [InlineData("iat", 1800000000.1)]
    [InlineData("exp", 1800000901)]
    [InlineData("exp", 1800000000)]
    [InlineData("nbf", "invalid")]
    public async Task RejectsInvalidValuesAndArrays(string name, object value)
    {
        var claims = TestIssuer.Claims();
        var previous = claims.GetValueOrDefault(name);
        claims[name] = value;
        Assert.Equal(Deny, await Send(_issuer.Signed(JsonSerializer.Serialize(claims))));
        claims[name] = new[] { previous, previous };
        Assert.Equal(Deny, await Send(_issuer.Signed(JsonSerializer.Serialize(claims))));
    }

    [Theory]
    [InlineData(-31, false)]
    [InlineData(-30, true)]
    [InlineData(0, true)]
    [InlineData(930, true)]
    [InlineData(931, false)]
    public async Task EnforcesLifetimeAtSkewBoundary(int offset, bool expected)
    {
        _clock.Seconds += offset;
        Assert.Equal(expected ? Allow : Deny, await Send(_issuer.UsersToken()));
    }

    [Theory]
    [InlineData("nbf", 30, true)]
    [InlineData("nbf", 31, false)]
    [InlineData("iat", 30, true)]
    [InlineData("iat", 31, false)]
    public async Task ChecksOptionalNotBeforeAndIssuedAt(string claim, int delta, bool expected)
    {
        var claims = TestIssuer.Claims();
        claims[claim] = TestIssuer.Epoch + delta;
        Assert.Equal(expected ? Allow : Deny, await Send(_issuer.Signed(JsonSerializer.Serialize(claims))));
    }

    [Theory]
    [InlineData("{\"alg\":\"RS256\"}")]
    [InlineData("{\"alg\":\"RS256\",\"kid\":\"unknown\"}")]
    [InlineData("{\"alg\":\"RS256\",\"kid\":\"bad\",\"kid\":\"users-demo-v1\"}")]
    [InlineData("{\"alg\":\"none\",\"alg\":\"RS256\",\"kid\":\"users-demo-v1\"}")]
    [InlineData("{\"alg\":\"RS256\",\"kid\":\"users-demo-v1\",\"jku\":\"https://example.org\"}")]
    [InlineData("{\"alg\":\"RS256\",\"kid\":\"users-demo-v1\",\"jwk\":{}}")]
    public async Task RejectsUntrustedOrAmbiguousHeaders(string header)
    {
        Assert.Equal(Deny, await Send(_issuer.Signed(JsonSerializer.Serialize(TestIssuer.Claims()), header)));
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task FailsClosedWithoutLoggingCredentials(bool unavailable)
    {
        var token = _issuer.UsersToken();
        _source.Failure = unavailable ? new HttpRequestException(token) : new InvalidOperationException(token);
        var error = await Assert.ThrowsAsync<InvalidOperationException>(() => Send(token));
        Assert.Equal([unavailable ? "jwks.unavailable" : "jwt.internal_error"], _logs);
        Assert.DoesNotContain(token, error.ToString());
        Assert.Null(error.InnerException);
    }

    [Fact]
    public async Task RevalidatesSameTokenAfterExpirationEvenWithCachedKey()
    {
        var token = _issuer.UsersToken();
        _clock.Seconds += 930;
        Assert.Equal(Allow, await Send(token));
        _clock.Seconds++;
        Assert.Equal(Deny, await Send(token));
        Assert.Equal(1, _source.Calls);
    }

    [Fact]
    public async Task AcceptsAbsentNbfAndRejectsMalformedCompactEncoding()
    {
        var jwt = _issuer.Signed(JsonSerializer.Serialize(TestIssuer.Claims()));
        Assert.Equal(Allow, await Send(jwt));
        Assert.Equal(Deny, await Send(jwt + "="));
        Assert.Equal(Deny, await Send(jwt + ".extra"));
        Assert.Equal(Deny, await Send(new string('a', 8193)));
        Assert.Equal(Deny, await Send(_issuer.Signed("{")));
        Assert.Equal(Deny, await Send(_issuer.Signed("null")));
    }

    [Fact]
    public void RejectsConfigurationDrift() =>
        Assert.Throws<ArgumentException>(() => (new JwtOptions { Algorithm = "HS256" }).Validate());
}
