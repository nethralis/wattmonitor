using System.Runtime.InteropServices;
using LibreHardwareMonitor.Hardware;

namespace WattMonitor.Agent.Telemetry;

public sealed class HardwareSensorService : IDisposable
{
    [StructLayout(LayoutKind.Sequential)]
    private struct SystemPowerStatus
    {
        public byte ACLineStatus;
        public byte BatteryFlag;
        public byte BatteryLifePercent;
        public byte SystemStatusFlag;
        public int BatteryLifeTime;
        public int BatteryFullLifeTime;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetSystemPowerStatus(out SystemPowerStatus lpSystemPowerStatus);

    private readonly Computer _computer;
    private bool _disposed;

    public HardwareSensorService()
    {
        _computer = new Computer
        {
            IsCpuEnabled = true,
            IsGpuEnabled = true,
            IsBatteryEnabled = true,
            IsMemoryEnabled = false,
            IsMotherboardEnabled = false,
            IsControllerEnabled = false,
            IsNetworkEnabled = false,
            IsStorageEnabled = false
        };

        _computer.Open();
    }

    public IReadOnlyList<string> DumpDetectedSensors()
    {
        var lines = new List<string>();
        foreach (var hardware in _computer.Hardware)
        {
            hardware.Update();
            lines.Add($"[{hardware.HardwareType}] {hardware.Name}");
            foreach (var sensor in hardware.Sensors)
            {
                if (sensor.SensorType is SensorType.Power or SensorType.Level or SensorType.Load or SensorType.Temperature)
                {
                    lines.Add($"  - ({sensor.SensorType}) {sensor.Name}: {sensor.Value?.ToString("F2") ?? "null"}");
                }
            }

            foreach (var sub in hardware.SubHardware)
            {
                sub.Update();
                lines.Add($"  [Sub:{sub.HardwareType}] {sub.Name}");
                foreach (var sensor in sub.Sensors)
                {
                    if (sensor.SensorType is SensorType.Power or SensorType.Level)
                    {
                        lines.Add($"    - ({sensor.SensorType}) {sensor.Name}: {sensor.Value?.ToString("F2") ?? "null"}");
                    }
                }
            }
        }
        return lines;
    }

    public PowerReading Read(CalibrationConfig config)
    {
        double cpuPkgWatts = 0.0;
        double cpuTotalLoadPct = 0.0;
        double cpuTempC = 0.0;
        bool hasCpuPower = false;

        double gpuWatts = 0.0;
        double gpuTempC = 0.0;
        bool hasGpuPower = false;

        double batteryChargeWatts = 0.0;
        double batteryDischargeWatts = 0.0;
        double batteryLevel = 0.0;
        double batteryHealth = 0.0;

        foreach (var hardware in _computer.Hardware)
        {
            hardware.Update();

            if (hardware.HardwareType == HardwareType.Cpu)
            {
                foreach (var sensor in hardware.Sensors)
                {
                    if (sensor.SensorType == SensorType.Power &&
                        sensor.Name.Contains("Package", StringComparison.OrdinalIgnoreCase) &&
                        sensor.Value.HasValue &&
                        sensor.Value.Value > 0.05)
                    {
                        cpuPkgWatts = sensor.Value.Value;
                        hasCpuPower = true;
                    }
                    else if (sensor.SensorType == SensorType.Load &&
                             sensor.Name.Contains("CPU Total", StringComparison.OrdinalIgnoreCase) &&
                             sensor.Value.HasValue)
                    {
                        cpuTotalLoadPct = sensor.Value.Value;
                    }
                    else if (sensor.SensorType == SensorType.Temperature &&
                             (sensor.Name.Contains("Package", StringComparison.OrdinalIgnoreCase) ||
                              sensor.Name.Contains("Core Average", StringComparison.OrdinalIgnoreCase)) &&
                             sensor.Value.HasValue && sensor.Value.Value > 0)
                    {
                        cpuTempC = sensor.Value.Value;
                    }
                }
            }
            else if (hardware.HardwareType is HardwareType.GpuNvidia or HardwareType.GpuAmd)
            {
                foreach (var sensor in hardware.Sensors)
                {
                    if (sensor.SensorType == SensorType.Power && sensor.Value.HasValue)
                    {
                        gpuWatts = sensor.Value.Value;
                        hasGpuPower = true;
                    }
                    else if (sensor.SensorType == SensorType.Temperature &&
                             sensor.Name.Contains("Core", StringComparison.OrdinalIgnoreCase) &&
                             sensor.Value.HasValue && sensor.Value.Value > 0)
                    {
                        gpuTempC = sensor.Value.Value;
                    }
                }
            }
            else if (hardware.HardwareType == HardwareType.Battery)
            {
                foreach (var sensor in hardware.Sensors)
                {
                    if (sensor.SensorType == SensorType.Power && sensor.Value.HasValue)
                    {
                        if (sensor.Name.Contains("Charge/Discharge Rate", StringComparison.OrdinalIgnoreCase))
                        {
                            if (sensor.Value.Value >= 0)
                                batteryChargeWatts = sensor.Value.Value;
                            else
                                batteryDischargeWatts = Math.Abs(sensor.Value.Value);
                        }
                        else if (sensor.Name.Contains("Charge Rate", StringComparison.OrdinalIgnoreCase))
                        {
                            batteryChargeWatts = sensor.Value.Value;
                        }
                        else if (sensor.Name.Contains("Discharge Rate", StringComparison.OrdinalIgnoreCase))
                        {
                            batteryDischargeWatts = sensor.Value.Value;
                        }
                    }
                    else if (sensor.SensorType == SensorType.Level && sensor.Value.HasValue)
                    {
                        if (sensor.Name.Contains("Charge Level", StringComparison.OrdinalIgnoreCase))
                        {
                            batteryLevel = sensor.Value.Value;
                        }
                        else if (sensor.Name.Contains("Degradation Level", StringComparison.OrdinalIgnoreCase))
                        {
                            batteryHealth = Math.Clamp(100.0 - sensor.Value.Value, 0.0, 100.0);
                        }
                    }
                }
            }
        }

        // If Windows Defender blocks WinRing0/MSR (or non-Admin), estimate CPU watts from CPU Total Load %
        // using the laptop's calibrated profile so Wall Power is never stuck at 0W CPU.
        if (!hasCpuPower && cpuTotalLoadPct > 0.0)
        {
            bool isGamingProfile = config.GamingThresholdWatts >= 40.0;
            double idleW = isGamingProfile ? 5.5 : 3.5;
            double maxW = isGamingProfile ? 36.0 : 18.0;
            double loadFraction = Math.Clamp(cpuTotalLoadPct / 100.0, 0.0, 1.0);
            cpuPkgWatts = idleW + (maxW - idleW) * Math.Pow(loadFraction, 0.85);
        }

        // Prefer Windows ACLineStatus (1 = Online/AC, 0 = Offline/Battery) so Conservation Mode (0W rate) is detected accurately.
        bool isOnAcPower = GetSystemPowerStatus(out var powerStatus)
            ? powerStatus.ACLineStatus == 1
            : batteryDischargeWatts <= 0.1;

        var (wallWatts, status, isCharging) = PowerEstimator.Estimate(
            cpuPkgWatts,
            gpuWatts,
            batteryChargeWatts,
            isOnAcPower,
            config);

        // Conservation Mode / Charge Limit: plugged into AC, battery held below 95%, not actively charging.
        bool isChargeLimited = isOnAcPower && !isCharging && batteryLevel > 10.0 && batteryLevel < 95.0;

        return new PowerReading(
            Timestamp: DateTimeOffset.Now,
            CpuPackageWatts: Math.Round(cpuPkgWatts, 2),
            HasCpuPowerSensor: hasCpuPower,
            CpuTempC: Math.Round(cpuTempC, 1),
            GpuWatts: Math.Round(gpuWatts, 2),
            HasGpuPowerSensor: hasGpuPower,
            GpuTempC: Math.Round(gpuTempC, 1),
            BatteryChargeWatts: Math.Round(batteryChargeWatts, 2),
            BatteryDischargeWatts: Math.Round(batteryDischargeWatts, 2),
            BatteryLevelPercent: Math.Round(batteryLevel, 1),
            BatteryHealthPercent: Math.Round(batteryHealth, 1),
            IsOnAcPower: isOnAcPower,
            IsCharging: isCharging,
            IsChargeLimited: isChargeLimited,
            EstimatedWallWatts: wallWatts,
            Status: status);
    }

    public void Dispose()
    {
        if (_disposed) return;
        _computer.Close();
        _disposed = true;
    }
}
