using Amazon.SimpleNotificationService.Model;
using Amazon.SQS.Model;
using SnsAttribute = Amazon.SimpleNotificationService.Model.MessageAttributeValue;
using SqsAttribute = Amazon.SQS.Model.MessageAttributeValue;

namespace FCG.Messaging.TestClient;

internal sealed class Runner(Lab lab, Clients clients, string inbox)
{
    public async Task Status()
    {
        foreach (var (key, route) in lab.Queues)
        {
            foreach (var url in new[] { route.Url, route.DlqUrl })
            {
                var counts = await clients.Sqs.GetQueueAttributesAsync(url,
                    ["ApproximateNumberOfMessages", "ApproximateNumberOfMessagesNotVisible"]);
                Console.WriteLine($"{key}{(url == route.DlqUrl ? "-dlq" : "")} " +
                    $"visíveis={counts.ApproximateNumberOfMessages} emProcessamento={counts.ApproximateNumberOfMessagesNotVisible}");
            }
        }
    }

    public async Task Publish(string type, string body)
    {
        var info = EventInfo.Read(body, type);
        var result = await clients.Sns.PublishAsync(new PublishRequest {
            TopicArn = lab.Topics[type],
            Message = body,
            MessageAttributes = new Dictionary<string, SnsAttribute> {
                ["EventType"] = new() { DataType = "String", StringValue = type },
                ["CorrelationId"] = new() { DataType = "String", StringValue = info.CorrelationId.ToString() }
            }
        });
        Console.WriteLine($"Publicado {info.Trace} Destino={lab.Topics[type].Split(':')[^1]} MessageId={result.MessageId}");
    }

    public async Task Direct(string key, string body, bool fail)
    {
        var queue = lab.Queues[key];
        var info = EventInfo.Read(body, queue.Event);
        var attributes = new Dictionary<string, SqsAttribute> {
            ["EventType"] = new() { DataType = "String", StringValue = queue.Event },
            ["CorrelationId"] = new() { DataType = "String", StringValue = info.CorrelationId.ToString() }
        };
        if (fail)
            attributes["ProbeFailure"] = new() { DataType = "String", StringValue = "true" };

        var result = await clients.Sqs.SendMessageAsync(new SendMessageRequest {
            QueueUrl = queue.Url, MessageBody = body, MessageAttributes = attributes
        });
        Console.WriteLine($"Enviado {info.Trace} Destino={key} MessageId={result.MessageId}");
    }

    public async Task FailToDlq(string key, Guid id)
    {
        // O SQS avalia o redrive na próxima leitura após atingir maxReceiveCount.
        for (int attempt = 0; attempt < 5; attempt++)
            await Receive(key, id, true, false);

        try
        {
            await Receive(key, id, true, false);
        }
        catch (TimeoutException)
        {
            Console.WriteLine($"Sem nova entrega na origem. Confira a DLQ de {key} pelo EventId={id}.");
            return;
        }
        throw new InvalidOperationException("Nova entrega após cinco falhas. Confira a política de redrive.");
    }

    public async Task Receive(string key, Guid expected, bool fail, bool replay)
    {
        var queue = lab.Queues[key];
        if (!replay) lab.CheckConsumer(key);
        var url = replay ? queue.DlqUrl : queue.Url;
        var response = await clients.Sqs.ReceiveMessageAsync(new ReceiveMessageRequest {
            QueueUrl = url, WaitTimeSeconds = 10, MaxNumberOfMessages = 1,
            MessageSystemAttributeNames = ["ApproximateReceiveCount"]
        });

        var msg = response.Messages?.SingleOrDefault() ?? throw new TimeoutException("Nenhuma mensagem em " + key);
        var info = EventInfo.Read(msg.Body, queue.Event);
        if (info.EventId != expected)
            throw new InvalidDataException($"EventId diferente em {key}. Mensagem preservada. Aguarde a visibilidade.");

        var trace = $"{info.Trace} Destino={key} Tentativa={msg.Attributes["ApproximateReceiveCount"]}";
        if (fail)
        {
            // Acelera a prova sem apagar a mensagem. A redrive policy continua sendo do SQS.
            await clients.Sqs.ChangeMessageVisibilityAsync(url, msg.ReceiptHandle, 0);
            Console.WriteLine($"Falha simulada {trace}");
            return;
        }

        string outcome;
        if (replay)
        {
            // Reenvio de uma mensagem, sem a marca de falha e sem republicar no tópico.
            await Direct(key, msg.Body, false);
            outcome = "Reenviado da DLQ";
        }
        else
        {
            outcome = Inbox.Register(inbox, key, info.EventId) ? "Processado" : "Duplicado";
        }

        await clients.Sqs.DeleteMessageAsync(url, msg.ReceiptHandle);
        Console.WriteLine($"{outcome} {trace}");
    }
}

public static class Inbox
{
    public static bool Register(string directory, string queue, Guid id)
    {
        string folder = Path.Combine(directory, queue);
        Directory.CreateDirectory(folder);
        string marker = Path.Combine(folder, id.ToString("N"));
        try
        {
            using var file = new FileStream(marker, FileMode.CreateNew, FileAccess.Write);
            return true;
        }
        catch (IOException) when (File.Exists(marker))
        {
            return false;
        }
    }
}
