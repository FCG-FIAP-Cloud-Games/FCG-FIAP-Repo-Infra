using Amazon.Lambda.SQSEvents;
using FCG.Messaging.TestClient;
using FCG.QueueProbe;
using System.Text.Json;
using Xunit;

public class MessagingTests
{
    private static string Body(string sample) => File.ReadAllText(
        Path.Combine(AppContext.BaseDirectory, "events", sample + ".json"));

    [Theory]
    [InlineData("aprovado")]
    [InlineData("recusado")]
    public void PaymentLogsIdsButNotThePayload(string sample)
    {
        var body = Body(sample);
        var logs = new List<string>();
        var result = Function.Process(new SQSEvent { Records = [new() { Body = body, MessageId = "ok" }] }, logs.Add);
        Assert.Empty(result.BatchItemFailures);
        var line = Assert.Single(logs);
        var data = JsonDocument.Parse(body).RootElement;
        Assert.Contains(data.GetProperty("EventId").GetString()!, line);
        Assert.Contains(data.GetProperty("CorrelationId").GetString()!, line);
        Assert.DoesNotContain(data.GetProperty("UserId").GetString()!, line);
    }

    [Fact]
    public void ReturnsOnlyFailedSqsMessageIds()
    {
        var body = Body("aprovado");
        var request = new SQSEvent { Records = [
            new() { MessageId = "ok", Body = body },
            new() { MessageId = "bad", Body = "{" },
            new() { MessageId = "unrelated", Body = Body("cadastro") },
            new() { MessageId = "flag", Body = body, MessageAttributes = new() {
                ["ProbeFailure"] = new() { StringValue = "true" }
            } },
            new() { MessageId = "wrapped", Body = JsonSerializer.Serialize(new { Message = body }) },
            new() { MessageId = "unknown", Body = body.Replace("Approved", "Pending") }
        ]};
        var response = Function.Process(request, _ => { });
        Assert.Equal(["bad", "unrelated", "flag", "wrapped", "unknown"],
            response.BatchItemFailures.Select(f => f.ItemIdentifier).ToArray());
    }

    [Fact]
    public void DeduplicationIsPerQueue()
    {
        var dir = Directory.CreateTempSubdirectory();
        try
        {
            var id = Guid.NewGuid();
            Assert.True(Inbox.Register(dir.FullName, "catalog", id));
            Assert.False(Inbox.Register(dir.FullName, "catalog", id));
            Assert.True(Inbox.Register(dir.FullName, "notifications", id));
        }
        finally { dir.Delete(recursive: true); }
    }

    [Fact]
    public void RejectsSharedResourcesAndCompetingConsumer()
    {
        const string account = "123456789012";
        const string prefix = "fcg-lab-test";
        var lab = new Lab(prefix, "lab", account, "us-east-1", new(), new(), true, "payments");
        lab.Validate(prefix, account, null);
        Assert.Throws<InvalidDataException>(() => lab.Validate(prefix, "000000000000", null));
        Assert.Throws<InvalidDataException>(() => lab.Validate("fcg-lab-other", account, null));
        Assert.Throws<InvalidDataException>(() => (lab with { Environment = "shared" }).Validate(prefix, account, null));
        Assert.Throws<InvalidOperationException>(() => lab.CheckConsumer("payments"));
        lab.CheckConsumer("catalog");
        lab.Topics.Add("OrderPlacedEvent", "arn:aws:sns:us-east-1:123456789012:fcg-shared-test-order");
        Assert.Throws<InvalidDataException>(() => lab.Validate(prefix, account, null));
    }
}
