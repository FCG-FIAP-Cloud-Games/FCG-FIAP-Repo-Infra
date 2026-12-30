using System.Collections.Frozen;
using FCG.Gateway.Authorizer.Authentication;
using FCG.Gateway.Authorizer.Configuration;
using FCG.Gateway.Authorizer.Observability;

namespace FCG.Gateway.Authorizer.Keys;

public sealed class JwksCache(IPublicKeyProvider source, JwksOptions options, TimeProvider clock)
{
    private sealed record Snapshot(FrozenDictionary<string, PublicKey> Keys, DateTimeOffset LoadedAt);

    private readonly JwksOptions _options = options.Validate();
    private readonly JwksValidator _validator = new(options);
    private readonly SemaphoreSlim _gate = new(1, 1);
    private Snapshot? _snapshot;
    private DateTimeOffset? _lastAttempt;
    private bool _failed;

    // null indica kid inválido ou ausente. Falha operacional sem fonte confiável é distinta.
    public async Task<PublicKey?> ResolveAsync(string? kid, CancellationToken cancellationToken = default)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (kid is null || !KeyId.IsValid(kid)) return null;

        await _gate.WaitAsync(cancellationToken);
        try
        {
            var now = clock.GetUtcNow();
            if (_snapshot is { } current && now >= current.LoadedAt &&
                now - current.LoadedAt < TimeSpan.FromSeconds(_options.RefreshSeconds) &&
                current.Keys.TryGetValue(kid, out var hit))
                return hit;

            // Uma tentativa por janela para todos os kids, inclusive durante falhas.
            if (_lastAttempt is null || now < _lastAttempt ||
                now - _lastAttempt >= TimeSpan.FromSeconds(_options.MinRetrySeconds))
                await RefreshAsync(cancellationToken);

            now = clock.GetUtcNow();
            if (_snapshot is null || now < _snapshot.LoadedAt ||
                now - _snapshot.LoadedAt >= TimeSpan.FromSeconds(_options.MaxAgeSeconds))
                throw new JwksUnavailableException();

            if (_snapshot.Keys.TryGetValue(kid, out var key)) return key;
            if (_failed) throw new JwksUnavailableException();
            return null;
        }
        finally
        {
            _gate.Release();
        }
    }

    private async Task RefreshAsync(CancellationToken ct)
    {
        try
        {
            var bytes = await source.ReadAsync(ct);
            ct.ThrowIfCancellationRequested();
            var keys = _validator.Validate(bytes);
            _snapshot = new Snapshot(keys, clock.GetUtcNow());
            _failed = false;
            JwksMetrics.Record("success");
        }
        catch (Exception ex) when (ex is HttpRequestException or IOException or InvalidDataException
            or TimeoutException or Amazon.Runtime.AmazonClientException or Amazon.Runtime.AmazonServiceException)
        {
            ct.ThrowIfCancellationRequested();
            _failed = true;
            JwksMetrics.Record(ex is InvalidDataException ? "invalid" : "unavailable");
        }
        _lastAttempt = clock.GetUtcNow();
    }
}
