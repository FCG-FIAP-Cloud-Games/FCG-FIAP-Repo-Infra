using System.Text.Json;
using System.Text.Json.Serialization;
using Amazon.Lambda.Core;
using Amazon.Lambda.Serialization.SystemTextJson;
using FCG.Gateway.Authorizer.Authentication;
using FCG.Gateway.Authorizer.Configuration;
using FCG.Gateway.Authorizer.Keys;

[assembly: LambdaSerializer(typeof(DefaultLambdaJsonSerializer))]

namespace FCG.Gateway.Authorizer;

public sealed record AuthorizerResponse(
    [property: JsonPropertyName("isAuthorized"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] bool? Authorized,
    [property: JsonPropertyName("errorMessage"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] string? Error);

public sealed class Function
{
    private readonly JwtValidator _validator;
    private readonly Action<string> _log;

    public Function()
    {
        var jwt = new JwtOptions().Validate();
        var options = JwksOptions.FromEnvironment();
        var cache = new JwksCache(new S3JwksProvider(options), options, TimeProvider.System);
        _validator = new JwtValidator(cache, jwt, TimeProvider.System);
        _log = Console.WriteLine;
    }

    internal Function(JwtValidator validator, Action<string> log)
    {
        _validator = validator;
        _log = log;
    }

    public async Task<AuthorizerResponse> FunctionHandler(JsonElement request)
    {
        try
        {
            var token = BearerTokenReader.Read(request);
            if (token is null || !await _validator.ValidateAsync(token))
            {
                _log("jwt.invalid");
                return new(null, "Unauthorized");
            }

            return new(true, null);
        }
        catch (JwksUnavailableException)
        {
            _log("jwks.unavailable");
            throw new InvalidOperationException("JWKS unavailable.");
        }
        catch (Exception)
        {
            // O runtime também registra exceções não tratadas. Não propagar dados do evento.
            _log("jwt.internal_error");
            throw new InvalidOperationException("Authorizer failed.");
        }
    }
}
