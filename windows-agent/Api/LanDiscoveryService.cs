using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace WattMonitor.Agent.Api;

/// <summary>
/// Listens on UDP port 58421 for "DISCOVER_WATTMONITOR" broadcasts from Flutter/mobile clients
/// and replies with this laptop's hostname and HTTP API port.
/// </summary>
public sealed class LanDiscoveryService : IDisposable
{
    public const int DiscoveryPort = 58421;
    private const string MagicRequest = "DISCOVER_WATTMONITOR";

    private readonly int _apiPort;
    private UdpClient? _udpClient;
    private CancellationTokenSource? _cts;
    private Task? _listenTask;
    private bool _disposed;

    public LanDiscoveryService(int apiPort = 58420)
    {
        _apiPort = apiPort;
    }

    public void Start()
    {
        if (_cts is not null) return;
        try
        {
            _udpClient = new UdpClient();
            _udpClient.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
            _udpClient.Client.Bind(new IPEndPoint(IPAddress.Any, DiscoveryPort));
            _udpClient.EnableBroadcast = true;

            _cts = new CancellationTokenSource();
            _listenTask = Task.Run(() => ListenLoopAsync(_cts.Token));
        }
        catch
        {
            // Non-fatal if port is already bound; manual IP connection still works.
        }
    }

    private async Task ListenLoopAsync(CancellationToken ct)
    {
        if (_udpClient is null) return;

        var payload = JsonSerializer.Serialize(new
        {
            service = "wattmonitor",
            host = Environment.MachineName,
            port = _apiPort,
            version = "1.0"
        });
        var replyBytes = Encoding.UTF8.GetBytes(payload);

        while (!ct.IsCancellationRequested)
        {
            try
            {
                var result = await _udpClient.ReceiveAsync(ct);
                var message = Encoding.UTF8.GetString(result.Buffer).Trim();
                if (string.Equals(message, MagicRequest, StringComparison.OrdinalIgnoreCase))
                {
                    await _udpClient.SendAsync(replyBytes, replyBytes.Length, result.RemoteEndPoint);
                }
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch
            {
                // Keep listening despite transient network errors
            }
        }
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        try
        {
            _cts?.Cancel();
            _udpClient?.Close();
            _listenTask?.Wait(TimeSpan.FromSeconds(1));
        }
        catch { }
        _udpClient?.Dispose();
        _cts?.Dispose();
    }
}
