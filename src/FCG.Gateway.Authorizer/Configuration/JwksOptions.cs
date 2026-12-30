using System.Globalization;
using System.Text.RegularExpressions;

namespace FCG.Gateway.Authorizer.Configuration;

public sealed record JwksOptions(string Bucket, string ObjectKey, string Region)
{
    public int RefreshSeconds { get; init; } = 60;
    public int MaxAgeSeconds { get; init; } = 900;
    public int MinRetrySeconds { get; init; } = 5;
    public int TimeoutMilliseconds { get; init; } = 2000;
    public int MaxBytes { get; init; } = 65536;
    public int MaxKeys { get; init; } = 10;

    public static JwksOptions FromEnvironment()
    {
        static string? Read(string key) => Environment.GetEnvironmentVariable("JWKS_" + key);
        static int Number(string key, int fallback) => Read(key) is { } value
            ? int.Parse(value, NumberStyles.None, CultureInfo.InvariantCulture) : fallback;

        return new JwksOptions(Read("BUCKET") ?? "", Read("OBJECT_KEY") ?? "",
            Read("REGION") ?? Environment.GetEnvironmentVariable("AWS_REGION") ?? "")
        {
            RefreshSeconds = Number("REFRESH_SECONDS", 60),
            MaxAgeSeconds = Number("MAX_AGE_SECONDS", 900),
            MinRetrySeconds = Number("MIN_RETRY_SECONDS", 5),
            TimeoutMilliseconds = Number("TIMEOUT_MS", 2000),
            MaxBytes = Number("MAX_BYTES", 65536),
            MaxKeys = Number("MAX_KEYS", 10)
        }.Validate();
    }

    public JwksOptions Validate()
    {
        if (!Regex.IsMatch(Bucket, @"\A[a-z0-9][a-z0-9-]{1,61}[a-z0-9]\z") ||
            !Regex.IsMatch(Region, @"\A[a-z]{2}-[a-z0-9-]{1,24}-[0-9]+\z") ||
            !Regex.IsMatch(ObjectKey, @"\A[A-Za-z0-9._/-]{1,1024}\z") ||
            ObjectKey.Split('/').Any(s => s is "" or "." or ".."))
            throw new ArgumentException("Origem S3 inválida.");

        if (MinRetrySeconds < 1 || RefreshSeconds < MinRetrySeconds || MaxAgeSeconds <= RefreshSeconds ||
            TimeoutMilliseconds is < 1 or > 30000 || MaxBytes is < 1 or > 65536 || MaxKeys is < 1 or > 10)
            throw new ArgumentException("Limites JWKS inválidos.");
        return this;
    }
}
