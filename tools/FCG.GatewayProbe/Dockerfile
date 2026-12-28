FROM mcr.microsoft.com/dotnet/sdk:8.0 AS build
WORKDIR /src
COPY FCG.GatewayProbe.csproj ./
RUN dotnet restore FCG.GatewayProbe.csproj
COPY Program.cs ./
RUN dotnet publish FCG.GatewayProbe.csproj -c Release -o /out --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:8.0 AS runtime
WORKDIR /app
ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080
COPY --from=build /out ./
USER app
ENTRYPOINT ["dotnet", "FCG.GatewayProbe.dll"]
