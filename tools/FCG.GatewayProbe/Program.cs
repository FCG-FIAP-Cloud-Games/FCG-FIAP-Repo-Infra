var builder = WebApplication.CreateBuilder(args);
var app = builder.Build();

app.MapGet("/", () => Results.Ok(new
{
    service = "fcg-gateway-probe",
    status = "ok"
}));

app.MapGet("/health", () => Results.Ok(new
{
    service = "fcg-gateway-probe",
    status = "ok"
}));

app.Run();
