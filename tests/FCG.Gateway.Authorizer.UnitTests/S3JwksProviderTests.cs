using System.Net;
using Amazon.Runtime;
using FCG.Gateway.Authorizer.Keys;
using Xunit;
using static FCG.Gateway.Authorizer.UnitTests.KeyDocuments;

namespace FCG.Gateway.Authorizer.UnitTests;

public class S3JwksProviderTests
{
    private sealed class Transport(Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> send)
        : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
            => send(request, ct);
    }

    private static S3JwksProvider Create(Transport handler, int timeout = 2000) =>
        new(Options with { TimeoutMilliseconds = timeout },
            new SessionAWSCredentials(Guid.NewGuid().ToString("N"), Guid.NewGuid().ToString("N"),
                Guid.NewGuid().ToString("N")), handler);

    [Fact]
    public async Task SignsOnlyConfiguredGetAndReadsPublicDocument()
    {
        var body = Document("a");
        using var provider = Create(new Transport((request, _) =>
        {
            Assert.Equal(HttpMethod.Get, request.Method);
            Assert.Equal("https://fcg-test.s3.us-east-1.amazonaws.com/jwks/current.json", request.RequestUri!.AbsoluteUri);
            Assert.True(request.Headers.Contains("Authorization"));
            Assert.True(request.Headers.Contains("X-Amz-Security-Token"));
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(body) });
        }));
        var cache = new JwksCache(provider, Options, TimeProvider.System);
        Assert.NotNull(await cache.ResolveAsync("a"));
    }

    [Theory]
    [InlineData(301)]
    [InlineData(403)]
    [InlineData(404)]
    [InlineData(503)]
    public async Task RejectsRedirectAndUnavailableObjects(int status)
    {
        using var provider = Create(new Transport((_, _) => Task.FromResult(new HttpResponseMessage((HttpStatusCode)status))));
        await Assert.ThrowsAsync<HttpRequestException>(() => provider.ReadAsync(default));
    }

    [Fact]
    public async Task RejectsOversizeStreamWithoutContentLength()
    {
        var content = new ByteArrayContent(new byte[65537]);
        content.Headers.ContentLength = null;
        using var provider = Create(new Transport((_, _) => Task.FromResult(new HttpResponseMessage { Content = content })));
        await Assert.ThrowsAsync<InvalidDataException>(() => provider.ReadAsync(default));
    }

    [Fact]
    public async Task DistinguishesTimeoutFromCallerCancellation()
    {
        using var provider = Create(new Transport(async (_, ct) =>
        {
            await Task.Delay(Timeout.Infinite, ct);
            throw new InvalidOperationException();
        }), 100);
        await Assert.ThrowsAsync<TimeoutException>(() => provider.ReadAsync(default));
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => provider.ReadAsync(new CancellationToken(true)));
    }
}
