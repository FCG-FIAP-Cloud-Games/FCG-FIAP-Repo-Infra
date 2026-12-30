using System.Security.Cryptography;
using System.Text;
using FCG.Gateway.Authorizer.Keys;
using Xunit;
using static FCG.Gateway.Authorizer.UnitTests.KeyDocuments;

namespace FCG.Gateway.Authorizer.UnitTests;

public class JwksValidatorTests
{
    private readonly JwksValidator _validator = new(Options);

    [Fact]
    public void AcceptsPublicKeysAtBothLimits()
    {
        var document = Document(Enumerable.Range(0, 10).Select(x => $"kid-{x}").ToArray());
        var bytes = Encoding.UTF8.GetBytes(Encoding.UTF8.GetString(document).PadRight(65536));
        var keys = _validator.Validate(bytes);
        Assert.Equal(10, keys.Count);
        using var rsa = RSA.Create();
        rsa.ImportSubjectPublicKeyInfo(Convert.FromBase64String(keys["kid-0"].SubjectPublicKeyInfoBase64), out _);
        Assert.Equal(2048, rsa.KeySize);
        Assert.Throws<InvalidDataException>(() => _validator.Validate(bytes.Append((byte)' ').ToArray()));
    }

    [Theory]
    [InlineData("{")]
    [InlineData("null")]
    [InlineData("{}")]
    [InlineData("[]")]
    [InlineData("{\"keys\":[]}")]
    [InlineData("{\"keys\":[null]}")]
    [InlineData("{\"keys\":{}}")]
    public void RejectsMalformed(string document) =>
        Assert.Throws<InvalidDataException>(() => _validator.Validate(Encoding.UTF8.GetBytes(document)));

    [Theory]
    [InlineData("d")]
    [InlineData("p")]
    [InlineData("q")]
    [InlineData("dp")]
    [InlineData("dq")]
    [InlineData("qi")]
    [InlineData("oth")]
    [InlineData("k")]
    [InlineData("jku")]
    [InlineData("jwk")]
    [InlineData("x5u")]
    [InlineData("x5c")]
    [InlineData("alg")]
    [InlineData("use")]
    [InlineData("kty")]
    [InlineData("n")]
    [InlineData("e")]
    [InlineData("kid")]
    public void RejectsPrivateExternalOrInvalidFields(string field)
    {
        var key = Key();
        key[field] = "invalid!";
        Assert.Throws<InvalidDataException>(() => _validator.Validate(Single(key)));
    }

    [Fact]
    public void RejectsMissingKidWeakKeyAndDuplicates()
    {
        var key = Key();
        key.Remove("kid");
        Assert.Throws<InvalidDataException>(() => _validator.Validate(Single(key)));
        Assert.Throws<InvalidDataException>(() => _validator.Validate(Single(Key(weak: true))));
        Assert.Throws<InvalidDataException>(() => _validator.Validate(Document("a", "a")));
        var duplicate = Encoding.UTF8.GetString(Document("a")).Replace("\"kid\":", "\"kid\":\"other\",\"kid\":");
        Assert.Throws<InvalidDataException>(() => _validator.Validate(Encoding.UTF8.GetBytes(duplicate)));
    }

    [Theory]
    [InlineData("alg", "RS512")]
    [InlineData("alg", "HS256")]
    [InlineData("kty", "EC")]
    [InlineData("use", "enc")]
    [InlineData("kid", "")]
    [InlineData("e", "AQ")]
    [InlineData("n", "")]
    public void RejectsIncompatibleParameters(string field, string value)
    {
        var key = Key();
        key[field] = value;
        Assert.Throws<InvalidDataException>(() => _validator.Validate(Single(key)));
    }

    [Fact]
    public void EnforcesKeyCountAndConfiguration()
    {
        Assert.Throws<InvalidDataException>(() => _validator.Validate(Document(
            Enumerable.Range(0, 11).Select(i => $"key-{i}").ToArray())));
        Assert.Throws<ArgumentException>(() => (Options with { MaxKeys = 11 }).Validate());
        Assert.Throws<ArgumentException>(() => (Options with { MaxBytes = 65537 }).Validate());
        Assert.Throws<ArgumentException>(() => (Options with { ObjectKey = "../other" }).Validate());
        Assert.Throws<ArgumentException>(() => (Options with { Bucket = "https://example.org" }).Validate());
        Assert.Throws<ArgumentException>(() => (Options with { MaxAgeSeconds = 60 }).Validate());
    }
}
