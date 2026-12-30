using Microsoft.IdentityModel.Tokens;

namespace FCG.Gateway.Authorizer.Configuration;

public sealed record JwtOptions
{
    public string Algorithm { get; init; } = SecurityAlgorithms.RsaSha256;
    public string Issuer { get; init; } = "FIAP.CloudGames";
    public string Audience { get; init; } = "FIAP.CloudGames.Api";
    public TimeSpan AccessLifetime { get; init; } = TimeSpan.FromMinutes(15);
    public TimeSpan ClockSkew { get; init; } = TimeSpan.FromSeconds(30);

    public JwtOptions Validate()
    {
        if (this != new JwtOptions())
            throw new ArgumentException("Configuração incompatível com o contrato JWT do FCG.");
        return this;
    }
}
