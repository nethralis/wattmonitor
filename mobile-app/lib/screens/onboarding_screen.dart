import 'package:flutter/material.dart';

import '../services/watt_api_service.dart';
import 'qr_scanner_screen.dart';

class OnboardingScreen extends StatefulWidget {
  final WattApiService api;
  final VoidCallback onPaired;
  final VoidCallback onSkip;

  const OnboardingScreen({
    super.key,
    required this.api,
    required this.onPaired,
    required this.onSkip,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _startScan() async {
    setState(() => _error = null);
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );
    if (raw == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await widget.api.applyQrPayload(raw);
      if (mounted) widget.onPaired();
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'QR tidak valid. Pastikan scan QR dari jendela WattMonitor di laptop.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = theme.colorScheme.primary;
    final surface = theme.colorScheme.surface;
    final border = theme.dividerColor;
    final textPrimary = isDark ? Colors.white : const Color(0xFF111827);
    final textMuted = isDark ? const Color(0xFF8B92A5) : const Color(0xFF6B7280);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.bolt_rounded, color: accent, size: 30),
              ),
              const SizedBox(height: 20),
              Text(
                'Hubungkan ke Laptop',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Pantau pemakaian listrik laptop (Watt, kWh, & biaya Rupiah) secara real-time lewat Wi-Fi lokal maupun kuota 4G/5G.',
                style: TextStyle(fontSize: 14, color: textMuted, height: 1.45),
              ),
              const SizedBox(height: 26),

              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: border),
                ),
                child: Column(
                  children: [
                    _StepItem(
                      numText: '1',
                      title: 'Jalankan WattMonitor di Laptop',
                      desc: 'Klik ikon petir hijau di pojok kanan bawah Windows (System Tray).',
                      accent: accent,
                      textPrimary: textPrimary,
                      textMuted: textMuted,
                    ),
                    const SizedBox(height: 16),
                    _StepItem(
                      numText: '2',
                      title: 'Klik tombol "Pairing QR"',
                      desc: 'Jendela QR Code bakal muncul di layar laptop lo.',
                      accent: accent,
                      textPrimary: textPrimary,
                      textMuted: textMuted,
                    ),
                    const SizedBox(height: 16),
                    _StepItem(
                      numText: '3',
                      title: 'Scan QR dari sini',
                      desc: 'Pencet tombol di bawah — scan sekali aja, selanjutnya otomatis nyambung.',
                      accent: accent,
                      textPrimary: textPrimary,
                      textMuted: textMuted,
                    ),
                  ],
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.orangeAccent, fontSize: 12.5),
                ),
              ],

              const Spacer(),

              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _startScan,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.qr_code_scanner),
                  label: Text(
                    _busy ? 'Menghubungkan...' : 'Scan QR Laptop',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: _busy ? null : widget.onSkip,
                  style: TextButton.styleFrom(foregroundColor: textMuted),
                  child: const Text('Lewati (atur IP manual nanti)'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepItem extends StatelessWidget {
  final String numText;
  final String title;
  final String desc;
  final Color accent;
  final Color textPrimary;
  final Color textMuted;

  const _StepItem({
    required this.numText,
    required this.title,
    required this.desc,
    required this.accent,
    required this.textPrimary,
    required this.textMuted,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              numText,
              style: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textPrimary),
              ),
              const SizedBox(height: 2),
              Text(desc, style: TextStyle(fontSize: 12.5, color: textMuted, height: 1.35)),
            ],
          ),
        ),
      ],
    );
  }
}
