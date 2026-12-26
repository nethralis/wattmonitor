using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using WattMonitor.Agent.Telemetry;

namespace WattMonitor.Agent.Api;

/// <summary>
/// Lightweight background worker that syncs live telemetry (adaptive: 5s active / 10s idle),
/// daily usage (every 60s), and 2-way settings (every 30s) with Supabase PostgREST.
/// </summary>
public sealed class CloudSyncService : IDisposable
{
    public const string SupabaseUrl = "https://srcjurvxgxkeuaeyhlqe.supabase.co";
    public const string SupabasePublishableKey = "sb_publishable_q5-c1rT90DxOvnJ7zg5ptA_LacRSnlh";

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    private readonly TelemetryEngine _engine;
    private readonly HttpClient _http;
    private CancellationTokenSource? _cts;
    private Task? _loopTask;
    private DateTime _lastDailySyncUtc = DateTime.MinValue;
    private DateTime _lastSettingsPullUtc = DateTime.MinValue;
    private DateTimeOffset _lastPushedSettingsUtc = DateTimeOffset.MinValue;
    private bool _disposed;

    public bool IsConnected { get; private set; }
    public string? LastError { get; private set; }

    public CloudSyncService(TelemetryEngine engine)
    {
        _engine = engine;
        _http = new HttpClient { Timeout = TimeSpan.FromSeconds(8) };
        _http.DefaultRequestHeaders.Add("apikey", SupabasePublishableKey);
        _http.DefaultRequestHeaders.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
    }

    public void Start()
    {
        if (_cts is not null) return;
        _cts = new CancellationTokenSource();
        _loopTask = Task.Run(() => SyncLoopAsync(_cts.Token));
    }

    private async Task SyncLoopAsync(CancellationToken ct)
    {
        await SyncOnceAsync(forceDaily: true, pullSettings: false, ct);

        try
        {
            while (!ct.IsCancellationRequested)
            {
                var snap = _engine.GetLatestSnapshot();
                int delaySeconds = string.Equals(snap.Status, "Idle", StringComparison.OrdinalIgnoreCase) ? 10 : 5;
                await Task.Delay(TimeSpan.FromSeconds(delaySeconds), ct);

                bool dueDaily = (DateTime.UtcNow - _lastDailySyncUtc).TotalSeconds >= 60;
                bool duePull = (DateTime.UtcNow - _lastSettingsPullUtc).TotalSeconds >= 30;
                await SyncOnceAsync(forceDaily: dueDaily, pullSettings: duePull, ct);
            }
        }
        catch (OperationCanceledException) { }
    }

    private async Task SyncOnceAsync(bool forceDaily, bool pullSettings, CancellationToken ct)
    {
        var cfg = _engine.GetSettings();
        if (string.IsNullOrWhiteSpace(cfg.DeviceId) || string.IsNullOrWhiteSpace(cfg.DeviceSecret))
        {
            return;
        }

        try
        {
            // 2-way settings sync: check if phone updated PLN tariff / calibration over Cloud
            if (pullSettings)
            {
                await PullRemoteSettingsIfNewerAsync(cfg, ct);
                _lastSettingsPullUtc = DateTime.UtcNow;
                cfg = _engine.GetSettings();
            }

            var snap = _engine.GetLatestSnapshot();
            var liveJson = JsonSerializer.SerializeToElement(snap, JsonOptions);
            bool localSettingsChanged = _engine.LastLocalSettingsUpdateUtc > _lastPushedSettingsUtc;

            object deviceRow = localSettingsChanged || _lastPushedSettingsUtc == DateTimeOffset.MinValue
                ? new
                {
                    device_id = cfg.DeviceId,
                    device_secret = cfg.DeviceSecret,
                    host_name = Environment.MachineName,
                    tariff_per_kwh_idr = cfg.TariffPerKwhIdr,
                    base_system_watts = cfg.BaseSystemWatts,
                    screen_watts = cfg.ScreenWatts,
                    adapter_efficiency = cfg.AdapterEfficiency,
                    gaming_threshold_watts = cfg.GamingThresholdWatts,
                    live_snapshot = liveJson,
                    last_seen_at = DateTimeOffset.UtcNow,
                    updated_at = DateTimeOffset.UtcNow
                }
                : new
                {
                    device_id = cfg.DeviceId,
                    device_secret = cfg.DeviceSecret,
                    host_name = Environment.MachineName,
                    live_snapshot = liveJson,
                    last_seen_at = DateTimeOffset.UtcNow
                };

            using (var req = new HttpRequestMessage(HttpMethod.Post, $"{SupabaseUrl}/rest/v1/devices?on_conflict=device_id"))
            {
                req.Headers.Add("x-device-secret", cfg.DeviceSecret);
                req.Headers.Add("Prefer", "resolution=merge-duplicates,return=minimal");
                req.Content = new StringContent(JsonSerializer.Serialize(deviceRow), Encoding.UTF8, "application/json");

                using var res = await _http.SendAsync(req, ct);
                if (!res.IsSuccessStatusCode)
                {
                    IsConnected = false;
                    LastError = $"HTTP {(int)res.StatusCode}";
                    return;
                }
            }

            if (localSettingsChanged || _lastPushedSettingsUtc == DateTimeOffset.MinValue)
            {
                _lastPushedSettingsUtc = DateTimeOffset.UtcNow;
            }

            if (forceDaily)
            {
                await SyncDailyUsageAsync(cfg, ct);
                _lastDailySyncUtc = DateTime.UtcNow;
            }

            IsConnected = true;
            LastError = null;
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            IsConnected = false;
            LastError = ex.Message;
        }
    }

    private async Task PullRemoteSettingsIfNewerAsync(CalibrationConfig currentCfg, CancellationToken ct)
    {
        try
        {
            var url = $"{SupabaseUrl}/rest/v1/devices?device_id=eq.{currentCfg.DeviceId}" +
                      "&select=tariff_per_kwh_idr,base_system_watts,screen_watts,adapter_efficiency,gaming_threshold_watts,updated_at";
            using var req = new HttpRequestMessage(HttpMethod.Get, url);
            req.Headers.Add("x-device-secret", currentCfg.DeviceSecret);

            using var res = await _http.SendAsync(req, ct);
            if (!res.IsSuccessStatusCode) return;

            var body = await res.Content.ReadAsStringAsync(ct);
            using var doc = JsonDocument.Parse(body);
            if (doc.RootElement.ValueKind != JsonValueKind.Array || doc.RootElement.GetArrayLength() == 0) return;

            var row = doc.RootElement[0];
            if (!row.TryGetProperty("updated_at", out var updEl)) return;
            if (!DateTimeOffset.TryParse(updEl.GetString(), out var remoteUpdated)) return;

            if (remoteUpdated <= _lastPushedSettingsUtc.AddSeconds(2)) return;

            decimal tariff = row.GetProperty("tariff_per_kwh_idr").GetDecimal();
            double baseSys = row.GetProperty("base_system_watts").GetDouble();
            double screen = row.GetProperty("screen_watts").GetDouble();
            double eff = row.GetProperty("adapter_efficiency").GetDouble();
            double heavy = row.GetProperty("gaming_threshold_watts").GetDouble();

            bool differs = tariff != currentCfg.TariffPerKwhIdr ||
                           Math.Abs(baseSys - currentCfg.BaseSystemWatts) > 0.05 ||
                           Math.Abs(screen - currentCfg.ScreenWatts) > 0.05 ||
                           Math.Abs(eff - currentCfg.AdapterEfficiency) > 0.005 ||
                           Math.Abs(heavy - currentCfg.GamingThresholdWatts) > 0.05;

            if (differs)
            {
                _engine.UpdateSettings(currentCfg with
                {
                    TariffPerKwhIdr = tariff,
                    BaseSystemWatts = baseSys,
                    ScreenWatts = screen,
                    AdapterEfficiency = eff,
                    GamingThresholdWatts = heavy
                });
                _lastPushedSettingsUtc = remoteUpdated;
            }
        }
        catch { }
    }

    private async Task SyncDailyUsageAsync(CalibrationConfig cfg, CancellationToken ct)
    {
        var history = _engine.GetHistory("30d");
        if (history.Items.Count == 0) return;

        var rows = history.Items.Select(item => new
        {
            device_id = cfg.DeviceId,
            date_key = item.Period,
            kwh = item.Kwh,
            cost_idr = item.CostIdr,
            avg_watts = item.AvgWatts,
            peak_watts = item.PeakWatts,
            active_minutes = item.ActiveMinutes,
            updated_at = DateTimeOffset.UtcNow
        }).ToList();

        using var req = new HttpRequestMessage(
            HttpMethod.Post,
            $"{SupabaseUrl}/rest/v1/daily_usage?on_conflict=device_id,date_key");
        req.Headers.Add("x-device-secret", cfg.DeviceSecret);
        req.Headers.Add("Prefer", "resolution=merge-duplicates,return=minimal");
        req.Content = new StringContent(JsonSerializer.Serialize(rows), Encoding.UTF8, "application/json");

        using var res = await _http.SendAsync(req, ct);
        res.EnsureSuccessStatusCode();
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        try
        {
            _cts?.Cancel();
            _loopTask?.Wait(TimeSpan.FromSeconds(2));
        }
        catch { }
        _cts?.Dispose();
        _http.Dispose();
    }
}
