using System.Management;
using System.Text.RegularExpressions;

namespace WattMonitor.Agent.Telemetry;

public sealed record HardwareProfile(
    string DeviceModel,
    string CpuName,
    string GpuName,
    int RamGb,
    bool HasDedicatedGpu,
    string ProfileName
);

public static class SystemSpecScanner
{
    public static HardwareProfile Scan()
    {
        string manufacturer = QueryFirst("Win32_ComputerSystem", "Manufacturer");
        string model = QueryFirst("Win32_ComputerSystem", "Model");
        string deviceModel = $"{manufacturer} {model}".Trim();
        if (string.IsNullOrWhiteSpace(deviceModel)) deviceModel = Environment.MachineName;

        string cpuName = QueryFirst("Win32_Processor", "Name");
        if (string.IsNullOrWhiteSpace(cpuName)) cpuName = "Unknown CPU";

        var gpus = QueryAll("Win32_VideoController", "Name")
            .Where(g => !string.IsNullOrWhiteSpace(g) &&
                        !g.Contains("Microsoft Basic", StringComparison.OrdinalIgnoreCase) &&
                        !g.Contains("Virtual", StringComparison.OrdinalIgnoreCase))
            .Distinct()
            .ToList();

        bool hasDgpu = gpus.Any(g =>
            g.Contains("NVIDIA", StringComparison.OrdinalIgnoreCase) ||
            g.Contains("GeForce", StringComparison.OrdinalIgnoreCase) ||
            g.Contains("RTX", StringComparison.OrdinalIgnoreCase) ||
            g.Contains("GTX", StringComparison.OrdinalIgnoreCase) ||
            g.Contains("Radeon RX", StringComparison.OrdinalIgnoreCase) ||
            g.Contains("Arc A", StringComparison.OrdinalIgnoreCase));

        string gpuName = gpus.Count > 0 ? string.Join(" + ", gpus) : "Integrated GPU";

        int ramGb = 8;
        try
        {
            var rawMem = QueryFirst("Win32_ComputerSystem", "TotalPhysicalMemory");
            if (ulong.TryParse(rawMem, out var bytes) && bytes > 0)
            {
                ramGb = (int)Math.Round(bytes / (1024.0 * 1024.0 * 1024.0));
            }
        }
        catch { }

        // Match actual H/HS/HX/HK laptop CPUs (never accidentally match "12th Gen"!)
        bool isHighPowerCpu = Regex.IsMatch(
            cpuName,
            @"\b(i[3579]-\d{4,5}H[KSX]?|Ultra\s+\d\s+\d{3}H|Ryzen\s+\d\s+\d{4}H[SX]?)\b",
            RegexOptions.IgnoreCase);

        string profileName = (hasDgpu || isHighPowerCpu) ? "Gaming / Workstation" : "Ultrabook / Office";

        return new HardwareProfile(
            DeviceModel: deviceModel,
            CpuName: cpuName,
            GpuName: gpuName,
            RamGb: ramGb,
            HasDedicatedGpu: hasDgpu,
            ProfileName: profileName
        );
    }

    public static CalibrationConfig CreateAutoCalibration(HardwareProfile profile)
    {
        if (profile.ProfileName.StartsWith("Gaming", StringComparison.OrdinalIgnoreCase))
        {
            return new CalibrationConfig(
                TariffPerKwhIdr: 1444.70m,
                BaseSystemWatts: 10.0,
                ScreenWatts: 5.0,
                AdapterEfficiency: 0.87,
                GamingThresholdWatts: 45.0
            );
        }

        return new CalibrationConfig(
            TariffPerKwhIdr: 1444.70m,
            BaseSystemWatts: 6.0,
            ScreenWatts: 4.0,
            AdapterEfficiency: 0.88,
            GamingThresholdWatts: 28.0
        );
    }

    private static string QueryFirst(string wmiClass, string property)
    {
        try
        {
            using var searcher = new ManagementObjectSearcher($"SELECT {property} FROM {wmiClass}");
            foreach (var obj in searcher.Get())
            {
                var val = obj[property]?.ToString()?.Trim();
                if (!string.IsNullOrWhiteSpace(val)) return val;
            }
        }
        catch { }
        return string.Empty;
    }

    private static List<string> QueryAll(string wmiClass, string property)
    {
        var list = new List<string>();
        try
        {
            using var searcher = new ManagementObjectSearcher($"SELECT {property} FROM {wmiClass}");
            foreach (var obj in searcher.Get())
            {
                var val = obj[property]?.ToString()?.Trim();
                if (!string.IsNullOrWhiteSpace(val)) list.Add(val);
            }
        }
        catch { }
        return list;
    }
}
