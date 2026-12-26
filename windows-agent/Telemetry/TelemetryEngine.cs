using WattMonitor.Agent.Data;

namespace WattMonitor.Agent.Telemetry;

public sealed class TelemetryEngine : IDisposable
{
    private const int SampleIntervalSeconds = 2;
    private const int FlushIntervalSeconds = 60;

    private readonly HardwareSensorService _sensorService;
    private readonly AppDbStore _dbStore;
    private readonly CsvSessionLogger _csvLogger;
    private readonly HardwareProfile _hardwareProfile;
    private readonly object _stateLock = new();

    private CalibrationConfig _config;
    private double _sessionWh;
    private double _baseTodayWh;
    private double _baseMonthWh;
    private DateTime _loadedDay;

    // Pending delta buffer flushed to SQLite every 60s
    private double _pendingWh;
    private int _pendingSamples;
    private double _pendingWattsSum;
    private double _pendingPeakWatts;
    private int _pendingActiveSeconds;
    private DateTime _pendingBucketHour;
    private DateTime _lastFlushUtc;
    private DateTimeOffset _lastLocalSettingsUpdateUtc = DateTimeOffset.MinValue;

    public DateTimeOffset LastLocalSettingsUpdateUtc
    {
        get { lock (_stateLock) return _lastLocalSettingsUpdateUtc; }
    }

    private LiveSnapshot _latestSnapshot;
    private CancellationTokenSource? _cts;
    private Task? _loopTask;
    private bool _disposed;

    public event Action<LiveSnapshot>? SnapshotUpdated;

    public string LogsDirectory => _csvLogger.LogsDirectory;

    public void FlushLogs() => _csvLogger.Flush();

    public HardwareProfile HardwareProfile => _hardwareProfile;

    public TelemetryEngine(HardwareSensorService sensorService, AppDbStore dbStore)
    {
        _sensorService = sensorService;
        _dbStore = dbStore;
        _csvLogger = new CsvSessionLogger();
        _hardwareProfile = SystemSpecScanner.Scan();
        _config = _dbStore.LoadSettings(_hardwareProfile);

        var now = DateTime.Now;
        _loadedDay = now.Date;
        (_baseTodayWh, _baseMonthWh) = _dbStore.GetTodayAndMonthWh(now);
        _pendingBucketHour = new DateTime(now.Year, now.Month, now.Day, now.Hour, 0, 0);
        _lastFlushUtc = DateTime.UtcNow;

        var initialReading = _sensorService.Read(_config);
        _latestSnapshot = BuildSnapshot(initialReading);
    }

    public CalibrationConfig GetSettings()
    {
        lock (_stateLock) return _config;
    }

    public CalibrationConfig UpdateSettings(CalibrationConfig updated)
    {
        string existingId;
        string existingSecret;
        lock (_stateLock)
        {
            existingId = _config.DeviceId;
            existingSecret = _config.DeviceSecret;
        }

        var sanitized = updated with
        {
            TariffPerKwhIdr = Math.Max(0m, updated.TariffPerKwhIdr),
            BaseSystemWatts = Math.Clamp(updated.BaseSystemWatts, 0.0, 100.0),
            ScreenWatts = Math.Clamp(updated.ScreenWatts, 0.0, 50.0),
            AdapterEfficiency = Math.Clamp(updated.AdapterEfficiency, 0.5, 1.0),
            GamingThresholdWatts = Math.Clamp(updated.GamingThresholdWatts, 20.0, 200.0),
            ApiPin = (updated.ApiPin ?? string.Empty).Trim(),
            DeviceId = string.IsNullOrWhiteSpace(updated.DeviceId) ? existingId : updated.DeviceId,
            DeviceSecret = string.IsNullOrWhiteSpace(updated.DeviceSecret) ? existingSecret : updated.DeviceSecret
        };

        _dbStore.SaveSettings(sanitized);

        LiveSnapshot snapshot;
        lock (_stateLock)
        {
            _config = sanitized;
            _lastLocalSettingsUpdateUtc = DateTimeOffset.UtcNow;
            snapshot = _latestSnapshot with
            {
                TariffPerKwhIdr = sanitized.TariffPerKwhIdr,
                TodayCostIdr = Math.Round((decimal)_latestSnapshot.TodayKwh * sanitized.TariffPerKwhIdr, 2),
                MonthCostIdr = Math.Round((decimal)_latestSnapshot.MonthKwh * sanitized.TariffPerKwhIdr, 2)
            };
            _latestSnapshot = snapshot;
        }

        SnapshotUpdated?.Invoke(snapshot);
        return sanitized;
    }

    public LiveSnapshot GetLatestSnapshot()
    {
        lock (_stateLock) return _latestSnapshot;
    }

    public void ResetSession()
    {
        LiveSnapshot snapshot;
        lock (_stateLock)
        {
            _sessionWh = 0.0;
            snapshot = _latestSnapshot with { SessionWh = 0.0 };
            _latestSnapshot = snapshot;
        }
        SnapshotUpdated?.Invoke(snapshot);
    }

    public HistoryResponse GetHistory(string range)
    {
        FlushPendingToDb();
        decimal tariff;
        lock (_stateLock) tariff = _config.TariffPerKwhIdr;
        return _dbStore.GetHistory(range, tariff);
    }

    public void Start()
    {
        if (_cts is not null) return;
        _cts = new CancellationTokenSource();
        _loopTask = Task.Run(() => RunLoopAsync(_cts.Token));
    }

    private async Task RunLoopAsync(CancellationToken ct)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(SampleIntervalSeconds));
        try
        {
            while (await timer.WaitForNextTickAsync(ct))
            {
                SampleOnce();
            }
        }
        catch (OperationCanceledException)
        {
            // Graceful stop
        }
        finally
        {
            FlushPendingToDb();
        }
    }

    private void SampleOnce()
    {
        CalibrationConfig cfg;
        lock (_stateLock) cfg = _config;

        var reading = _sensorService.Read(cfg);
        _csvLogger.Record(reading);
        var now = DateTime.Now;
        var currentHour = new DateTime(now.Year, now.Month, now.Day, now.Hour, 0, 0);
        double deltaWh = reading.EstimatedWallWatts * (SampleIntervalSeconds / 3600.0);

        bool shouldFlush = false;
        LiveSnapshot snapshot;

        lock (_stateLock)
        {
            // If hour rolled over, flush previous hour first
            if (currentHour != _pendingBucketHour && _pendingSamples > 0)
            {
                FlushPendingLocked();
                _pendingBucketHour = currentHour;
            }

            // If day rolled over, refresh base totals from DB
            if (now.Date != _loadedDay)
            {
                _loadedDay = now.Date;
                (_baseTodayWh, _baseMonthWh) = _dbStore.GetTodayAndMonthWh(now);
            }

            _sessionWh += deltaWh;
            _pendingWh += deltaWh;
            _pendingSamples += 1;
            _pendingWattsSum += reading.EstimatedWallWatts;
            if (reading.EstimatedWallWatts > _pendingPeakWatts)
            {
                _pendingPeakWatts = reading.EstimatedWallWatts;
            }
            _pendingActiveSeconds += SampleIntervalSeconds;

            if ((DateTime.UtcNow - _lastFlushUtc).TotalSeconds >= FlushIntervalSeconds)
            {
                shouldFlush = true;
            }

            snapshot = BuildSnapshot(reading);
            _latestSnapshot = snapshot;
        }

        if (shouldFlush)
        {
            FlushPendingToDb();
            _csvLogger.Flush();
        }

        SnapshotUpdated?.Invoke(snapshot);
    }

    public void FlushPendingToDb()
    {
        lock (_stateLock)
        {
            FlushPendingLocked();
        }
    }

    private void FlushPendingLocked()
    {
        if (_pendingSamples <= 0 && _pendingWh <= 0) return;

        _dbStore.AddUsageDelta(
            _pendingBucketHour,
            _pendingWh,
            _pendingSamples,
            _pendingWattsSum,
            _pendingPeakWatts,
            _pendingActiveSeconds);

        _baseTodayWh += _pendingWh;
        _baseMonthWh += _pendingWh;

        _pendingWh = 0;
        _pendingSamples = 0;
        _pendingWattsSum = 0;
        _pendingPeakWatts = 0;
        _pendingActiveSeconds = 0;
        _lastFlushUtc = DateTime.UtcNow;
    }

    private LiveSnapshot BuildSnapshot(PowerReading reading)
    {
        double todayWh = _baseTodayWh + _pendingWh;
        double monthWh = _baseMonthWh + _pendingWh;

        double todayKwh = Math.Round(todayWh / 1000.0, 4);
        double monthKwh = Math.Round(monthWh / 1000.0, 4);
        decimal todayCost = Math.Round((decimal)(todayWh / 1000.0) * _config.TariffPerKwhIdr, 2);
        decimal monthCost = Math.Round((decimal)(monthWh / 1000.0) * _config.TariffPerKwhIdr, 2);

        return new LiveSnapshot(
            Timestamp: reading.Timestamp,
            Status: reading.Status.ToString(),
            WallPowerWatts: reading.EstimatedWallWatts,
            CpuPackageWatts: reading.CpuPackageWatts,
            HasCpuPowerSensor: reading.HasCpuPowerSensor,
            CpuTempC: reading.CpuTempC,
            GpuWatts: reading.GpuWatts,
            HasGpuPowerSensor: reading.HasGpuPowerSensor,
            GpuTempC: reading.GpuTempC,
            BatteryChargeWatts: reading.BatteryChargeWatts,
            BatteryDischargeWatts: reading.BatteryDischargeWatts,
            BatteryLevelPercent: reading.BatteryLevelPercent,
            BatteryHealthPercent: reading.BatteryHealthPercent,
            IsOnAcPower: reading.IsOnAcPower,
            IsCharging: reading.IsCharging,
            IsChargeLimited: reading.IsChargeLimited,
            SessionWh: Math.Round(_sessionWh, 3),
            TodayKwh: todayKwh,
            TodayCostIdr: todayCost,
            MonthKwh: monthKwh,
            MonthCostIdr: monthCost,
            TariffPerKwhIdr: _config.TariffPerKwhIdr,
            DeviceModel: _hardwareProfile.DeviceModel,
            CpuName: _hardwareProfile.CpuName,
            GpuName: _hardwareProfile.GpuName,
            RamGb: _hardwareProfile.RamGb,
            ProfileName: _hardwareProfile.ProfileName
        );
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;

        try
        {
            _cts?.Cancel();
            _loopTask?.Wait(TimeSpan.FromSeconds(3));
        }
        catch
        {
            // Ignore shutdown wait errors
        }

        FlushPendingToDb();
        _csvLogger.Dispose();
        _cts?.Dispose();
    }
}
