using FCG.Gateway.Authorizer.Keys;
using Xunit;
using static FCG.Gateway.Authorizer.UnitTests.KeyDocuments;

namespace FCG.Gateway.Authorizer.UnitTests;

public class JwksCacheTests
{
    private sealed class Clock : TimeProvider
    {
        public int Seconds;
        public override DateTimeOffset GetUtcNow() => DateTimeOffset.UnixEpoch.AddSeconds(Seconds);
    }

    private sealed class Source : IPublicKeyProvider
    {
        public int Calls;
        public Func<Task<byte[]>> Read = () => Task.FromResult(Document("a"));
        public async Task<ReadOnlyMemory<byte>> ReadAsync(CancellationToken ct)
        {
            Interlocked.Increment(ref Calls);
            return await Read().WaitAsync(ct);
        }
    }

    private readonly Clock _time = new();
    private readonly Source _source = new();
    private readonly JwksCache _cache;
    public JwksCacheTests() => _cache = new(_source, Options, _time);

    [Fact]
    public async Task RefreshesOnlyOnDemandAndReplacesEntireSet()
    {
        var key = await _cache.ResolveAsync("a");
        Assert.NotNull(key);
        _time.Seconds = 59;
        Assert.Same(key, await _cache.ResolveAsync("a"));
        Assert.Equal(1, _source.Calls);
        _time.Seconds = 60;
        _source.Read = () => Task.FromResult(Document("a", "b"));
        Assert.NotNull(await _cache.ResolveAsync("a"));
        Assert.NotNull(await _cache.ResolveAsync("b"));
        Assert.Equal(2, _source.Calls);
        _time.Seconds = 120;
        _source.Read = () => Task.FromResult(Document("b"));
        Assert.Null(await _cache.ResolveAsync("a"));
        Assert.NotNull(await _cache.ResolveAsync("b"));
    }

    [Fact]
    public async Task ThrottlesUnknownKidsAcrossRequests()
    {
        Assert.Null(await _cache.ResolveAsync("https://example.org"));
        Assert.Equal(0, _source.Calls);
        await _cache.ResolveAsync("a");
        _time.Seconds = 4;
        Assert.Null(await _cache.ResolveAsync("b"));
        _time.Seconds = 5;
        _source.Read = () => Task.FromResult(Document("b"));
        Assert.NotNull(await _cache.ResolveAsync("b"));
        for (int i = 0; i < 100; i++) Assert.Null(await _cache.ResolveAsync($"unknown-{i}"));
        Assert.Equal(2, _source.Calls);
    }

    [Fact]
    public async Task ConcurrentCallsShareOneRead()
    {
        var pending = new TaskCompletionSource<byte[]>(TaskCreationOptions.RunContinuationsAsynchronously);
        _source.Read = () => pending.Task;
        var tasks = Enumerable.Range(0, 32).Select(_ => _cache.ResolveAsync("a")).ToArray();
        pending.SetResult(Document("a"));
        Assert.All(await Task.WhenAll(tasks), key => Assert.NotNull(key));
        Assert.Equal(1, _source.Calls);
    }

    [Theory]
    [InlineData("invalid")]
    [InlineData("timeout")]
    [InlineData("offline")]
    public async Task FailureNeverExtendsOriginalDeadline(string failure)
    {
        var first = await _cache.ResolveAsync("a");
        _source.Read = () => failure switch
        {
            "invalid" => Task.FromResult(Document("b", "b")),
            "timeout" => throw new TimeoutException(),
            _ => throw new HttpRequestException()
        };
        _time.Seconds = 60;
        Assert.Same(first, await _cache.ResolveAsync("a"));
        await Assert.ThrowsAsync<JwksUnavailableException>(() => _cache.ResolveAsync("b"));
        _time.Seconds = 899;
        Assert.Same(first, await _cache.ResolveAsync("a"));
        _time.Seconds = 900;
        await Assert.ThrowsAsync<JwksUnavailableException>(() => _cache.ResolveAsync("a"));
        Assert.Equal(3, _source.Calls);
        _time.Seconds = 904;
        _source.Read = () => Task.FromResult(Document("b"));
        Assert.NotNull(await _cache.ResolveAsync("b"));
    }

    [Fact]
    public async Task RechecksAgeAfterSlowFailure()
    {
        await _cache.ResolveAsync("a");
        _time.Seconds = 899;
        _source.Read = () => { _time.Seconds++; throw new TimeoutException(); };
        await Assert.ThrowsAsync<JwksUnavailableException>(() => _cache.ResolveAsync("a"));
    }

    [Fact]
    public async Task ColdFailureIsThrottledAndClosed()
    {
        _source.Read = () => throw new HttpRequestException();
        await Assert.ThrowsAsync<JwksUnavailableException>(() => _cache.ResolveAsync("a"));
        await Assert.ThrowsAsync<JwksUnavailableException>(() => _cache.ResolveAsync("b"));
        Assert.Equal(1, _source.Calls);
    }
}
