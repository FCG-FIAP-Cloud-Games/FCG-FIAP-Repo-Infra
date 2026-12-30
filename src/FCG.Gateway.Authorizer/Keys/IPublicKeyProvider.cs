namespace FCG.Gateway.Authorizer.Keys;

public interface IPublicKeyProvider
{
    Task<ReadOnlyMemory<byte>> ReadAsync(CancellationToken cancellationToken);
}

// SPKI imutável para não compartilhar buffers RSA mutáveis entre requisições.
public sealed record PublicKey(string Kid, string SubjectPublicKeyInfoBase64);

public sealed class JwksUnavailableException() : Exception("Conjunto de chaves indisponível.");
