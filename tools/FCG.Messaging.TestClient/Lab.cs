using Amazon;
using Amazon.SecurityToken;
using Amazon.SecurityToken.Model;
using Amazon.SimpleNotificationService;
using Amazon.SQS;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace FCG.Messaging.TestClient;

public record QueueRoute(string Event, string Name, string Arn, string Url, string DlqUrl, string DlqArn);

public record Lab(string Prefix, string Environment, string AccountId, string Region,
    Dictionary<string, string> Topics, Dictionary<string, QueueRoute> Queues,
    bool ProbeEnabled, string ProbeQueue)
{
    public static Lab Load(string file) =>
        JsonSerializer.Deserialize<Lab>(File.ReadAllText(file), JsonSerializerOptions.Web)
        ?? throw new InvalidDataException("Configuração vazia.");

    public void Validate(string expected, string currentAccount, string? emulator)
    {
        if (Environment != "lab" || Prefix != expected || !Regex.IsMatch(Prefix, "^fcg-lab-[a-z][a-z0-9-]{1,14}$")
            || !Regex.IsMatch(AccountId, "^[0-9]{12}$") || currentAccount != AccountId
            || !Regex.IsMatch(Region, "^[a-z]{2}-[a-z]+-[0-9]+$"))
            throw new InvalidDataException("Ambiente ou conta divergente.");

        var host = emulator ?? $"https://sqs.{Region}.amazonaws.com";
        foreach (var (key, queue) in Queues)
        {
            var name = $"{Prefix}-{key}";
            var url = $"{host}/{AccountId}/{name}";
            var arn = $"arn:aws:sqs:{Region}:{AccountId}:{name}";
            if (!Regex.IsMatch(key, "^[a-z0-9-]+$") || name != queue.Name || url != queue.Url ||
                url + "-dlq" != queue.DlqUrl || arn != queue.Arn || arn + "-dlq" != queue.DlqArn ||
                !Topics.ContainsKey(queue.Event))
                throw new InvalidDataException("Fila fora do laboratório.");
        }
        foreach (var topic in Topics.Values)
            if (!topic.StartsWith($"arn:aws:sns:{Region}:{AccountId}:{Prefix}-", StringComparison.Ordinal))
                throw new InvalidDataException("Tópico fora do laboratório.");
    }

    public void CheckConsumer(string key)
    {
        if (ProbeEnabled && key == ProbeQueue)
            throw new InvalidOperationException("Fila reservada à Lambda. Atualize a configuração após desativar o gatilho.");
    }
}

internal sealed class Clients : IDisposable
{
    public AmazonSQSClient Sqs { get; }
    public AmazonSimpleNotificationServiceClient Sns { get; }
    private readonly AmazonSecurityTokenServiceClient _sts;

    private static T Configure<T>(T cfg, string region, string? endpoint) where T : Amazon.Runtime.ClientConfig
    {
        if (endpoint is null)
            cfg.RegionEndpoint = RegionEndpoint.GetBySystemName(region);
        else
        {
            cfg.ServiceURL = endpoint;
            cfg.AuthenticationRegion = region;
        }
        return cfg;
    }

    public Clients(Lab lab, string? endpoint)
    {
        Sqs = new(Configure(new AmazonSQSConfig(), lab.Region, endpoint));
        Sns = new(Configure(new AmazonSimpleNotificationServiceConfig(), lab.Region, endpoint));
        _sts = new(Configure(new AmazonSecurityTokenServiceConfig(), lab.Region, endpoint));
    }

    public async Task CheckAccount(Lab lab, string prefix, string? endpoint)
    {
        var identity = await _sts.GetCallerIdentityAsync(new GetCallerIdentityRequest());
        lab.Validate(prefix, identity.Account, endpoint);
    }

    public void Dispose()
    {
        Sqs.Dispose();
        Sns.Dispose();
        _sts.Dispose();
    }
}
