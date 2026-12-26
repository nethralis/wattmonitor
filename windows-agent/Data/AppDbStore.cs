using System.Globalization;
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.Data.Sqlite;
using WattMonitor.Agent.Telemetry;

namespace WattMonitor.Agent.Data;

public sealed class AppDbStore
{
    private readonly string _connectionString;
    private readonly object _lock = new();

    public string DbPath { get; }

    public AppDbStore(string? customDbPath = null)
    {
        if (string.IsNullOrWhiteSpace(customDbPath))
        {
            var appDataDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "WattMonitor");
            Directory.CreateDirectory(appDataDir);
            DbPath = Path.Combine(appDataDir, "wattmonitor.db");
        }
        else
        {
            var dir = Path.GetDirectoryName(customDbPath);
            if (!string.IsNullOrWhiteSpace(dir)) Directory.CreateDirectory(dir);
            DbPath = customDbPath;
        }

        _connectionString = new SqliteConnectionStringBuilder
        {
            DataSource = DbPath,
            Mode = SqliteOpenMode.ReadWriteCreate,
            Cache = SqliteCacheMode.Shared
        }.ToString();

        InitializeSchema();
    }

    private void InitializeSchema()
    {
        lock (_lock)
        {
            using var conn = new SqliteConnection(_connectionString);
            conn.Open();

            using var cmd = conn.CreateCommand();
            cmd.CommandText = """
                PRAGMA journal_mode = WAL;
                PRAGMA synchronous = NORMAL;

                CREATE TABLE IF NOT EXISTS app_settings (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    json_payload TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS hourly_usage (
                    hour_bucket TEXT PRIMARY KEY,
                    date_key TEXT NOT NULL,
                    month_key TEXT NOT NULL,
                    wh_total REAL NOT NULL DEFAULT 0,
                    sample_count INTEGER NOT NULL DEFAULT 0,
                    watts_sum REAL NOT NULL DEFAULT 0,
                    peak_watts REAL NOT NULL DEFAULT 0,
                    active_seconds INTEGER NOT NULL DEFAULT 0
                );

                CREATE INDEX IF NOT EXISTS idx_hourly_usage_date ON hourly_usage(date_key);
                CREATE INDEX IF NOT EXISTS idx_hourly_usage_month ON hourly_usage(month_key);
                """;
            cmd.ExecuteNonQuery();
        }
    }

    public CalibrationConfig LoadSettings(HardwareProfile? hardwareProfile = null)
    {
        lock (_lock)
        {
            using var conn = new SqliteConnection(_connectionString);
            conn.Open();

            using var cmd = conn.CreateCommand();
            cmd.CommandText = "SELECT json_payload FROM app_settings WHERE id = 1;";
            var result = cmd.ExecuteScalar() as string;

            if (!string.IsNullOrWhiteSpace(result))
            {
                try
                {
                    var loaded = JsonSerializer.Deserialize<CalibrationConfig>(result);
                    if (loaded is not null)
                    {
                        var ensured = EnsureDeviceIdentity(loaded, out var changed);
                        if (changed) SaveSettingsInternal(conn, ensured);
                        return ensured;
                    }
                }
                catch
                {
                    // Fallback to defaults if corrupted
                }
            }

            var seed = hardwareProfile is not null
                ? SystemSpecScanner.CreateAutoCalibration(hardwareProfile)
                : new CalibrationConfig();
            var defaults = EnsureDeviceIdentity(seed, out _);
            SaveSettingsInternal(conn, defaults);
            return defaults;
        }
    }

    private static CalibrationConfig EnsureDeviceIdentity(CalibrationConfig cfg, out bool changed)
    {
        changed = false;
        var id = cfg.DeviceId;
        var secret = cfg.DeviceSecret;

        if (string.IsNullOrWhiteSpace(id))
        {
            id = Guid.NewGuid().ToString("N");
            changed = true;
        }
        if (string.IsNullOrWhiteSpace(secret) || secret.Length < 16)
        {
            secret = Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant();
            changed = true;
        }

        return changed ? cfg with { DeviceId = id, DeviceSecret = secret } : cfg;
    }

    public void SaveSettings(CalibrationConfig config)
    {
        lock (_lock)
        {
            using var conn = new SqliteConnection(_connectionString);
            conn.Open();
            SaveSettingsInternal(conn, config);
        }
    }

    private static void SaveSettingsInternal(SqliteConnection conn, CalibrationConfig config)
    {
        var json = JsonSerializer.Serialize(config);
        using var cmd = conn.CreateCommand();
        cmd.CommandText = """
            INSERT INTO app_settings (id, json_payload, updated_at)
            VALUES (1, $json, $updatedAt)
            ON CONFLICT(id) DO UPDATE SET
                json_payload = excluded.json_payload,
                updated_at = excluded.updated_at;
            """;
        cmd.Parameters.AddWithValue("$json", json);
        cmd.Parameters.AddWithValue("$updatedAt", DateTimeOffset.Now.ToString("O"));
        cmd.ExecuteNonQuery();
    }

    public void AddUsageDelta(
        DateTime localTimestamp,
        double whDelta,
        int sampleCount,
        double wattsSum,
        double peakWatts,
        int activeSeconds)
    {
        if (sampleCount <= 0 && whDelta <= 0) return;

        var hourBucket = localTimestamp.ToString("yyyy-MM-dd HH:00:00", CultureInfo.InvariantCulture);
        var dateKey = localTimestamp.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        var monthKey = localTimestamp.ToString("yyyy-MM", CultureInfo.InvariantCulture);

        lock (_lock)
        {
            using var conn = new SqliteConnection(_connectionString);
            conn.Open();

            using var cmd = conn.CreateCommand();
            cmd.CommandText = """
                INSERT INTO hourly_usage (hour_bucket, date_key, month_key, wh_total, sample_count, watts_sum, peak_watts, active_seconds)
                VALUES ($hourBucket, $dateKey, $monthKey, $whDelta, $sampleCount, $wattsSum, $peakWatts, $activeSeconds)
                ON CONFLICT(hour_bucket) DO UPDATE SET
                    wh_total = hourly_usage.wh_total + excluded.wh_total,
                    sample_count = hourly_usage.sample_count + excluded.sample_count,
                    watts_sum = hourly_usage.watts_sum + excluded.watts_sum,
                    peak_watts = MAX(hourly_usage.peak_watts, excluded.peak_watts),
                    active_seconds = hourly_usage.active_seconds + excluded.active_seconds;
                """;
            cmd.Parameters.AddWithValue("$hourBucket", hourBucket);
            cmd.Parameters.AddWithValue("$dateKey", dateKey);
            cmd.Parameters.AddWithValue("$monthKey", monthKey);
            cmd.Parameters.AddWithValue("$whDelta", whDelta);
            cmd.Parameters.AddWithValue("$sampleCount", sampleCount);
            cmd.Parameters.AddWithValue("$wattsSum", wattsSum);
            cmd.Parameters.AddWithValue("$peakWatts", peakWatts);
            cmd.Parameters.AddWithValue("$activeSeconds", activeSeconds);
            cmd.ExecuteNonQuery();
        }
    }

    public (double TodayWh, double MonthWh) GetTodayAndMonthWh(DateTime localNow)
    {
        var dateKey = localNow.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        var monthKey = localNow.ToString("yyyy-MM", CultureInfo.InvariantCulture);

        lock (_lock)
        {
            using var conn = new SqliteConnection(_connectionString);
            conn.Open();

            double todayWh = 0;
            using (var cmd = conn.CreateCommand())
            {
                cmd.CommandText = "SELECT COALESCE(SUM(wh_total), 0) FROM hourly_usage WHERE date_key = $dateKey;";
                cmd.Parameters.AddWithValue("$dateKey", dateKey);
                todayWh = Convert.ToDouble(cmd.ExecuteScalar(), CultureInfo.InvariantCulture);
            }

            double monthWh = 0;
            using (var cmd = conn.CreateCommand())
            {
                cmd.CommandText = "SELECT COALESCE(SUM(wh_total), 0) FROM hourly_usage WHERE month_key = $monthKey;";
                cmd.Parameters.AddWithValue("$monthKey", monthKey);
                monthWh = Convert.ToDouble(cmd.ExecuteScalar(), CultureInfo.InvariantCulture);
            }

            return (todayWh, monthWh);
        }
    }

    public HistoryResponse GetHistory(string range, decimal tariffPerKwhIdr)
    {
        var normalized = (range ?? "7d").Trim().ToLowerInvariant();
        var items = new List<HistoryItem>();
        var today = DateTime.Now.Date;

        lock (_lock)
        {
            using var conn = new SqliteConnection(_connectionString);
            conn.Open();

            using var cmd = conn.CreateCommand();
            if (normalized == "12m")
            {
                var startMonth = new DateTime(today.Year, today.Month, 1).AddMonths(-11)
                    .ToString("yyyy-MM", CultureInfo.InvariantCulture);
                cmd.CommandText = """
                    SELECT month_key AS period,
                           SUM(wh_total) AS wh_total,
                           SUM(watts_sum) AS watts_sum,
                           SUM(sample_count) AS sample_count,
                           MAX(peak_watts) AS peak_watts,
                           SUM(active_seconds) AS active_seconds
                    FROM hourly_usage
                    WHERE month_key >= $startPeriod
                    GROUP BY month_key
                    ORDER BY month_key ASC;
                    """;
                cmd.Parameters.AddWithValue("$startPeriod", startMonth);
            }
            else
            {
                int days = normalized == "30d" ? 30 : 7;
                normalized = days == 30 ? "30d" : "7d";
                var startDate = today.AddDays(-(days - 1))
                    .ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                cmd.CommandText = """
                    SELECT date_key AS period,
                           SUM(wh_total) AS wh_total,
                           SUM(watts_sum) AS watts_sum,
                           SUM(sample_count) AS sample_count,
                           MAX(peak_watts) AS peak_watts,
                           SUM(active_seconds) AS active_seconds
                    FROM hourly_usage
                    WHERE date_key >= $startPeriod
                    GROUP BY date_key
                    ORDER BY date_key ASC;
                    """;
                cmd.Parameters.AddWithValue("$startPeriod", startDate);
            }

            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                var period = reader.GetString(0);
                var whTotal = reader.GetDouble(1);
                var wattsSum = reader.GetDouble(2);
                var sampleCount = reader.GetInt64(3);
                var peakWatts = reader.GetDouble(4);
                var activeSeconds = reader.GetInt64(5);

                double kwh = Math.Round(whTotal / 1000.0, 4);
                decimal costIdr = Math.Round((decimal)(whTotal / 1000.0) * tariffPerKwhIdr, 2);
                double avgWatts = sampleCount > 0 ? Math.Round(wattsSum / sampleCount, 2) : 0.0;
                int activeMinutes = (int)Math.Round(activeSeconds / 60.0);

                items.Add(new HistoryItem(period, kwh, costIdr, avgWatts, Math.Round(peakWatts, 2), activeMinutes));
            }
        }

        return new HistoryResponse(normalized, tariffPerKwhIdr, items);
    }
}
