using Amazon.Runtime;
using FCG.Messaging.TestClient;

if (args.Length < 3)
{
    Console.Error.WriteLine("""
        Uso: cliente CONFIG PREFIXO comando [argumentos]
          status
          publish TIPO ARQUIVO
          direct FILA ARQUIVO [fail]
          receive FILA EVENT_ID [fail]
          fail-to-dlq FILA EVENT_ID
          replay FILA EVENT_ID
        """);
    return 2;
}

try
{
    string? endpoint = Environment.GetEnvironmentVariable("FCG_EMULATOR");
    if (endpoint != null && !(Uri.TryCreate(endpoint, UriKind.Absolute, out var uri)
        && uri.Host == "127.0.0.1" && uri.Scheme == "http" && uri.UserInfo == ""
        && Environment.GetEnvironmentVariable("AWS_ACCESS_KEY_ID") == "testing"
        && Environment.GetEnvironmentVariable("AWS_SECRET_ACCESS_KEY") == "testing"
        && string.IsNullOrEmpty(Environment.GetEnvironmentVariable("AWS_SESSION_TOKEN"))))
        throw new InvalidOperationException("Emulador requer loopback e credenciais fictícias.");
    if (endpoint == null && Environment.GetEnvironmentVariables().Keys.Cast<string>().Any(
        k => k.StartsWith("AWS_ENDPOINT_URL", StringComparison.OrdinalIgnoreCase)))
        throw new InvalidOperationException("Remova endpoints alternativos antes do teste AWS.");

    var lab = Lab.Load(args[0]);
    lab.Validate(args[1], lab.AccountId, endpoint);
    using var clients = new Clients(lab, endpoint);
    await clients.CheckAccount(lab, args[1], endpoint);
    Console.WriteLine($"Ambiente={lab.Prefix} Região={lab.Region} Conta=***{lab.AccountId[^4..]}");
    var inbox = Path.Combine(Path.GetDirectoryName(Path.GetFullPath(args[0]))!, "inbox",
        lab.AccountId, lab.Region, lab.Prefix);
    var runner = new Runner(lab, clients, inbox);
    switch (args[2..])
    {
        case ["status"]: await runner.Status(); break;
        case ["publish", var type, var file]: await runner.Publish(type, File.ReadAllText(file)); break;
        case ["direct", var key, var file]: await runner.Direct(key, File.ReadAllText(file), false); break;
        case ["direct", var key, var file, "fail"]: await runner.Direct(key, File.ReadAllText(file), true); break;
        case ["receive", var key, var id]: await runner.Receive(key, Guid.Parse(id), false, false); break;
        case ["receive", var key, var id, "fail"]: await runner.Receive(key, Guid.Parse(id), true, false); break;
        case ["fail-to-dlq", var key, var id]: await runner.FailToDlq(key, Guid.Parse(id)); break;
        case ["replay", var key, var id]: await runner.Receive(key, Guid.Parse(id), false, true); break;
        default: throw new ArgumentException("Comando ou parâmetros inválidos.");
    }
    return 0;
}
catch (AmazonServiceException e)
{
    Console.Error.WriteLine($"AWS {e.ErrorCode} HTTP {(int)e.StatusCode}. Confira a sessão, região e permissões.");
}
catch (Exception e)
{
    // Erros do SDK e de desserialização podem incluir dados da requisição.
    Console.Error.WriteLine(e.GetType().Name + (e is InvalidDataException or InvalidOperationException
        or TimeoutException ? ": " + e.Message : ". Confira configuração, credenciais e evento."));
}
return 1;
