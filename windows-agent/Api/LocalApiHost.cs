using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using System.Threading.Channels;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using WattMonitor.Agent.Telemetry;

namespace WattMonitor.Agent.Api;

public sealed class LocalApiHost : IAsyncDisposable
{
    public const int DefaultPort = 58420;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    private readonly WebApplication _app;
    private readonly int _port;

    public LocalApiHost(TelemetryEngine engine, bool isAdmin, string dbPath, int port = DefaultPort)
    {
        _port = port;

        var builder = WebApplication.CreateBuilder();
        builder.Logging.ClearProviders();
        builder.WebHost.UseUrls($"http://0.0.0.0:{_port}");
        builder.Services.AddCors(options =>
        {
            options.AddDefaultPolicy(policy => policy.AllowAnyOrigin().AllowAnyHeader().AllowAnyMethod());
        });

        _app = builder.Build();
        _app.UseCors();
        _app.UseWebSockets(new WebSocketOptions { KeepAliveInterval = TimeSpan.FromSeconds(20) });

        // Optional PIN check middleware (only enforced if ApiPin is set in settings)
        _app.Use(async (context, next) =>
        {
            if (context.Request.Path.StartsWithSegments("/api/v1/health"))
            {
                await next();
                return;
            }

            var expectedPin = engine.GetSettings().ApiPin;
            if (!string.IsNullOrEmpty(expectedPin))
            {
                var headerPin = context.Request.Headers["X-Api-Pin"].FirstOrDefault()
                                ?? context.Request.Query["pin"].FirstOrDefault();
                if (!string.Equals(headerPin, expectedPin, StringComparison.Ordinal))
                {
                    context.Response.StatusCode = StatusCodes.Status401Unauthorized;
                    await context.Response.WriteAsJsonAsync(new { error = "Invalid or missing X-Api-Pin" });
                    return;
                }
            }

            await next();
        });

        _app.MapGet("/api/v1/health", () => Results.Json(new
        {
            status = "ok",
            service = "wattmonitor",
            version = "1.0",
            host = Environment.MachineName,
            port = _port,
            isAdmin,
            pinRequired = !string.IsNullOrEmpty(engine.GetSettings().ApiPin),
            localIps = GetLocalIpv4Addresses(),
            dbPath
        }, JsonOptions));

        _app.MapGet("/api/v1/live", () => Results.Json(engine.GetLatestSnapshot(), JsonOptions));

        _app.MapGet("/api/v1/history", (string? range) =>
            Results.Json(engine.GetHistory(range ?? "7d"), JsonOptions));

        _app.MapGet("/api/v1/settings", () => Results.Json(engine.GetSettings(), JsonOptions));

        _app.MapPut("/api/v1/settings", (CalibrationConfig updated) =>
        {
            var saved = engine.UpdateSettings(updated);
            return Results.Json(saved, JsonOptions);
        });

        _app.MapPost("/api/v1/session/reset", () =>
        {
            engine.ResetSession();
            return Results.Json(engine.GetLatestSnapshot(), JsonOptions);
        });

        _app.Map("/ws/live", async (HttpContext context) =>
        {
            if (!context.WebSockets.IsWebSocketRequest)
            {
                context.Response.StatusCode = StatusCodes.Status400BadRequest;
                return;
            }

            using var ws = await context.WebSockets.AcceptWebSocketAsync();
            var channel = Channel.CreateBounded<LiveSnapshot>(new BoundedChannelOptions(1)
            {
                FullMode = BoundedChannelFullMode.DropOldest
            });

            void OnSnapshot(LiveSnapshot snap) => channel.Writer.TryWrite(snap);
            engine.SnapshotUpdated += OnSnapshot;

            try
            {
                // Push immediate snapshot upon connect
                await SendSnapshotAsync(ws, engine.GetLatestSnapshot(), context.RequestAborted);

                await foreach (var snap in channel.Reader.ReadAllAsync(context.RequestAborted))
                {
                    if (ws.State != WebSocketState.Open) break;
                    await SendSnapshotAsync(ws, snap, context.RequestAborted);
                }
            }
            catch (OperationCanceledException) { }
            catch (WebSocketException) { }
            finally
            {
                engine.SnapshotUpdated -= OnSnapshot;
                channel.Writer.TryComplete();
                if (ws.State == WebSocketState.Open)
                {
                    try
                    {
                        await ws.CloseAsync(WebSocketCloseStatus.NormalClosure, "Closing", CancellationToken.None);
                    }
                    catch { }
                }
            }
        });
    }

    private static Task SendSnapshotAsync(WebSocket ws, LiveSnapshot snapshot, CancellationToken ct)
    {
        var bytes = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(snapshot, JsonOptions));
        return ws.SendAsync(bytes, WebSocketMessageType.Text, true, ct);
    }

    public Task StartAsync(CancellationToken ct = default) => _app.StartAsync(ct);

    public Task StopAsync(CancellationToken ct = default) => _app.StopAsync(ct);

    public ValueTask DisposeAsync() => _app.DisposeAsync();

    public static IReadOnlyList<string> GetLocalIpv4Addresses()
    {
        var ips = new List<string>();
        foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (ni.OperationalStatus != OperationalStatus.Up) continue;
            if (ni.NetworkInterfaceType is NetworkInterfaceType.Loopback or NetworkInterfaceType.Tunnel) continue;

            foreach (var addr in ni.GetIPProperties().UnicastAddresses)
            {
                if (addr.Address.AddressFamily == AddressFamily.InterNetwork &&
                    !IPAddress.IsLoopback(addr.Address))
                {
                    ips.Add(addr.Address.ToString());
                }
            }
        }
        return ips;
    }
}
