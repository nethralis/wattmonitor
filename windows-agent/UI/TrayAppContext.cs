using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;
using WattMonitor.Agent.Api;
using WattMonitor.Agent.Telemetry;

namespace WattMonitor.Agent.UI;

public sealed class TrayAppContext : ApplicationContext
{
    private readonly TelemetryEngine _engine;
    private readonly NotifyIcon _notifyIcon;
    private readonly ToolStripMenuItem _statusItem;
    private readonly ToolStripMenuItem _todayItem;
    private readonly ToolStripMenuItem _monthItem;
    private readonly ToolStripMenuItem _endpointItem;
    private readonly string _primaryUrl;
    private readonly Icon _trayIcon;
    private readonly DesktopMonitorForm _dashboardForm;

    public TrayAppContext(TelemetryEngine engine, int apiPort, bool isAdmin)
    {
        _engine = engine;
        var ip = LocalApiHost.GetLocalIpv4Addresses().FirstOrDefault() ?? "127.0.0.1";
        _primaryUrl = $"http://{ip}:{apiPort}";
        _trayIcon = CreateLightningIcon();
        _dashboardForm = new DesktopMonitorForm(engine, apiPort, isAdmin, _trayIcon);

        _statusItem = new ToolStripMenuItem("Memuat sensor...") { Enabled = false };
        _todayItem = new ToolStripMenuItem("Hari ini: -") { Enabled = false };
        _monthItem = new ToolStripMenuItem("Bulan ini: -") { Enabled = false };

        var adminHint = isAdmin ? "Admin: OK" : "Admin: NO (CPU N/A)";
        _endpointItem = new ToolStripMenuItem($"LAN API: {_primaryUrl} ({adminHint})");
        _endpointItem.Click += (_, _) =>
        {
            try
            {
                Clipboard.SetText(_primaryUrl);
                _notifyIcon?.ShowBalloonTip(2000, "WattMonitor", $"URL disalin: {_primaryUrl}", ToolTipIcon.Info);
            }
            catch { }
        };

        var openLogsItem = new ToolStripMenuItem("Buka Folder Log (.csv)");
        openLogsItem.Click += (_, _) =>
        {
            try
            {
                _engine.FlushLogs();
                Process.Start(new ProcessStartInfo
                {
                    FileName = _engine.LogsDirectory,
                    UseShellExecute = true
                });
            }
            catch { }
        };

        var resetItem = new ToolStripMenuItem("Reset Sesi");
        resetItem.Click += (_, _) => _engine.ResetSession();

        var exitItem = new ToolStripMenuItem("Keluar");
        exitItem.Click += (_, _) => ExitThread();

        var openDashboardItem = new ToolStripMenuItem("Buka Dashboard Desktop")
        {
            Font = new Font(SystemFonts.MenuFont ?? Control.DefaultFont, FontStyle.Bold)
        };
        openDashboardItem.Click += (_, _) => ShowDashboard();

        var menu = new ContextMenuStrip();
        menu.Items.Add(openDashboardItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(_statusItem);
        menu.Items.Add(_todayItem);
        menu.Items.Add(_monthItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(_endpointItem);
        menu.Items.Add(openLogsItem);
        menu.Items.Add(resetItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(exitItem);

        _notifyIcon = new NotifyIcon
        {
            Icon = _trayIcon,
            ContextMenuStrip = menu,
            Visible = true,
            Text = "WattMonitor - Starting..."
        };
        _notifyIcon.MouseDoubleClick += (_, _) => ShowDashboard();
        _notifyIcon.MouseClick += (_, e) =>
        {
            if (e.Button == MouseButtons.Left) ShowDashboard();
        };

        UpdateUi(_engine.GetLatestSnapshot());
        _engine.SnapshotUpdated += OnSnapshotUpdated;
    }

    private void ShowDashboard()
    {
        if (_dashboardForm.IsDisposed) return;
        if (!_dashboardForm.Visible)
        {
            _dashboardForm.Show();
        }
        if (_dashboardForm.WindowState == FormWindowState.Minimized)
        {
            _dashboardForm.WindowState = FormWindowState.Normal;
        }
        _dashboardForm.Activate();
    }

    private void OnSnapshotUpdated(LiveSnapshot snapshot)
    {
        if (_dashboardForm.Visible)
        {
            _dashboardForm.UpdateSnapshot(snapshot);
        }

        if (_notifyIcon.ContextMenuStrip?.InvokeRequired == true)
        {
            try
            {
                _notifyIcon.ContextMenuStrip.BeginInvoke(() => UpdateUi(snapshot));
            }
            catch { }
        }
        else
        {
            UpdateUi(snapshot);
        }
    }

    private void UpdateUi(LiveSnapshot snap)
    {
        var cpuText = snap.HasCpuPowerSensor ? $"{snap.CpuPackageWatts:F1}W" : "N/A";
        var gpuText = snap.HasGpuPowerSensor ? $"{snap.GpuWatts:F1}W" : "N/A";

        _statusItem.Text = $"Live: {snap.WallPowerWatts:F1} W ({snap.Status}) | CPU {cpuText} / GPU {gpuText}";
        _todayItem.Text = $"Hari ini: {snap.TodayKwh:F3} kWh (Rp {snap.TodayCostIdr:N0})";
        _monthItem.Text = $"Bulan ini: {snap.MonthKwh:F3} kWh (Rp {snap.MonthCostIdr:N0})";

        // NotifyIcon.Text max length is 63 chars on Windows
        var tooltip = $"WattMonitor: {snap.WallPowerWatts:F1}W ({snap.Status})\nHari ini: Rp {snap.TodayCostIdr:N0}";
        _notifyIcon.Text = tooltip.Length > 63 ? tooltip[..63] : tooltip;
    }

    private static Icon CreateLightningIcon()
    {
        try
        {
            var exeIcon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            if (exeIcon is not null) return exeIcon;
        }
        catch { }

        using var bmp = new Bitmap(32, 32);
        using var g = Graphics.FromImage(bmp);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Color.Transparent);

        using var boltBrush = new LinearGradientBrush(
            new Point(8, 2), new Point(24, 30),
            Color.FromArgb(52, 235, 178),
            Color.FromArgb(56, 189, 248));
        var bolt = new[]
        {
            new Point(19, 1),
            new Point(5, 17),
            new Point(15, 17),
            new Point(12, 31),
            new Point(27, 14),
            new Point(17, 14)
        };
        g.FillPolygon(boltBrush, bolt);

        var hIcon = bmp.GetHicon();
        return Icon.FromHandle(hIcon);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _engine.SnapshotUpdated -= OnSnapshotUpdated;
            _dashboardForm.AllowRealClose = true;
            _dashboardForm.Close();
            _dashboardForm.Dispose();
            _notifyIcon.Visible = false;
            _notifyIcon.Dispose();
            _trayIcon.Dispose();
        }
        base.Dispose(disposing);
    }
}
