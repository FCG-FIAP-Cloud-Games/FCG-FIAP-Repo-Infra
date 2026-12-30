using System.Text.RegularExpressions;

namespace FCG.Gateway.Authorizer.Authentication;

internal static class KeyId
{
    // Mesmo alfabeto e comprimento de ConfiguracaoJwt da UsersAPI.
    internal static bool IsValid(string? kid) =>
        kid is { Length: > 0 and <= 128 } && Regex.IsMatch(kid, @"\A[A-Za-z0-9._-]+\z");
}
