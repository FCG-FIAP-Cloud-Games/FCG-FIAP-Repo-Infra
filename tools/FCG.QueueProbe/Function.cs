using Amazon.Lambda.Core;
using Amazon.Lambda.SQSEvents;
using FCG.Messaging;

[assembly: LambdaSerializer(typeof(Amazon.Lambda.Serialization.SystemTextJson.DefaultLambdaJsonSerializer))]

namespace FCG.QueueProbe;

public sealed class Function
{
    public SQSBatchResponse Handle(SQSEvent batch, ILambdaContext context) =>
        Process(batch, message => context.Logger.LogLine(message));

    public static SQSBatchResponse Process(SQSEvent batch, Action<string> log)
    {
        var failures = new List<SQSBatchResponse.BatchItemFailure>();
        foreach (var record in batch.Records)
        {
            var trace = $"MessageId={record.MessageId}";
            try
            {
                var info = EventInfo.Read(record.Body, "PaymentProcessedEvent");
                trace += " " + info.Trace;
                if (record.MessageAttributes?.TryGetValue("ProbeFailure", out var flag) == true &&
                    flag.StringValue == "true")
                    throw new InvalidDataException("Falha da demonstração.");

                log($"Processado {trace}");
            }
            catch (Exception ex) when (ex is InvalidDataException or System.Text.Json.JsonException
                or FormatException or KeyNotFoundException or InvalidOperationException or OverflowException)
            {
                // Só os itens devolvidos em BatchItemFailures voltam à fila.
                log($"Falha {trace} Motivo={ex.GetType().Name}");
                failures.Add(new SQSBatchResponse.BatchItemFailure { ItemIdentifier = record.MessageId });
            }
        }
        return new SQSBatchResponse(failures);
    }
}
