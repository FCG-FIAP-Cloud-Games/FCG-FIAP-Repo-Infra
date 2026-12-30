using System.Diagnostics.Metrics;

namespace FCG.Gateway.Authorizer.Observability;

internal static class JwksMetrics
{
    private static readonly Meter Meter = new("FCG.Gateway.Authorizer");
    private static readonly Counter<long> Refreshes = Meter.CreateCounter<long>("jwks.refresh");

    internal static void Record(string result) =>
        Refreshes.Add(1, new KeyValuePair<string, object?>("result", result));
}
