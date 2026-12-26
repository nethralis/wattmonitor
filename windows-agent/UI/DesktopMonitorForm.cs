using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Forms;
using WattMonitor.Agent.Api;
using WattMonitor.Agent.Telemetry;

namespace WattMonitor.Agent.UI;

public sealed class DesktopMonitorForm : Form
{
    public const string CurrentVersion = "1.2.0";
    private const string LatestReleaseApiUrl = "https://api.github.com/repos/nethralis/wattmonitor/releases/latest";
    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    private const int DwmwaUseImmersiveDarkMode = 20;

    // Native Windows 11 Dark Fluent palette
    private static readonly Color WinBg = Color.FromArgb(32, 32, 32);         // #202020
    private static readonly Color WinCard = Color.FromArgb(43, 43, 43);       // #2B2B2B
    private static readonly Color WinCardAlt = Color.FromArgb(50, 50, 50);    // #323232
    private static readonly Color WinBorder = Color.FromArgb(62, 62, 62);     // #3E3E3E
    private static readonly Color WinText = Color.FromArgb(245, 245, 245);
    private static readonly Color WinMuted = Color.FromArgb(166, 166, 166);
    private static readonly Color AccentGreen = Color.FromArgb(74, 222, 128);
    private static readonly Color AccentBlue = Color.FromArgb(96, 205, 255);  // Windows 11 Dark Accent
    private static readonly Color AccentAmber = Color.FromArgb(251, 191, 36);
    private static readonly Color AccentRed = Color.FromArgb(248, 113, 113);

    private readonly TelemetryEngine _engine;
    private readonly string _hostInfo;
    private readonly bool _isAdmin;

    private readonly Label _wattLabel;
    private readonly Label _statusLabel;
    private readonly Label _subInfoLabel;
    private readonly (Label Name, Label Value)[] _sensorRows = new (Label, Label)[5];

    private readonly Label _sessionValLabel;
    private readonly Label _todayCostLabel;
    private readonly Label _todayKwhLabel;
    private readonly Label _monthCostLabel;
    private readonly Label _monthKwhLabel;

    private readonly TextBox _tariffBox;
    private readonly CheckBox _topMostCheck;

    public bool AllowRealClose { get; set; }

    public DesktopMonitorForm(TelemetryEngine engine, int apiPort, bool isAdmin, Icon appIcon)
    {
        _engine = engine;
        _isAdmin = isAdmin;
        var ip = LocalApiHost.GetLocalIpv4Addresses().FirstOrDefault() ?? "127.0.0.1";
        _hostInfo = $"{Environment.MachineName} ({ip}:{apiPort})";

        Text = $"WattMonitor — {Environment.MachineName}";
        Icon = appIcon;
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(428, 496);
        BackColor = WinBg;
        ForeColor = WinText;
        Font = new Font("Segoe UI Variable Text", 9F, FontStyle.Regular);
        DoubleBuffered = true;

        HandleCreated += (_, _) =>
        {
            int useDark = 1;
            DwmSetWindowAttribute(Handle, DwmwaUseImmersiveDarkMode, ref useDark, sizeof(int));
        };

        // 1) Top Hero Card
        var heroPanel = CreateRoundedCard(new Rectangle(16, 14, 396, 108), 8);
        var heroCaption = new Label
        {
            Text = "Estimasi Daya Colokan",
            Font = new Font("Segoe UI Semibold", 8.5F),
            ForeColor = WinMuted,
            BackColor = WinCard,
            Location = new Point(16, 12),
            AutoSize = true
        };
        _statusLabel = new Label
        {
            Text = "IDLE",
            Font = new Font("Segoe UI Semibold", 8.5F),
            ForeColor = AccentGreen,
            BackColor = WinCard,
            Location = new Point(304, 12),
            Size = new Size(76, 18),
            TextAlign = ContentAlignment.MiddleRight
        };
        _wattLabel = new Label
        {
            Text = "-- W",
            Font = new Font("Segoe UI Semibold", 28F),
            ForeColor = WinText,
            BackColor = WinCard,
            Location = new Point(12, 30),
            Size = new Size(270, 48)
        };
        _subInfoLabel = new Label
        {
            Text = _hostInfo,
            Font = new Font("Segoe UI", 8.2F),
            ForeColor = WinMuted,
            BackColor = WinCard,
            Location = new Point(16, 82),
            Size = new Size(364, 18)
        };
        heroPanel.Controls.AddRange(new Control[] { heroCaption, _statusLabel, _wattLabel, _subInfoLabel });
        Controls.Add(heroPanel);

        // 2) Native Dark Sensor Breakdown Card (no white Win32 ListView header!)
        var tableCaption = new Label
        {
            Text = "Sensor && Breakdown Daya",
            Font = new Font("Segoe UI Semibold", 8.5F),
            ForeColor = WinMuted,
            Location = new Point(18, 132),
            AutoSize = true
        };
        Controls.Add(tableCaption);

        var sensorCard = CreateRoundedCard(new Rectangle(16, 154, 396, 158), 8);

        // Header strip inside card
        var colLeft = new Label
        {
            Text = "Komponen",
            Font = new Font("Segoe UI Semibold", 8F),
            ForeColor = WinMuted,
            BackColor = WinCard,
            Location = new Point(16, 10),
            AutoSize = true
        };
        var colRight = new Label
        {
            Text = "Daya / Nilai",
            Font = new Font("Segoe UI Semibold", 8F),
            ForeColor = WinMuted,
            BackColor = WinCard,
            Location = new Point(260, 10),
            Size = new Size(120, 16),
            TextAlign = ContentAlignment.MiddleRight
        };
        var headerDivider = new Panel
        {
            Bounds = new Rectangle(14, 30, 368, 1),
            BackColor = WinBorder
        };
        sensorCard.Controls.AddRange(new Control[] { colLeft, colRight, headerDivider });

        for (int i = 0; i < 5; i++)
        {
            int y = 37 + (i * 23);
            var nameLbl = new Label
            {
                Text = "-",
                Font = new Font("Segoe UI", 8.8F),
                ForeColor = WinText,
                BackColor = WinCard,
                Location = new Point(16, y),
                Size = new Size(230, 20),
                TextAlign = ContentAlignment.MiddleLeft
            };
            var valLbl = new Label
            {
                Text = "-",
                Font = new Font("Consolas", 9F),
                ForeColor = WinText,
                BackColor = WinCard,
                Location = new Point(246, y),
                Size = new Size(134, 20),
                TextAlign = ContentAlignment.MiddleRight
            };
            _sensorRows[i] = (nameLbl, valLbl);
            sensorCard.Controls.Add(nameLbl);
            sensorCard.Controls.Add(valLbl);
        }
        Controls.Add(sensorCard);

        // 3) Summary Card (Sesi / Hari Ini / Bulan Ini)
        var summaryPanel = CreateRoundedCard(new Rectangle(16, 322, 396, 74), 8);

        var lblSesi = CreateMiniHeader("Sesi Ini", new Point(16, 10));
        _sessionValLabel = new Label
        {
            Text = "-- Wh",
            Font = new Font("Segoe UI Semibold", 12F),
            ForeColor = WinText,
            BackColor = WinCard,
            Location = new Point(16, 29),
            Size = new Size(110, 24)
        };

        var lblToday = CreateMiniHeader("Hari Ini", new Point(136, 10));
        _todayCostLabel = new Label
        {
            Text = "Rp --",
            Font = new Font("Segoe UI Semibold", 12F),
            ForeColor = WinText,
            BackColor = WinCard,
            Location = new Point(136, 27),
            Size = new Size(120, 22)
        };
        _todayKwhLabel = new Label
        {
            Text = "0.000 kWh",
            Font = new Font("Segoe UI", 8.2F),
            ForeColor = AccentBlue,
            BackColor = WinCard,
            Location = new Point(136, 50),
            Size = new Size(120, 16)
        };

        var lblMonth = CreateMiniHeader("Bulan Ini", new Point(264, 10));
        _monthCostLabel = new Label
        {
            Text = "Rp --",
            Font = new Font("Segoe UI Semibold", 12F),
            ForeColor = WinText,
            BackColor = WinCard,
            Location = new Point(264, 27),
            Size = new Size(120, 22)
        };
        _monthKwhLabel = new Label
        {
            Text = "0.000 kWh",
            Font = new Font("Segoe UI", 8.2F),
            ForeColor = AccentBlue,
            BackColor = WinCard,
            Location = new Point(264, 50),
            Size = new Size(120, 16)
        };

        summaryPanel.Controls.AddRange(new Control[]
        {
            lblSesi, _sessionValLabel,
            lblToday, _todayCostLabel, _todayKwhLabel,
            lblMonth, _monthCostLabel, _monthKwhLabel
        });
        Controls.Add(summaryPanel);

        // 4) Quick PLN Tariff Bar
        var tariffPanel = CreateRoundedCard(new Rectangle(16, 406, 396, 40), 8);
        var tariffLbl = new Label
        {
            Text = "Tarif PLN (Rp/kWh)",
            ForeColor = WinMuted,
            BackColor = WinCard,
            Font = new Font("Segoe UI", 8.5F),
            Location = new Point(14, 11),
            AutoSize = true
        };
        _tariffBox = new TextBox
        {
            Text = _engine.GetSettings().TariffPerKwhIdr.ToString("F2", CultureInfo.InvariantCulture),
            Location = new Point(132, 8),
            Size = new Size(96, 23),
            BackColor = WinBg,
            ForeColor = WinText,
            BorderStyle = BorderStyle.FixedSingle
        };
        var saveTariffBtn = CreateWin11Button("Simpan", new Rectangle(236, 7, 72, 26), AccentBlue, isPrimary: true);
        saveTariffBtn.Click += (_, _) => SaveTariff();

        _topMostCheck = new CheckBox
        {
            Text = "On Top",
            ForeColor = WinMuted,
            BackColor = WinCard,
            Font = new Font("Segoe UI", 8.2F),
            Location = new Point(318, 10),
            AutoSize = true
        };
        _topMostCheck.CheckedChanged += (_, _) => TopMost = _topMostCheck.Checked;

        tariffPanel.Controls.AddRange(new Control[] { tariffLbl, _tariffBox, saveTariffBtn, _topMostCheck });
        Controls.Add(tariffPanel);

        // 5) Bottom Action Buttons
        var qrBtn = CreateWin11Button("Pairing QR", new Rectangle(16, 456, 86, 28), AccentBlue, isPrimary: true);
        qrBtn.Click += (_, _) =>
        {
            using var qrForm = new QrPairingForm(_engine, apiPort, Icon ?? appIcon);
            qrForm.ShowDialog(this);
        };

        var specBtn = CreateWin11Button("Spek", new Rectangle(108, 456, 62, 28), WinCardAlt);
        specBtn.Click += (_, _) => ShowHardwareSpecDialog();

        var openLogBtn = CreateWin11Button("Log", new Rectangle(176, 456, 56, 28), WinCardAlt);
        openLogBtn.Click += (_, _) =>
        {
            try
            {
                _engine.FlushLogs();
                Process.Start(new ProcessStartInfo { FileName = _engine.LogsDirectory, UseShellExecute = true });
            }
            catch { }
        };

        var resetBtn = CreateWin11Button("Reset", new Rectangle(238, 456, 64, 28), WinCardAlt);
        resetBtn.Click += (_, _) => _engine.ResetSession();

        var updateBtn = CreateWin11Button("Cek Update", new Rectangle(308, 456, 104, 28), WinCardAlt);
        updateBtn.Click += async (_, _) => await CheckForUpdatesAsync(updateBtn);

        Controls.AddRange(new Control[] { qrBtn, specBtn, openLogBtn, resetBtn, updateBtn });

        FormClosing += (_, e) =>
        {
            if (!AllowRealClose && e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                Hide();
            }
        };

        UpdateSnapshot(_engine.GetLatestSnapshot());
    }

    private void SaveTariff()
    {
        var raw = _tariffBox.Text.Trim().Replace(",", ".");
        if (decimal.TryParse(raw, NumberStyles.Any, CultureInfo.InvariantCulture, out var parsed) && parsed >= 0)
        {
            var current = _engine.GetSettings();
            _engine.UpdateSettings(current with { TariffPerKwhIdr = parsed });
            MessageBox.Show(this, $"Tarif PLN diperbarui ke Rp {parsed:N2}/kWh.", "WattMonitor",
                MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
        else
        {
            MessageBox.Show(this, "Format angka tarif tidak valid (contoh: 1444.70).", "WattMonitor",
                MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }

    private void ShowHardwareSpecDialog()
    {
        var p = _engine.HardwareProfile;
        var cfg = _engine.GetSettings();
        var snap = _engine.GetLatestSnapshot();
        var bhText = snap.BatteryHealthPercent > 0 ? $"{snap.BatteryHealthPercent:F1}%" : "N/A";
        var limitText = snap.IsChargeLimited ? "Aktif (Charge Limit / Conservation)" : (snap.IsCharging ? "Sedang Mengisi" : "Normal");
        var tempText = $"CPU {(snap.CpuTempC > 0 ? $"{snap.CpuTempC:F0}°C" : "N/A")} · GPU {(snap.GpuTempC > 0 ? $"{snap.GpuTempC:F0}°C" : "N/A")}";

        var msg =
            $"Model Laptop   : {p.DeviceModel}\n" +
            $"CPU            : {p.CpuName}\n" +
            $"GPU            : {p.GpuName}\n" +
            $"RAM            : {p.RamGb} GB\n" +
            $"Profil Auto    : {p.ProfileName}\n" +
            $"Battery Health : {bhText} ({limitText})\n" +
            $"Suhu Live      : {tempText}\n\n" +
            $"Kalibrasi Aktif:\n" +
            $"• Base System + Layar : {(cfg.BaseSystemWatts + cfg.ScreenWatts):F1} W\n" +
            $"• Efisiensi Charger   : {(cfg.AdapterEfficiency * 100):F0}%\n" +
            $"• Batas Beban Heavy   : {cfg.GamingThresholdWatts:F0} W (CPU+GPU)\n" +
            $"• Versi Aplikasi      : v{CurrentVersion}";
        MessageBox.Show(this, msg, $"Info Spek — {Environment.MachineName}",
            MessageBoxButtons.OK, MessageBoxIcon.Information);
    }

    private async Task CheckForUpdatesAsync(Button btn)
    {
        var origText = btn.Text;
        btn.Enabled = false;
        btn.Text = "Cek...";
        try
        {
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(6) };
            http.DefaultRequestHeaders.UserAgent.ParseAdd($"WattMonitor/{CurrentVersion}");
            using var res = await http.GetAsync(LatestReleaseApiUrl);
            if (!res.IsSuccessStatusCode)
            {
                MessageBox.Show(this, "Belum ada rilis baru atau gagal menghubungi GitHub.", "Cek Update",
                    MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            var body = await res.Content.ReadAsStringAsync();
            using var doc = JsonDocument.Parse(body);
            var tag = doc.RootElement.GetProperty("tag_name").GetString() ?? "";
            var htmlUrl = doc.RootElement.GetProperty("html_url").GetString() ?? "https://github.com/nethralis/wattmonitor/releases";
            var cleanTag = tag.TrimStart('v', 'V');

            if (Version.TryParse(cleanTag, out var latest) &&
                Version.TryParse(CurrentVersion, out var current) &&
                latest > current)
            {
                var answer = MessageBox.Show(
                    this,
                    $"Versi baru {tag} tersedia! (Saat ini v{CurrentVersion})\n\nBuka halaman download GitHub sekarang?",
                    "Update Tersedia",
                    MessageBoxButtons.YesNo,
                    MessageBoxIcon.Information);
                if (answer == DialogResult.Yes)
                {
                    Process.Start(new ProcessStartInfo { FileName = htmlUrl, UseShellExecute = true });
                }
            }
            else
            {
                MessageBox.Show(this, $"WattMonitor kamu sudah versi terbaru (v{CurrentVersion})!", "Cek Update",
                    MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, $"Gagal cek update: {ex.Message}", "Cek Update",
                MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        finally
        {
            btn.Text = origText;
            btn.Enabled = true;
        }
    }

    public void UpdateSnapshot(LiveSnapshot snap)
    {
        if (IsDisposed) return;
        if (InvokeRequired)
        {
            try { BeginInvoke(() => UpdateSnapshot(snap)); } catch { }
            return;
        }

        var cfg = _engine.GetSettings();
        var idCulture = new CultureInfo("id-ID");

        _wattLabel.Text = $"{snap.WallPowerWatts:F1} W";
        var statusUpper = snap.Status.ToUpperInvariant();
        _statusLabel.Text = snap.IsCharging ? $"{statusUpper} · CHG" : statusUpper;
        _statusLabel.Location = new Point(250, 12);
        _statusLabel.Size = new Size(130, 18);
        _statusLabel.ForeColor = snap.Status.ToLowerInvariant() switch
        {
            "heavy" or "gaming" => AccentRed,
            "normal" or "light" => AccentAmber,
            _ => AccentGreen
        };

        var powerSource = snap.IsOnAcPower ? (snap.IsCharging ? "Charging" : "AC") : "Baterai";
        var adminTag = _isAdmin ? "Admin" : "Non-Admin";
        _subInfoLabel.Text = $"{powerSource} · Batt {snap.BatteryLevelPercent:F0}% · {_hostInfo} · {adminTag}";

        var cpuLabel = snap.HasCpuPowerSensor
            ? $"{snap.CpuPackageWatts:F2} W"
            : (snap.CpuPackageWatts > 0 ? $"~{snap.CpuPackageWatts:F1} W (Est)" : "N/A (Admin)");
        SetRow(0, "CPU Package", cpuLabel);
        SetRow(1, "GPU Dedicated", snap.HasGpuPowerSensor ? $"{snap.GpuWatts:F2} W" : "iGPU / N/A");
        var battRate = snap.BatteryChargeWatts > 0
            ? $"+{snap.BatteryChargeWatts:F2} W"
            : (snap.BatteryDischargeWatts > 0 ? $"-{snap.BatteryDischargeWatts:F2} W" : "0.00 W");
        SetRow(2, $"Baterai ({snap.BatteryLevelPercent:F0}%)", battRate);
        SetRow(3, "Base System + Layar", $"{(cfg.BaseSystemWatts + cfg.ScreenWatts):F1} W");
        SetRow(4, "Efisiensi Charger", $"{(cfg.AdapterEfficiency * 100):F0}%");

        _sessionValLabel.Text = $"{snap.SessionWh:F1} Wh";
        _todayCostLabel.Text = $"Rp {snap.TodayCostIdr.ToString("N0", idCulture)}";
        _todayKwhLabel.Text = $"{snap.TodayKwh:F3} kWh";
        _monthCostLabel.Text = $"Rp {snap.MonthCostIdr.ToString("N0", idCulture)}";
        _monthKwhLabel.Text = $"{snap.MonthKwh:F3} kWh";
    }

    private void SetRow(int index, string name, string value)
    {
        if (index >= _sensorRows.Length) return;
        var (nLbl, vLbl) = _sensorRows[index];
        if (nLbl.Text != name) nLbl.Text = name;
        if (vLbl.Text != value) vLbl.Text = value;
    }

    private static Panel CreateRoundedCard(Rectangle bounds, int radius)
    {
        var panel = new RoundedPanel(radius, WinCard, WinBorder)
        {
            Bounds = bounds,
            BackColor = WinBg
        };
        return panel;
    }

    private static Label CreateMiniHeader(string text, Point loc) => new()
    {
        Text = text,
        Font = new Font("Segoe UI Semibold", 8F),
        ForeColor = WinMuted,
        BackColor = WinCard,
        Location = loc,
        AutoSize = true
    };

    private static Button CreateWin11Button(string text, Rectangle bounds, Color bg, bool isPrimary = false)
    {
        var btn = new Button
        {
            Text = text,
            Bounds = bounds,
            FlatStyle = FlatStyle.Flat,
            BackColor = bg,
            ForeColor = isPrimary ? Color.FromArgb(16, 16, 16) : WinText,
            Font = new Font("Segoe UI Semibold", 8.5F),
            Cursor = Cursors.Hand
        };
        btn.FlatAppearance.BorderColor = isPrimary ? bg : WinBorder;
        btn.FlatAppearance.BorderSize = 1;
        btn.FlatAppearance.MouseOverBackColor = isPrimary
            ? Color.FromArgb(125, 216, 255)
            : Color.FromArgb(62, 62, 62);
        return btn;
    }

    private sealed class RoundedPanel : Panel
    {
        private readonly int _radius;
        private readonly Color _fill;
        private readonly Color _border;

        public RoundedPanel(int radius, Color fill, Color border)
        {
            _radius = radius;
            _fill = fill;
            _border = border;
            DoubleBuffered = true;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            var rect = new Rectangle(0, 0, Width - 1, Height - 1);
            using var path = BuildRoundedRect(rect, _radius);
            using var fillBrush = new SolidBrush(_fill);
            using var borderPen = new Pen(_border, 1);
            e.Graphics.FillPath(fillBrush, path);
            e.Graphics.DrawPath(borderPen, path);
        }

        private static GraphicsPath BuildRoundedRect(Rectangle r, int radius)
        {
            int d = radius * 2;
            var path = new GraphicsPath();
            path.AddArc(r.X, r.Y, d, d, 180, 90);
            path.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            path.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            path.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }
    }
}
