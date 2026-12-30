using Amazon;
using Amazon.Runtime;
using Amazon.Runtime.Signing;
using FCG.Gateway.Authorizer.Configuration;
using System.Net;

namespace FCG.Gateway.Authorizer.Keys;

public sealed class S3JwksProvider : IPublicKeyProvider, IDisposable
{
    private readonly JwksOptions _options;
    private readonly Uri _objectUri;
    private readonly HttpClient _client;

    public S3JwksProvider(JwksOptions options)
        : this(options, new EnvironmentVariablesAWSCredentials(),
            new SocketsHttpHandler { AllowAutoRedirect = false, UseCookies = false }) { }

    internal S3JwksProvider(JwksOptions options, AWSCredentials credentials, HttpMessageHandler transport)
    {
        _options = options.Validate();
        _objectUri = new Uri($"https://{options.Bucket}.s3.{options.Region}.amazonaws.com/{options.ObjectKey}");
        var signer = new SigV4SigningHandler(credentials, RegionEndpoint.GetBySystemName(options.Region), "s3", transport);
        _client = new HttpClient(signer) { Timeout = Timeout.InfiniteTimeSpan };
    }

    public async Task<ReadOnlyMemory<byte>> ReadAsync(CancellationToken cancellationToken)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(_options.TimeoutMilliseconds);
        var ct = timeout.Token;
        try
        {
            using var response = await _client.GetAsync(_objectUri, HttpCompletionOption.ResponseHeadersRead, ct);
            if (response.StatusCode != HttpStatusCode.OK)
                throw new HttpRequestException("Leitura do JWKS recusada.", null, response.StatusCode);
            if (response.Content.Headers.ContentLength > _options.MaxBytes)
                throw new InvalidDataException("JWKS excede o limite.");

            await using var stream = await response.Content.ReadAsStreamAsync(ct);
            var buffer = new byte[_options.MaxBytes + 1];
            var count = await stream.ReadAtLeastAsync(buffer, buffer.Length, throwOnEndOfStream: false, cancellationToken: ct);
            if (count > _options.MaxBytes)
                throw new InvalidDataException("JWKS excede o limite.");
            return buffer.AsMemory(0, count);
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            throw new TimeoutException("Tempo esgotado na leitura do JWKS.");
        }
    }

    public void Dispose() => _client.Dispose();
}
