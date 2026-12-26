import 'package:flutter/material.dart';

import '../models/telemetry_models.dart';
import '../services/watt_api_service.dart';
import 'connection_guide_sheet.dart';
import 'qr_scanner_screen.dart';

class SettingsScreen extends StatefulWidget {
  final WattApiService api;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final VoidCallback onConnectionChanged;

  const SettingsScreen({
    super.key,
    required this.api,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.onConnectionChanged,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _ipCtrl = TextEditingController();
  final _portCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();

  final _tariffCtrl = TextEditingController(text: '1444.70');
  final _baseSysCtrl = TextEditingController(text: '10.0');
  final _screenCtrl = TextEditingController(text: '5.0');
  final _effCtrl = TextEditingController(text: '87');
  final _gamingCtrl = TextEditingController(text: '55.0');

  bool _scanning = false;
  bool _saving = false;
  List<DiscoveredHost> _discovered = [];

  @override
  void initState() {
    super.initState();
    _ipCtrl.text = widget.api.hostIp;
    _portCtrl.text = widget.api.port.toString();
    _pinCtrl.text = widget.api.apiPin;
    _loadRemoteSettings();
  }

  @override
  void dispose() {
    _ipCtrl.dispose();
    _portCtrl.dispose();
    _pinCtrl.dispose();
    _tariffCtrl.dispose();
    _baseSysCtrl.dispose();
    _screenCtrl.dispose();
    _effCtrl.dispose();
    _gamingCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRemoteSettings() async {
    try {
      final s = await widget.api.getSettings();
      if (!mounted) return;
      setState(() {
        _tariffCtrl.text = s.tariffPerKwhIdr.toStringAsFixed(2);
        _baseSysCtrl.text = s.baseSystemWatts.toStringAsFixed(1);
        _screenCtrl.text = s.screenWatts.toStringAsFixed(1);
        _effCtrl.text = (s.adapterEfficiency * 100).toStringAsFixed(0);
        _gamingCtrl.text = s.gamingThresholdWatts.toStringAsFixed(1);
      });
    } catch (_) {}
  }

  Future<void> _scanLan() async {
    setState(() {
      _scanning = true;
      _discovered = [];
    });
    final hosts = await widget.api.discoverLanHosts();
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _discovered = hosts;
    });
    if (hosts.isEmpty) {
      _showSnack('Laptop tidak ditemukan di Wi-Fi. Pastikan WattMonitor jalan & Firewall terbuka.');
    } else if (hosts.length == 1) {
      _selectHost(hosts.first);
    }
  }

  Future<void> _selectHost(DiscoveredHost host) async {
    _ipCtrl.text = host.ip;
    _portCtrl.text = host.port.toString();
    await _saveConnection();
  }

  Future<void> _saveConnection() async {
    final ip = _ipCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim()) ?? 58420;
    final pin = _pinCtrl.text.trim();

    await widget.api.saveConnectionPrefs(ip: ip, portNumber: port, pin: pin);
    widget.onConnectionChanged();

    try {
      final health = await widget.api.checkHealth();
      await _loadRemoteSettings();
      _showSnack('Terhubung ke ${health['host']} ($ip:$port)');
    } catch (e) {
      _showSnack('Koneksi disimpan, tapi gagal ping laptop: $e');
    }
  }

  Future<void> _saveCalibration() async {
    setState(() => _saving = true);
    try {
      final effPct = double.tryParse(_effCtrl.text.trim()) ?? 87.0;
      final updated = CalibrationSettings(
        tariffPerKwhIdr: double.tryParse(_tariffCtrl.text.trim()) ?? 1444.70,
        baseSystemWatts: double.tryParse(_baseSysCtrl.text.trim()) ?? 10.0,
        screenWatts: double.tryParse(_screenCtrl.text.trim()) ?? 5.0,
        adapterEfficiency: (effPct / 100.0).clamp(0.5, 1.0),
        gamingThresholdWatts: double.tryParse(_gamingCtrl.text.trim()) ?? 55.0,
        apiPin: _pinCtrl.text.trim(),
      );
      await widget.api.updateSettings(updated);
      _showSnack('Tarif PLN & kalibrasi berhasil di-sync ke laptop!');
    } catch (e) {
      _showSnack('Gagal sync ke laptop: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _scanQrCode() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );
    if (raw == null || !mounted) return;
    try {
      final host = await widget.api.applyQrPayload(raw);
      _ipCtrl.text = widget.api.hostIp;
      _portCtrl.text = widget.api.port.toString();
      _pinCtrl.text = widget.api.apiPin;
      widget.onConnectionChanged();
      await _loadRemoteSettings();
      _showSnack('Pairing berhasil ke $host (Wi-Fi & Cloud 4G/5G aktif!)');
    } catch (e) {
      _showSnack('QR tidak valid: $e');
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _SectionCard(
          title: 'Tampilan Tema',
          children: [
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_outlined, size: 16),
                    label: Text('Terang'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_outlined, size: 16),
                    label: Text('Gelap'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_outlined, size: 16),
                    label: Text('Sistem'),
                  ),
                ],
                selected: {widget.themeMode},
                onSelectionChanged: (s) => widget.onThemeModeChanged(s.first),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        _SectionCard(
          title: 'Koneksi Laptop (QR / Wi-Fi / Cloud)',
          children: [
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _scanQrCode,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Scan QR Laptop (Wi-Fi & 4G/5G)'),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _scanning ? null : _scanLan,
                    icon: _scanning
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.radar, size: 18),
                    label: Text(_scanning ? 'Scanning...' : 'Scan Wi-Fi'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => showConnectionGuideSheet(context),
                  icon: const Icon(Icons.help_outline, size: 18),
                  label: const Text('Panduan'),
                ),
              ],
            ),
            if (widget.api.hasCloudPairing) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.cloud_done_outlined, size: 15, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Cloud Pairing aktif (${widget.api.savedHostName.isNotEmpty ? widget.api.savedHostName : widget.api.deviceId.substring(0, 8)})',
                      style: TextStyle(fontSize: 12, color: accent),
                    ),
                  ),
                ],
              ),
            ],
            if (_discovered.isNotEmpty) ...[
              const SizedBox(height: 10),
              ..._discovered.map(
                (h) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.laptop_windows, color: accent),
                  title: Text(h.hostName),
                  subtitle: Text('${h.ip}:${h.port}'),
                  trailing: TextButton(
                    onPressed: () => _selectHost(h),
                    child: const Text('Pilih'),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _ipCtrl,
                    decoration: const InputDecoration(labelText: 'IP Laptop'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 1,
                  child: TextField(
                    controller: _portCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Port'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _pinCtrl,
              decoration: const InputDecoration(
                labelText: 'PIN API (Opsional)',
                hintText: 'Kosongkan jika tidak pakai PIN',
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _saveConnection,
                child: const Text('Test & Simpan Koneksi'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        _SectionCard(
          title: 'Tarif Listrik PLN (Rp / kWh)',
          children: [
            TextField(
              controller: _tariffCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Tarif per kWh (Rupiah)',
                prefixText: 'Rp ',
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _PresetChip(
                  label: '900 VA (Rp 1.352)',
                  onTap: () => setState(() => _tariffCtrl.text = '1352.00'),
                ),
                _PresetChip(
                  label: '1300/2200 VA (Rp 1.444,70)',
                  onTap: () => setState(() => _tariffCtrl.text = '1444.70'),
                ),
                _PresetChip(
                  label: '3500+ VA (Rp 1.699,53)',
                  onTap: () => setState(() => _tariffCtrl.text = '1699.53'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),

        _SectionCard(
          title: 'Kalibrasi Daya Laptop',
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _baseSysCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Base System (W)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _screenCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Layar (W)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _effCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Efisiensi Charger (%)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _gamingCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Batas Gaming (W)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _saveCalibration,
                icon: const Icon(Icons.sync),
                label: Text(_saving ? 'Menyimpan...' : 'Simpan & Sync ke Laptop'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _SectionCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : const Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _PresetChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      onPressed: onTap,
    );
  }
}
