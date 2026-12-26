using System.Globalization;
using System.Text;
using WattMonitor.Agent.Telemetry;

namespace WattMonitor.Agent.Data;

/// <summary>
/// Lightweight MSI Afterburner-style CSV logger.
/// Buffers rows in memory and flushes to disk every 60s to minimize SSD writes.
/// Automatically deletes CSV files older than 30 days.
/// </summary>
public sealed class CsvSessionLogger : IDisposable
{
    private const int LogIntervalSeconds = 10;
    private const int RetentionDays = 30;
    private const string Header = "timestamp,status,wall_watts,cpu_watts,gpu_watts,battery_pct,is_ac";

    private readonly string _logsDir;
    private readonly object _lock = new();
    private readonly StringBuilder _buffer = new(4096);
    private string _currentDateKey = string.Empty;
    private DateTime _lastLoggedUtc = DateTime.MinValue;
    private bool _disposed;

    public string LogsDirectory => _logsDir;

    public CsvSessionLogger(string? customLogsDir = null)
    {
        _logsDir = string.IsNullOrWhiteSpace(customLogsDir)
            ? Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "WattMonitor",
                "logs")
            : customLogsDir;

        Directory.CreateDirectory(_logsDir);
        CleanupOldLogs();
    }

    public void Record(PowerReading reading)
    {
        var nowUtc = DateTime.UtcNow;
        lock (_lock)
        {
            if ((nowUtc - _lastLoggedUtc).TotalSeconds < LogIntervalSeconds)
            {
                return;
            }
            _lastLoggedUtc = nowUtc;

            var localTime = reading.Timestamp.LocalDateTime;
            var dateKey = localTime.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

            if (!string.IsNullOrEmpty(_currentDateKey) && _currentDateKey != dateKey && _buffer.Length > 0)
            {
                FlushLocked(_currentDateKey);
            }
            _currentDateKey = dateKey;

            _buffer.Append(localTime.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture));
            _buffer.Append(',');
            _buffer.Append(reading.Status);
            _buffer.Append(',');
            _buffer.Append(reading.EstimatedWallWatts.ToString("F2", CultureInfo.InvariantCulture));
            _buffer.Append(',');
            _buffer.Append(reading.HasCpuPowerSensor ? reading.CpuPackageWatts.ToString("F2", CultureInfo.InvariantCulture) : string.Empty);
            _buffer.Append(',');
            _buffer.Append(reading.HasGpuPowerSensor ? reading.GpuWatts.ToString("F2", CultureInfo.InvariantCulture) : string.Empty);
            _buffer.Append(',');
            _buffer.Append(reading.BatteryLevelPercent.ToString("F1", CultureInfo.InvariantCulture));
            _buffer.Append(',');
            _buffer.Append(reading.IsOnAcPower ? '1' : '0');
            _buffer.AppendLine();
        }
    }

    public void Flush()
    {
        lock (_lock)
        {
            if (!string.IsNullOrEmpty(_currentDateKey))
            {
                FlushLocked(_currentDateKey);
            }
        }
    }

    private void FlushLocked(string dateKey)
    {
        if (_buffer.Length == 0) return;

        try
        {
            var filePath = Path.Combine(_logsDir, $"{dateKey}.csv");
            var needsHeader = !File.Exists(filePath) || new FileInfo(filePath).Length == 0;

            using var writer = new StreamWriter(filePath, append: true, Encoding.UTF8);
            if (needsHeader)
            {
                writer.WriteLine(Header);
            }
            writer.Write(_buffer.ToString());
            _buffer.Clear();
        }
        catch
        {
            // Keep app running even if log file is locked (e.g. opened in Excel).
        }
    }

    private void CleanupOldLogs()
    {
        try
        {
            var cutoff = DateTime.Now.Date.AddDays(-RetentionDays);
            foreach (var file in Directory.EnumerateFiles(_logsDir, "*.csv"))
            {
                var name = Path.GetFileNameWithoutExtension(file);
                if (DateTime.TryParseExact(name, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var fileDate))
                {
                    if (fileDate < cutoff)
                    {
                        File.Delete(file);
                    }
                }
            }
        }
        catch
        {
            // Non-fatal cleanup error
        }
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        Flush();
    }
}
