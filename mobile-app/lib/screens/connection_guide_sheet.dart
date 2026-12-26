import 'package:flutter/material.dart';

void showConnectionGuideSheet(BuildContext context) {
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;
  final textPrimary = isDark ? Colors.white : const Color(0xFF111827);
  final textMuted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
  final accent = theme.colorScheme.primary;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: theme.colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: theme.dividerColor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Cara Konek ke Laptop',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            'Cukup pairing sekali, langsung jalan di Wi-Fi maupun 4G/5G.',
            style: TextStyle(fontSize: 13, color: textMuted),
          ),
          const SizedBox(height: 18),
          _GuideStep(
            number: '1',
            title: 'Buka WattMonitor di Laptop',
            body: 'Klik ikon petir hijau di pojok kanan bawah Windows (System Tray), lalu klik tombol "Pairing QR".',
            accent: accent,
            textPrimary: textPrimary,
            textMuted: textMuted,
          ),
          const SizedBox(height: 12),
          _GuideStep(
            number: '2',
            title: 'Scan QR dari Aplikasi HP',
            body: 'Buka tab Pengaturan → tap "Scan QR Laptop" → arahkan kamera ke QR di layar laptop.',
            accent: accent,
            textPrimary: textPrimary,
            textMuted: textMuted,
          ),
          const SizedBox(height: 12),
          _GuideStep(
            number: '3',
            title: 'Otomatis Pindah LAN ↔ Cloud',
            body: 'Saat 1 Wi-Fi, HP pakai koneksi LAN super cepat (2 detik). Saat beda jaringan / pakai kuota 4G/5G, otomatis pindah ke Cloud (5 detik) tanpa setting ulang.',
            accent: accent,
            textPrimary: textPrimary,
            textMuted: textMuted,
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Mengerti'),
            ),
          ),
        ],
      ),
    ),
  );
}

class _GuideStep extends StatelessWidget {
  final String number;
  final String title;
  final String body;
  final Color accent;
  final Color textPrimary;
  final Color textMuted;

  const _GuideStep({
    required this.number,
    required this.title,
    required this.body,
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
            color: accent.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              number,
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
              Text(body, style: TextStyle(fontSize: 12.5, color: textMuted, height: 1.35)),
            ],
          ),
        ),
      ],
    );
  }
}
