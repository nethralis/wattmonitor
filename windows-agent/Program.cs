using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Windows.Forms;
using WattMonitor.Agent.Api;
using WattMonitor.Agent.Data;
using WattMonitor.Agent.Telemetry;
using WattMonitor.Agent.UI;

namespace WattMonitor.Agent;

internal static class Program
{
    [DllImport("kernel32.dll")]
    private static extern IntPtr GetConsoleWindow();

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    private const int SwHide = 0;

    [STAThread]
    private static async Task Main(string[] args)
    {
        var isAdmin = IsRunningAsAdmin();
        var dumpOnly = args.Contains("--dump", StringComparer.OrdinalIgnoreCase);
        var consoleMode = args.Contains("--console", StringComparer.OrdinalIgnoreCase);
        var samplesArg = args.FirstOrDefault(a => a.StartsWith("--samples=", StringComparison.OrdinalIgnoreCase));
        int maxSamples = samplesArg is not null && int.TryParse(samplesArg.Split('=')[1], out var n) ? n : 0;

        using var sensorService = new HardwareSensorService();

        // Quick diagnostic modes
        if (dumpOnly)
        {
            Console.WriteLine($"Running as Administrator: {(isAdmin ? "YES" : "NO")}");
            foreach (var line in sensorService.DumpDetectedSensors())
            {
                Console.WriteLine(line);
            }
            return;
        }

        if (maxSamples > 0)
        {
            var cfg = new CalibrationConfig();
            Console.WriteLine($"Running as Administrator: {(isAdmin ? "YES" : "NO")}");
            double sessionWh = 0;
            for (int i = 0; i < maxSamples; i++)
            {
                var r = sensorService.Read(cfg);
                sessionWh += r.EstimatedWallWatts * (2.0 / 3600.0);
                Console.WriteLine(
                    $"[{r.Timestamp:HH:mm:ss}] Wall: {r.EstimatedWallWatts,6:F2} W ({r.Status,-6}) | " +
                    $"CPU: {(r.HasCpuPowerSensor ? $"{r.CpuPackageWatts,5:F2}W" : "  N/A ")} | " +
                    $"GPU: {(r.HasGpuPowerSensor ? $"{r.GpuWatts,5:F2}W" : "  N/A ")} | " +
                    $"Batt: {r.BatteryLevelPercent,5:F1}% | Sesi: {sessionWh:F4} Wh");
                if (i + 1 < maxSamples) await Task.Delay(2000);
            }
            return;
        }

        // Full Agent Mode: SQLite + TelemetryEngine + LAN API + UDP Discovery + Cloud Sync
        var dbStore = new AppDbStore();
        using var engine = new TelemetryEngine(sensorService, dbStore);
        using var discovery = new LanDiscoveryService(LocalApiHost.DefaultPort);
        using var cloudSync = new CloudSyncService(engine);
        await using var apiHost = new LocalApiHost(engine, isAdmin, dbStore.DbPath, LocalApiHost.DefaultPort);

        engine.Start();
        discovery.Start();
        cloudSync.Start();
        await apiHost.StartAsync();

        if (consoleMode)
        {
            var ips = string.Join(", ", LocalApiHost.GetLocalIpv4Addresses());
            Console.WriteLine("=== WattMonitor Agent (Console Mode) ===");
            Console.WriteLine($"Admin      : {(isAdmin ? "YES" : "NO (CPU Package Power butuh Run as Admin)")}");
            Console.WriteLine($"Database   : {dbStore.DbPath}");
            Console.WriteLine($"LAN API    : http://0.0.0.0:{LocalApiHost.DefaultPort}/api/v1/live (IPs: {ips})");
            Console.WriteLine($"WebSocket  : ws://<ip>:{LocalApiHost.DefaultPort}/ws/live");
            Console.WriteLine("Tekan Ctrl+C untuk berhenti.\n");

            engine.SnapshotUpdated += snap =>
            {
                Console.WriteLine(
                    $"[{snap.Timestamp:HH:mm:ss}] Wall: {snap.WallPowerWatts,6:F2} W ({snap.Status,-6}) | " +
                    $"CPU: {(snap.HasCpuPowerSensor ? $"{snap.CpuPackageWatts,5:F2}W" : "  N/A ")} | " +
                    $"GPU: {(snap.HasGpuPowerSensor ? $"{snap.GpuWatts,5:F2}W" : "  N/A ")} | " +
                    $"Hari ini: {snap.TodayKwh:F4} kWh (Rp {snap.TodayCostIdr:N2})");
            };

            var exitEvent = new ManualResetEventSlim(false);
            Console.CancelKeyPress += (_, e) =>
            {
                e.Cancel = true;
                exitEvent.Set();
            };
            exitEvent.Wait();
        }
        else
        {
            // Hide console window and run cleanly in System Tray
            var handle = GetConsoleWindow();
            if (handle != IntPtr.Zero)
            {
                ShowWindow(handle, SwHide);
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new TrayAppContext(engine, LocalApiHost.DefaultPort, isAdmin));
        }

        await apiHost.StopAsync();
    }

    private static bool IsRunningAsAdmin()
    {
        using var identity = WindowsIdentity.GetCurrent();
        var principal = new WindowsPrincipal(identity);
        return principal.IsInRole(WindowsBuiltInRole.Administrator);
    }
}
