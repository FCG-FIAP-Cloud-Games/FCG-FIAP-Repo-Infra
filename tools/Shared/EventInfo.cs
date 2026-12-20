using System.Text.Json;

namespace FCG.Messaging;

internal sealed record EventInfo(string Type, Guid EventId, Guid CorrelationId)
{
    public static EventInfo Read(string body, string type)
    {
        using var doc = JsonDocument.Parse(body);
        var data = doc.RootElement;

        Guid Id(string field)
        {
            var id = data.GetProperty(field).GetGuid();
            return id != Guid.Empty ? id : throw new InvalidDataException(field);
        }

        if (data.GetProperty("Version").GetInt32() != 1 ||
            data.GetProperty("OccurredAt").GetDateTimeOffset() == default)
            throw new InvalidDataException("Versão ou data inválida.");

        Id("UserId");
        switch (type)
        {
            case "UserCreatedEvent":
                if (string.IsNullOrWhiteSpace(data.GetProperty("Name").GetString()) ||
                    !System.Net.Mail.MailAddress.TryCreate(data.GetProperty("Email").GetString(), out _))
                    throw new InvalidDataException("Cadastro inválido.");
                break;
            case "OrderPlacedEvent":
            case "PaymentProcessedEvent":
                Id("OrderId");
                Id("GameId");
                bool payment = type == "PaymentProcessedEvent";
                if (payment)
                {
                    Id("PaymentId");
                    if (data.GetProperty("Status").GetString() is not ("Approved" or "Rejected"))
                        throw new InvalidDataException("Status inválido.");
                }
                var currency = data.GetProperty("Currency").GetString();
                if (currency is not { Length: 3 } || !currency.All(char.IsAsciiLetterUpper) ||
                    data.GetProperty(payment ? "Amount" : "Price").GetDecimal() <= 0)
                    throw new InvalidDataException("Valor ou moeda inválidos.");
                break;
            default:
                throw new InvalidDataException("Tipo de evento desconhecido.");
        }

        return new EventInfo(type, Id("EventId"), Id("CorrelationId"));
    }

    public string Trace => $"EventType={Type} EventId={EventId} CorrelationId={CorrelationId}";
}
