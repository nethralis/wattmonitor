import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/telemetry_models.dart';

class DashboardScreen extends StatelessWidget {
  final List<PairedDevice> devices;
  final String? activeDeviceId;
  final LiveSnapshot? snapshot;
  final bool isConnected;
  final bool isRefreshing;
  final bool isCloudMode;
  final String hostLabel;
  final String? errorMessage;
  final VoidCallback onReconnect;
  final VoidCallback onResetSession;
  final VoidCallback onAddDevice;
  final ValueChanged<String> onSelectDevice;
  final ValueChanged<PairedDevice> onRenameDevice;
  final ValueChanged<PairedDevice> onDeleteDevice;

  const DashboardScreen({
    super.key,
    required this.devices,
    required this.activeDeviceId,
    required this.snapshot,
    required this.isConnected,
    required this.isRefreshing,
    required this.isCloudMode,
    required this.hostLabel,
    required this.errorMessage,
    required this.onReconnect,
    required this.onResetSession,
    required this.onAddDevice,
    required this.onSelectDevice,
    required this.onRenameDevice,
    required this.onDeleteDevice,
  });

  static final _idrFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  Color _statusColor(String status, Color primary) {
    switch (status.toLowerCase()) {
      case 'heavy':
      case 'gaming':
        return const Color(0xFFEF4444);
      case 'normal':
      case 'light':
        return const Color(0xFFF59E0B);
      default:
        return primary;
    }
  }

  String _normalizeStatusLabel(String status) {
    switch (status.toLowerCase()) {
      case 'offline':
        return 'OFFLINE';
      case 'gaming':
      case 'heavy':
        return 'HEAVY';
      case 'light':
      case 'normal':
        return 'NORMAL';
      default:
        return 'IDLE';
    }
  }

  String _formatLastSeen(DateTime lastSeen) {
    final diff = DateTime.now().difference(lastSeen);
    if (diff.inMinutes < 1) return 'Baru saja';
    if (diff.inMinutes < 60) return '${diff.inMinutes} mnt lalu';
    if (diff.inHours < 24) return '${diff.inHours} jam lalu';
    return '${diff.inDays} hari lalu';
  }

  void _showSpecBottomSheet(BuildContext context, PairedDevice dev, LiveSnapshot? snap) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final textPrimary = isDark ? Colors.white : const Color(0xFF111827);
    final textMuted = isDark ? const Color(0xFF8B92A5) : const Color(0xFF6B7280);
    final accent = theme.colorScheme.primary;

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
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
            Row(
              children: [
                Icon(Icons.laptop_windows_rounded, color: accent, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    dev.name,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: textPrimary),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    isCloudMode ? 'Cloud (4G/5G)' : 'LAN Wi-Fi',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: accent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SpecRow(
              label: 'Model',
              value: (snap?.deviceModel.isNotEmpty ?? false) ? snap!.deviceModel : 'Update Windows Agent ke v1.1',
              textPrimary: textPrimary,
              textMuted: textMuted,
            ),
            _SpecRow(
              label: 'CPU',
              value: (snap?.cpuName.isNotEmpty ?? false) ? snap!.cpuName : '-',
              textPrimary: textPrimary,
              textMuted: textMuted,
            ),
            _SpecRow(
              label: 'GPU',
              value: (snap?.gpuName.isNotEmpty ?? false) ? snap!.gpuName : '-',
              textPrimary: textPrimary,
              textMuted: textMuted,
            ),
            _SpecRow(
              label: 'RAM',
              value: (snap != null && snap.ramGb > 0) ? '${snap.ramGb} GB' : '-',
              textPrimary: textPrimary,
              textMuted: textMuted,
            ),
            _SpecRow(
              label: 'Profil Auto',
              value: (snap?.profileName.isNotEmpty ?? false) ? snap!.profileName : 'Default',
              textPrimary: accent,
              textMuted: textMuted,
            ),
            _SpecRow(
              label: 'Battery Health',
              value: (snap != null && snap.batteryHealthPercent > 0)
                  ? '${snap.batteryHealthPercent.toStringAsFixed(1)}%${snap.isChargeLimited ? " · Charge Limit" : ""}'
                  : (snap?.isChargeLimited == true ? 'Charge Limit aktif' : '-'),
              textPrimary: textPrimary,
              textMuted: textMuted,
            ),
            _SpecRow(
              label: 'Suhu Live',
              value: snap == null || snap.isOffline
                  ? '-'
                  : 'CPU ${snap.cpuTempC > 0 ? "${snap.cpuTempC.toStringAsFixed(0)}°C" : "N/A"}  ·  GPU ${snap.gpuTempC > 0 ? "${snap.gpuTempC.toStringAsFixed(0)}°C" : "N/A"}',
              textPrimary: textPrimary,
              textMuted: textMuted,
            ),
            _SpecRow(
              label: 'Alamat LAN',
              value: '${dev.hostIp}:${dev.port}',
              textPrimary: textPrimary,
              textMuted: textMuted,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      onRenameDevice(dev);
                    },
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text('Ganti Nama'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      onDeleteDevice(dev);
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFEF4444),
                      side: const BorderSide(color: Color(0xFFEF4444)),
                    ),
                    icon: const Icon(Icons.delete_outline, size: 17),
                    label: const Text('Hapus'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = theme.colorScheme.surface;
    final border = theme.dividerColor;
    final primary = theme.colorScheme.primary;
    final textPrimary = isDark ? Colors.white : const Color(0xFF111827);
    final textMuted = isDark ? const Color(0xFF8B92A5) : const Color(0xFF6B7280);

    if (devices.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.laptop_windows_outlined, size: 32, color: primary),
              ),
              const SizedBox(height: 16),
              Text(
                'Belum ada laptop terhubung',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                'Tap Add Device lalu scan QR Code dari jendela WattMonitor di laptop lo.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: textMuted, height: 1.4),
              ),
              const SizedBox(height: 22),
              FilledButton.icon(
                onPressed: onAddDevice,
                icon: const Icon(Icons.add),
                label: const Text('Add Device'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final activeDev = devices.firstWhere(
      (d) => d.id == activeDeviceId,
      orElse: () => devices.first,
    );
    final snap = snapshot;
    final statusColor = snap != null ? _statusColor(snap.status, primary) : textMuted;
    final statusText = snap != null ? _normalizeStatusLabel(snap.status) : 'OFFLINE';

    return RefreshIndicator(
      onRefresh: () async => onReconnect(),
      color: primary,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 108),
        children: [
          // Device Switcher Strip
          SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: devices.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                if (index == devices.length) {
                  return ActionChip(
                    avatar: Icon(Icons.add, size: 16, color: textMuted),
                    label: Text('Add Device', style: TextStyle(fontSize: 12.5, color: textMuted)),
                    backgroundColor: surface,
                    side: BorderSide(color: border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    onPressed: onAddDevice,
                  );
                }
                final dev = devices[index];
                final selected = dev.id == activeDev.id;
                return ChoiceChip(
                  label: Text(dev.name, style: const TextStyle(fontSize: 12.5)),
                  selected: selected,
                  showCheckmark: false,
                  selectedColor: primary.withValues(alpha: 0.16),
                  backgroundColor: surface,
                  side: BorderSide(color: selected ? primary : border),
                  labelStyle: TextStyle(
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? primary : textPrimary,
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  onSelected: (_) => onSelectDevice(dev.id),
                );
              },
            ),
          ),
          const SizedBox(height: 10),

          // Clickable Device Status Header (tap to open Spec & Profile bottom sheet)
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _showSpecBottomSheet(context, activeDev, snap),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isConnected ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            isConnected
                                ? hostLabel
                                : (errorMessage ?? 'Menghubungkan ke $hostLabel...'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: isConnected ? textPrimary : textMuted,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: textMuted),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: onReconnect,
                icon: isRefreshing
                    ? SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2, color: primary),
                      )
                    : Icon(Icons.refresh_rounded, size: 19, color: textMuted),
                visualDensity: VisualDensity.compact,
                tooltip: 'Refresh (LAN / Cloud)',
              ),
            ],
          ),

          // Fixed 2px progress slot (zero layout shift on refresh)
          SizedBox(
            height: 2,
            child: isRefreshing
                ? LinearProgressIndicator(
                    backgroundColor: Colors.transparent,
                    color: primary,
                  )
                : null,
          ),
          const SizedBox(height: 8),

          // Primary Watt Readout Card
          Container(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'ESTIMASI DAYA',
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.0,
                        fontWeight: FontWeight.w600,
                        color: textMuted,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (snap?.isCharging == true) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF38BDF8).withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'CHARGING',
                              style: TextStyle(
                                color: Color(0xFF38BDF8),
                                fontWeight: FontWeight.w700,
                                fontSize: 10,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Text(
                          statusText,
                          style: TextStyle(
                            color: statusColor,
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      snap != null ? snap.wallPowerWatts.toStringAsFixed(1) : '--',
                      style: TextStyle(
                        fontSize: 58,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -1.5,
                        color: textPrimary,
                        height: 1.0,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'W',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w500,
                        color: textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Divider(color: border, height: 1),
                const SizedBox(height: 12),
                Text(
                  snap == null
                      ? 'Menunggu data sensor...'
                      : snap.isOffline
                          ? 'Laptop mati / sleep  ·  Terakhir aktif ${snap.lastSeenAt != null ? _formatLastSeen(snap.lastSeenAt!) : "-"}'
                          : '${snap.isOnAcPower ? (snap.isCharging ? "Charging" : (snap.isChargeLimited ? "Charge Limit" : "AC")) : "Baterai"}  ·  ${snap.batteryLevelPercent.toStringAsFixed(0)}%  ·  ${_idrFormat.format(snap.tariffPerKwhIdr)}/kWh',
                  style: TextStyle(
                    fontSize: 12,
                    color: textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // CPU / GPU / Session unified hairline strip
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _StripMetric(
                    label: 'CPU',
                    value: snap == null || snap.isOffline
                        ? '--'
                        : (snap.hasCpuPowerSensor
                            ? '${snap.cpuPackageWatts.toStringAsFixed(1)} W'
                            : (snap.cpuPackageWatts > 0
                                ? '~${snap.cpuPackageWatts.toStringAsFixed(1)} W'
                                : 'N/A')),
                    textPrimary: textPrimary,
                    textMuted: textMuted,
                  ),
                ),
                Container(width: 1, height: 32, color: border),
                Expanded(
                  child: _StripMetric(
                    label: 'GPU',
                    value: snap == null
                        ? '--'
                        : (snap.hasGpuPowerSensor ? '${snap.gpuWatts.toStringAsFixed(1)} W' : 'iGPU'),
                    textPrimary: textPrimary,
                    textMuted: textMuted,
                  ),
                ),
                Container(width: 1, height: 32, color: border),
                Expanded(
                  child: _StripMetric(
                    label: 'SESI',
                    value: snap != null ? '${snap.sessionWh.toStringAsFixed(1)} Wh' : '--',
                    textPrimary: textPrimary,
                    textMuted: textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Today & Month Summary Cards
          Row(
            children: [
              Expanded(
                child: _SummaryCard(
                  title: 'HARI INI',
                  costText: snap != null ? _idrFormat.format(snap.todayCostIdr) : '--',
                  kwhText: snap != null ? '${snap.todayKwh.toStringAsFixed(3)} kWh' : '-- kWh',
                  surface: surface,
                  border: border,
                  accent: primary,
                  textPrimary: textPrimary,
                  textMuted: textMuted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _SummaryCard(
                  title: 'BULAN INI',
                  costText: snap != null ? _idrFormat.format(snap.monthCostIdr) : '--',
                  kwhText: snap != null ? '${snap.monthKwh.toStringAsFixed(3)} kWh' : '-- kWh',
                  surface: surface,
                  border: border,
                  accent: primary,
                  textPrimary: textPrimary,
                  textMuted: textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: onAddDevice,
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Add Device'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: textPrimary,
                  backgroundColor: surface,
                  side: BorderSide(color: border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                ),
              ),
              const SizedBox(width: 10),
              TextButton.icon(
                onPressed: isConnected ? onResetSession : null,
                icon: const Icon(Icons.restart_alt, size: 16),
                label: const Text('Reset sesi'),
                style: TextButton.styleFrom(
                  foregroundColor: textMuted,
                  textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SpecRow extends StatelessWidget {
  final String label;
  final String value;
  final Color textPrimary;
  final Color textMuted;

  const _SpecRow({
    required this.label,
    required this.value,
    required this.textPrimary,
    required this.textMuted,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(label, style: TextStyle(fontSize: 12.5, color: textMuted)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _StripMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color textPrimary;
  final Color textMuted;

  const _StripMetric({
    required this.label,
    required this.value,
    required this.textPrimary,
    required this.textMuted,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            letterSpacing: 0.9,
            fontWeight: FontWeight.w600,
            color: textMuted,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String title;
  final String costText;
  final String kwhText;
  final Color surface;
  final Color border;
  final Color accent;
  final Color textPrimary;
  final Color textMuted;

  const _SummaryCard({
    required this.title,
    required this.costText,
    required this.kwhText,
    required this.surface,
    required this.border,
    required this.accent,
    required this.textPrimary,
    required this.textMuted,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 0.9,
              fontWeight: FontWeight.w600,
              color: textMuted,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            costText,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            kwhText,
            style: TextStyle(
              fontSize: 12,
              color: accent,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
