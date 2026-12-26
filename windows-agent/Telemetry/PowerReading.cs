namespace WattMonitor.Agent.Telemetry;

public enum WorkloadStatus
{
    Idle,
    Normal,
    Heavy
}

public sealed record CalibrationConfig(
    decimal TariffPerKwhIdr = 1444.70m,
    double BaseSystemWatts = 10.0,
    double ScreenWatts = 5.0,
    double AdapterEfficiency = 0.87,
    double GamingThresholdWatts = 45.0,
    string ApiPin = "",
    string DeviceId = "",
    string DeviceSecret = ""
);

public sealed record PowerReading(
    DateTimeOffset Timestamp,
    double CpuPackageWatts,
    bool HasCpuPowerSensor,
    double CpuTempC,
    double GpuWatts,
    bool HasGpuPowerSensor,
    double GpuTempC,
    double BatteryChargeWatts,
    double BatteryDischargeWatts,
    double BatteryLevelPercent,
    double BatteryHealthPercent,
    bool IsOnAcPower,
    bool IsCharging,
    bool IsChargeLimited,
    double EstimatedWallWatts,
    WorkloadStatus Status
);

public sealed record LiveSnapshot(
    DateTimeOffset Timestamp,
    string Status,
    double WallPowerWatts,
    double CpuPackageWatts,
    bool HasCpuPowerSensor,
    double CpuTempC,
    double GpuWatts,
    bool HasGpuPowerSensor,
    double GpuTempC,
    double BatteryChargeWatts,
    double BatteryDischargeWatts,
    double BatteryLevelPercent,
    double BatteryHealthPercent,
    bool IsOnAcPower,
    bool IsCharging,
    bool IsChargeLimited,
    double SessionWh,
    double TodayKwh,
    decimal TodayCostIdr,
    double MonthKwh,
    decimal MonthCostIdr,
    decimal TariffPerKwhIdr,
    string DeviceModel,
    string CpuName,
    string GpuName,
    int RamGb,
    string ProfileName
);

public sealed record HistoryItem(
    string Period,
    double Kwh,
    decimal CostIdr,
    double AvgWatts,
    double PeakWatts,
    int ActiveMinutes
);

public sealed record HistoryResponse(
    string Range,
    decimal TariffPerKwhIdr,
    IReadOnlyList<HistoryItem> Items
);
