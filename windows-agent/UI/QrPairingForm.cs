using System.Drawing;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Forms;
using QRCoder;
using WattMonitor.Agent.Api;
using WattMonitor.Agent.Telemetry;

namespace WattMonitor.Agent.UI;

public sealed class QrPairingForm : Form
{
    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    private const int DwmwaUseImmersiveDarkMode = 20;

    public QrPairingForm(TelemetryEngine engine, int apiPort, Icon appIcon)
    {
        var cfg = engine.GetSettings();
        var ip = LocalApiHost.GetLocalIpv4Addresses().FirstOrDefault() ?? "127.0.0.1";

        var payload = JsonSerializer.Serialize(new
        {
            v = 2,
            deviceId = cfg.DeviceId,
            secret = cfg.DeviceSecret,
            host = Environment.MachineName,
            ip,
            port = apiPort,
            pin = cfg.ApiPin
        });

        Text = "Pairing QR — WattMonitor";
        Icon = appIcon;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        StartPosition = FormStartPosition.CenterParent;
        ClientSize = new Size(340, 420);
        BackColor = Color.FromArgb(32, 32, 32);
        ForeColor = Color.FromArgb(245, 245, 245);
        Font = new Font("Segoe UI Variable Text", 9F);

        HandleCreated += (_, _) =>
        {
            int useDark = 1;
            DwmSetWindowAttribute(Handle, DwmwaUseImmersiveDarkMode, ref useDark, sizeof(int));
        };

        var title = new Label
        {
            Text = "Scan QR dari Aplikasi HP",
            Font = new Font("Segoe UI Semibold", 11F),
            ForeColor = Color.White,
            Location = new Point(20, 16),
            Size = new Size(300, 24),
            TextAlign = ContentAlignment.MiddleCenter
        };

        var subtitle = new Label
        {
            Text = $"Laptop: {Environment.MachineName} ({ip}:{apiPort})\nBisa dipantau lewat Wi-Fi lokal maupun 4G/5G.",
            Font = new Font("Segoe UI", 8.2F),
            ForeColor = Color.FromArgb(166, 166, 166),
            Location = new Point(20, 42),
            Size = new Size(300, 34),
            TextAlign = ContentAlignment.MiddleCenter
        };

        using var qrGen = new QRCodeGenerator();
        using var qrData = qrGen.CreateQrCode(payload, QRCodeGenerator.ECCLevel.M);
        using var qrCode = new QRCode(qrData);
        var qrBitmap = qrCode.GetGraphic(8, Color.Black, Color.White, drawQuietZones: true);

        var qrBox = new PictureBox
        {
            Image = qrBitmap,
            SizeMode = PictureBoxSizeMode.Zoom,
            BackColor = Color.White,
            Location = new Point(45, 86),
            Size = new Size(250, 250)
        };

        var copyBtn = new Button
        {
            Text = "Salin Kode Pairing",
            Bounds = new Rectangle(45, 350, 150, 32),
            FlatStyle = FlatStyle.Flat,
            BackColor = Color.FromArgb(50, 50, 50),
            ForeColor = Color.White,
            Font = new Font("Segoe UI Semibold", 8.5F),
            Cursor = Cursors.Hand
        };
        copyBtn.FlatAppearance.BorderColor = Color.FromArgb(70, 70, 70);
        copyBtn.Click += (_, _) =>
        {
            try
            {
                Clipboard.SetText(payload);
                copyBtn.Text = "Tersalin!";
            }
            catch { }
        };

        var closeBtn = new Button
        {
            Text = "Tutup",
            Bounds = new Rectangle(205, 350, 90, 32),
            FlatStyle = FlatStyle.Flat,
            BackColor = Color.FromArgb(96, 205, 255),
            ForeColor = Color.FromArgb(16, 16, 16),
            Font = new Font("Segoe UI Semibold", 8.5F),
            Cursor = Cursors.Hand
        };
        closeBtn.FlatAppearance.BorderSize = 0;
        closeBtn.Click += (_, _) => Close();

        Controls.AddRange(new Control[] { title, subtitle, qrBox, copyBtn, closeBtn });
        FormClosed += (_, _) => qrBitmap.Dispose();
    }
}
