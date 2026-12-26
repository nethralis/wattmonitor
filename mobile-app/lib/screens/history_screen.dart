import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/telemetry_models.dart';
import '../services/watt_api_service.dart';

enum _MetricMode { energy, cost }

enum _PeriodMode { week, month, year }

enum _ViewMode { chart, calendar }

class HistoryScreen extends StatefulWidget {
  final WattApiService api;

  const HistoryScreen({super.key, required this.api});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  static const _allDevicesKey = '__ALL__';

  _MetricMode _metricMode = _MetricMode.energy;
  _PeriodMode _periodMode = _PeriodMode.month;
  _ViewMode _viewMode = _ViewMode.calendar;
  String _selectedDeviceFilter = _allDevicesKey;

  DateTime _focusedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  int _selectedBarIndex = -1;
  int _selectedDay = DateTime.now().day;

  final Map<String, HistoryResponse> _cache = {};
  bool _loading = true;
  String? _error;

  String get _cacheKey => '${_selectedDeviceFilter}_$_apiRange';
  HistoryResponse? get _data => _cache[_cacheKey];

  static final _idrFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  @override
  void initState() {
    super.initState();
    _selectedDeviceFilter = widget.api.devices.length > 1
        ? _allDevicesKey
        : (widget.api.activeDeviceId ?? _allDevicesKey);
    _load();
  }

  String get _apiRange => switch (_periodMode) {
        _PeriodMode.week => '7d',
        _PeriodMode.month => '30d',
        _PeriodMode.year => '12m',
      };

  Future<void> _load() async {
    final range = _apiRange;
    final filter = _selectedDeviceFilter;
    final key = '${filter}_$range';
    final hasCached = _cache.containsKey(key);
    setState(() {
      _loading = true;
      _error = null;
      if (hasCached) {
        final cachedItems = _cache[key]!.items;
        _selectedBarIndex = cachedItems.isNotEmpty ? cachedItems.length - 1 : -1;
      }
    });
    try {
      HistoryResponse res;
      if (filter == _allDevicesKey) {
        res = await widget.api.getCombinedHistory(range);
      } else {
        final target = widget.api.devices.where((d) => d.id == filter).firstOrNull;
        res = target != null
            ? await widget.api.getHistoryForDevice(target, range)
            : await widget.api.getHistory(range);
      }
      if (mounted) {
        setState(() {
          _cache[key] = res;
          if (_cacheKey == key) {
            _selectedBarIndex = res.items.isNotEmpty ? res.items.length - 1 : -1;
          }
        });
      }
    } catch (e) {
      if (mounted && !hasCached) {
        setState(() => _error = 'Gagal memuat riwayat: $e');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _exportCsv() async {
    final items = _data?.items ?? [];
    if (items.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Belum ada data untuk di-export ke CSV.')),
        );
      }
      return;
    }

    try {
      final deviceLabel = _selectedDeviceFilter == _allDevicesKey
          ? 'SemuaDevice'
          : (widget.api.devices
                  .where((d) => d.id == _selectedDeviceFilter)
                  .firstOrNull
                  ?.name
                  .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_') ??
              'Device');

      final buf = StringBuffer();
      buf.writeln('periode,kwh,biaya_rp,rata_rata_watt,peak_watt,durasi_menit');
      for (final item in items) {
        buf.writeln(
          '${item.period},${item.kwh.toStringAsFixed(4)},${item.costIdr.toStringAsFixed(2)},'
          '${item.avgWatts.toStringAsFixed(2)},${item.peakWatts.toStringAsFixed(2)},${item.activeMinutes}',
        );
      }

      final tempDir = await getTemporaryDirectory();
      final fileName = 'wattmonitor_${deviceLabel}_$_apiRange.csv';
      final file = File('${tempDir.path}/$fileName');
      await file.writeAsString(buf.toString());

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'text/csv')],
        subject: 'Laporan WattMonitor ($deviceLabel - $_apiRange)',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal export CSV: $e')),
        );
      }
    }
  }

  String _formatCompactCost(double cost) {
    if (cost >= 1000000) return 'Rp ${(cost / 1000000).toStringAsFixed(2)}M';
    if (cost >= 10000) return 'Rp ${(cost / 1000).toStringAsFixed(2)}K';
    return _idrFormat.format(cost);
  }

  String _formatHours(int minutes) {
    final hours = minutes / 60.0;
    return hours.toStringAsFixed(1);
  }

  String _periodLabel() {
    if (_periodMode == _PeriodMode.year) {
      return '${_focusedMonth.year}';
    }
    final m = _focusedMonth.month.toString().padLeft(2, '0');
    return '$m/${_focusedMonth.year}';
  }

  void _shiftDate(int delta) {
    setState(() {
      if (_periodMode == _PeriodMode.year) {
        _focusedMonth = DateTime(_focusedMonth.year + delta, _focusedMonth.month, 1);
      } else {
        _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month + delta, 1);
      }
    });
  }

  Map<int, HistoryItem> _dayMapForFocusedMonth(List<HistoryItem> items) {
    final prefix =
        '${_focusedMonth.year}-${_focusedMonth.month.toString().padLeft(2, '0')}-';
    final map = <int, HistoryItem>{};
    for (final item in items) {
      if (item.period.startsWith(prefix) && item.period.length >= 10) {
        final day = int.tryParse(item.period.substring(8, 10));
        if (day != null) map[day] = item;
      }
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = theme.colorScheme.surface;
    final border = theme.dividerColor;
    final accent = theme.colorScheme.primary;
    final textPrimary = isDark ? Colors.white : const Color(0xFF111827);
    final textMuted = isDark ? const Color(0xFF8B92A5) : const Color(0xFF6B7280);
    final pillBg = isDark ? const Color(0xFF1E222B) : const Color(0xFFEDEEF1);

    final items = _data?.items ?? [];
    final dayMap = _dayMapForFocusedMonth(items);
    final totalKwh = items.fold<double>(0, (sum, i) => sum + i.kwh);
    final totalCost = items.fold<double>(0, (sum, i) => sum + i.costIdr);
    final totalMinutes = items.fold<int>(0, (sum, i) => sum + i.activeMinutes);

    final showCalendar = _periodMode == _PeriodMode.month && _viewMode == _ViewMode.calendar;

    HistoryItem? selectedItem;
    if (showCalendar) {
      selectedItem = dayMap[_selectedDay];
    } else if (_selectedBarIndex >= 0 && _selectedBarIndex < items.length) {
      selectedItem = items[_selectedBarIndex];
    }

    String currentFilterLabel() {
      if (_selectedDeviceFilter == _allDevicesKey) {
        return 'Semua Device (${widget.api.devices.length})';
      }
      final found = widget.api.devices.where((d) => d.id == _selectedDeviceFilter).firstOrNull;
      return found?.name ?? 'Semua Device';
    }

    void showDevicePickerSheet() {
      showModalBottomSheet(
        context: context,
        backgroundColor: surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: border,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    'Pilih Sumber Data',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: textPrimary),
                  ),
                ),
                const SizedBox(height: 10),
                _DeviceOptionTile(
                  icon: Icons.devices_rounded,
                  title: 'Semua Device (${widget.api.devices.length} Gabungan)',
                  selected: _selectedDeviceFilter == _allDevicesKey,
                  accent: accent,
                  textPrimary: textPrimary,
                  textMuted: textMuted,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    if (_selectedDeviceFilter != _allDevicesKey) {
                      setState(() => _selectedDeviceFilter = _allDevicesKey);
                      _load();
                    }
                  },
                ),
                ...widget.api.devices.map(
                  (d) => _DeviceOptionTile(
                    icon: Icons.laptop_windows_outlined,
                    title: d.name,
                    selected: _selectedDeviceFilter == d.id,
                    accent: accent,
                    textPrimary: textPrimary,
                    textMuted: textMuted,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      if (_selectedDeviceFilter != d.id) {
                        setState(() => _selectedDeviceFilter = d.id);
                        _load();
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      color: accent,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
        children: [
          // Top compact row: Device Filter Pill + Energy/Cost Toggle
          Row(
            children: [
              if (widget.api.devices.isNotEmpty)
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: showDevicePickerSheet,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _selectedDeviceFilter == _allDevicesKey
                              ? Icons.devices_rounded
                              : Icons.laptop_windows_outlined,
                          size: 15,
                          color: accent,
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 118),
                          child: Text(
                            currentFilterLabel(),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(Icons.keyboard_arrow_down_rounded, size: 17, color: textMuted),
                      ],
                    ),
                  ),
                ),
              const Spacer(),
              Container(
                width: 152,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _TopPillButton(
                        label: 'Energy',
                        selected: _metricMode == _MetricMode.energy,
                        surface: surface,
                        textPrimary: textPrimary,
                        textMuted: textMuted,
                        onTap: () => setState(() => _metricMode = _MetricMode.energy),
                      ),
                    ),
                    Expanded(
                      child: _TopPillButton(
                        label: 'Cost',
                        selected: _metricMode == _MetricMode.cost,
                        surface: surface,
                        textPrimary: textPrimary,
                        textMuted: textMuted,
                        onTap: () => setState(() => _metricMode = _MetricMode.cost),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Main white/dark card container (Midea style)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Week | Month | Year tabs
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _PeriodTab(
                      label: 'Week',
                      selected: _periodMode == _PeriodMode.week,
                      accent: accent,
                      textMuted: textMuted,
                      onTap: () {
                        setState(() {
                          _periodMode = _PeriodMode.week;
                          _viewMode = _ViewMode.chart;
                        });
                        _load();
                      },
                    ),
                    _PeriodTab(
                      label: 'Month',
                      selected: _periodMode == _PeriodMode.month,
                      accent: accent,
                      textMuted: textMuted,
                      onTap: () {
                        setState(() => _periodMode = _PeriodMode.month);
                        _load();
                      },
                    ),
                    _PeriodTab(
                      label: 'Year',
                      selected: _periodMode == _PeriodMode.year,
                      accent: accent,
                      textMuted: textMuted,
                      onTap: () {
                        setState(() {
                          _periodMode = _PeriodMode.year;
                          _viewMode = _ViewMode.chart;
                        });
                        _load();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Date navigator + Calendar/Bar switcher
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 36,
                        decoration: BoxDecoration(
                          color: pillBg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              onPressed: () => _shiftDate(-1),
                              icon: Icon(Icons.chevron_left, size: 18, color: textMuted),
                              visualDensity: VisualDensity.compact,
                            ),
                            Text(
                              _periodLabel(),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: textPrimary,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            IconButton(
                              onPressed: () => _shiftDate(1),
                              icon: Icon(Icons.chevron_right, size: 18, color: textMuted),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_periodMode == _PeriodMode.month) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Tampilan Kalender',
                        onPressed: () => setState(() => _viewMode = _ViewMode.calendar),
                        icon: Icon(
                          Icons.calendar_today_outlined,
                          size: 19,
                          color: _viewMode == _ViewMode.calendar ? accent : textMuted,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      IconButton(
                        tooltip: 'Tampilan Grafik',
                        onPressed: () => setState(() => _viewMode = _ViewMode.chart),
                        icon: Icon(
                          Icons.bar_chart_rounded,
                          size: 21,
                          color: _viewMode == _ViewMode.chart ? accent : textMuted,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                    IconButton(
                      tooltip: 'Share / Export CSV',
                      onPressed: _exportCsv,
                      icon: Icon(Icons.ios_share_rounded, size: 19, color: textMuted),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Summary KPI row (Midea style: Total Energy/Cost + Total Usage Hours)
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: pillBg,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              _metricMode == _MetricMode.energy
                                  ? Icons.bolt_outlined
                                  : Icons.payments_outlined,
                              size: 18,
                              color: textMuted,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _metricMode == _MetricMode.energy ? 'Total Energy' : 'Total Cost',
                                  style: TextStyle(fontSize: 11, color: textMuted),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _metricMode == _MetricMode.energy
                                      ? '${totalKwh.toStringAsFixed(2)} kWh'
                                      : _formatCompactCost(totalCost),
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    color: accent,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: pillBg,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.schedule, size: 18, color: textMuted),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Total Usage', style: TextStyle(fontSize: 11, color: textMuted)),
                                const SizedBox(height: 2),
                                Text(
                                  '${_formatHours(totalMinutes)} h',
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    color: textPrimary,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Subtle 2px progress bar (fixed slot so layout never shifts)
                SizedBox(
                  height: 3,
                  child: _loading
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            backgroundColor: Colors.transparent,
                            color: accent,
                          ),
                        )
                      : null,
                ),
                const SizedBox(height: 12),

                // Content area: keep stable height & show cached/current view without jumping
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: (_loading && _data != null) ? 0.65 : 1.0,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 220),
                    child: (_loading && _data == null)
                        ? const SizedBox(
                            height: 220,
                            child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
                          )
                        : (_error != null && _data == null)
                            ? SizedBox(
                                height: 220,
                                child: Center(
                                  child: Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.orangeAccent),
                                  ),
                                ),
                              )
                            : showCalendar
                                ? _buildCalendarHeatmap(
                                    dayMap: dayMap,
                                    accent: accent,
                                    border: border,
                                    textPrimary: textPrimary,
                                    textMuted: textMuted,
                                    isDark: isDark,
                                  )
                                : _buildBarChart(
                                    items: items,
                                    accent: accent,
                                    border: border,
                                    textMuted: textMuted,
                                    isDark: isDark,
                                  ),
                  ),
                ),

                const SizedBox(height: 16),

                // Selected day/period detail box (Midea style outlined card)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: accent.withValues(alpha: 0.45)),
                    color: accent.withValues(alpha: isDark ? 0.08 : 0.04),
                  ),
                  child: selectedItem == null
                      ? Text(
                          'Belum ada data pada tanggal/periode yang dipilih.',
                          style: TextStyle(fontSize: 12, color: textMuted),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              selectedItem.period,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: textMuted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _metricMode == _MetricMode.cost
                                      ? 'Cost: ${_idrFormat.format(selectedItem.costIdr)}'
                                      : 'Energy: ${selectedItem.kwh.toStringAsFixed(3)} kWh',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: textPrimary,
                                  ),
                                ),
                                Text(
                                  'Usage: ${_formatHours(selectedItem.activeMinutes)} h',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Rata-rata ${selectedItem.avgWatts.toStringAsFixed(1)} W  ·  Peak ${selectedItem.peakWatts.toStringAsFixed(1)} W  ·  ${_idrFormat.format(selectedItem.costIdr)}',
                              style: TextStyle(fontSize: 11, color: textMuted),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCalendarHeatmap({
    required Map<int, HistoryItem> dayMap,
    required Color accent,
    required Color border,
    required Color textPrimary,
    required Color textMuted,
    required bool isDark,
  }) {
    final daysInMonth = DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0).day;
    final firstWeekday = DateTime(_focusedMonth.year, _focusedMonth.month, 1).weekday % 7; // Sun=0..Sat=6
    final totalCells = ((firstWeekday + daysInMonth + 6) ~/ 7) * 7;

    Color cellBgFor(HistoryItem? item, bool selected) {
      if (selected) return accent;
      if (item == null || item.kwh <= 0) return Colors.transparent;
      if (item.kwh >= 1.5) {
        return isDark ? const Color(0xFF451A1A) : const Color(0xFFFDE8E8);
      }
      if (item.kwh >= 0.5) {
        return isDark ? const Color(0xFF423515) : const Color(0xFFFEF7DC);
      }
      return isDark ? const Color(0xFF133829) : const Color(0xFFE6F7EE);
    }

    const weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

    return Column(
      children: [
        // Weekday header
        Row(
          children: weekdays
              .map(
                (d) => Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(d, style: TextStyle(fontSize: 11, color: textMuted)),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        // Calendar grid
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            childAspectRatio: 0.92,
          ),
          itemCount: totalCells,
          itemBuilder: (context, index) {
            final dayNum = index - firstWeekday + 1;
            if (dayNum < 1 || dayNum > daysInMonth) {
              return Container(
                decoration: BoxDecoration(
                  border: Border.all(color: border.withValues(alpha: 0.45), width: 0.5),
                ),
              );
            }

            final item = dayMap[dayNum];
            final isSelected = _selectedDay == dayNum;
            final bg = cellBgFor(item, isSelected);
            final fg = isSelected ? Colors.white : textPrimary;
            final subFg = isSelected ? Colors.white.withValues(alpha: 0.9) : textMuted;

            final subText = item == null
                ? ''
                : (_metricMode == _MetricMode.energy
                    ? '${item.kwh.toStringAsFixed(2)}k'
                    : (item.costIdr >= 1000
                        ? '${(item.costIdr / 1000).toStringAsFixed(1)}K'
                        : item.costIdr.toStringAsFixed(0)));

            return InkWell(
              onTap: () => setState(() => _selectedDay = dayNum),
              child: Container(
                decoration: BoxDecoration(
                  color: bg,
                  border: Border.all(color: border.withValues(alpha: 0.5), width: 0.5),
                ),
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$dayNum',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                    if (subText.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subText,
                        style: TextStyle(fontSize: 9, color: subFg),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),

        // Midea-style 3-tier color legend
        Row(
          children: [
            Expanded(
              child: Column(
                children: [
                  Container(height: 4, color: const Color(0xFF6EE7B7)),
                  const SizedBox(height: 4),
                  Text('<= 0.5 kWh', style: TextStyle(fontSize: 10, color: textMuted)),
                ],
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  Container(height: 4, color: const Color(0xFFFCD34D)),
                  const SizedBox(height: 4),
                  Text('0.5–1.5 kWh', style: TextStyle(fontSize: 10, color: textMuted)),
                ],
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  Container(height: 4, color: const Color(0xFFFCA5A5)),
                  const SizedBox(height: 4),
                  Text('>= 1.5 kWh', style: TextStyle(fontSize: 10, color: textMuted)),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBarChart({
    required List<HistoryItem> items,
    required Color accent,
    required Color border,
    required Color textMuted,
    required bool isDark,
  }) {
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Center(
          child: Text(
            'Belum ada data riwayat.\nBiarkan Windows Agent jalan minimal 1 menit ya.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: textMuted),
          ),
        ),
      );
    }

    double valOf(HistoryItem item) =>
        _metricMode == _MetricMode.cost ? item.costIdr : item.kwh;

    final maxVal = items.fold<double>(0.01, (m, i) => valOf(i) > m ? valOf(i) : m);

    String shortX(String period) {
      if (period.length >= 10) return period.substring(8, 10);
      if (period.length >= 7) return period.substring(5, 7);
      return period;
    }

    return SizedBox(
      height: 220,
      child: BarChart(
        BarChartData(
          maxY: maxVal * 1.25,
          barTouchData: BarTouchData(
            enabled: true,
            touchCallback: (event, response) {
              if (event.isInterestedForInteractions &&
                  response != null &&
                  response.spot != null) {
                setState(() => _selectedBarIndex = response.spot!.touchedBarGroupIndex);
              }
            },
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => const Color(0xFF1F2937),
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                final item = items[group.x];
                final valueLabel = _metricMode == _MetricMode.cost
                    ? _idrFormat.format(item.costIdr)
                    : '${item.kwh.toStringAsFixed(3)} kWh';
                return BarTooltipItem(
                  '${item.period}\n$valueLabel',
                  const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                );
              },
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(
              color: border.withValues(alpha: 0.7),
              strokeWidth: 1,
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 44,
                getTitlesWidget: (val, _) => Text(
                  _metricMode == _MetricMode.cost
                      ? val.toStringAsFixed(0)
                      : val.toStringAsFixed(2),
                  style: TextStyle(color: textMuted, fontSize: 10),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (val, _) {
                  final idx = val.toInt();
                  if (idx < 0 || idx >= items.length) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      shortX(items[idx].period),
                      style: TextStyle(
                        color: idx == _selectedBarIndex ? accent : textMuted,
                        fontWeight: idx == _selectedBarIndex ? FontWeight.bold : FontWeight.normal,
                        fontSize: 10,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (int i = 0; i < items.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: valOf(items[i]),
                    width: items.length > 14 ? 7 : 16,
                    color: i == _selectedBarIndex
                        ? accent
                        : accent.withValues(alpha: isDark ? 0.45 : 0.35),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _TopPillButton extends StatelessWidget {
  final String label;
  final bool selected;
  final Color surface;
  final Color textPrimary;
  final Color textMuted;
  final VoidCallback onTap;

  const _TopPillButton({
    required this.label,
    required this.selected,
    required this.surface,
    required this.textPrimary,
    required this.textMuted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? surface : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? textPrimary : textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _PeriodTab extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final Color textMuted;
  final VoidCallback onTap;

  const _PeriodTab({
    required this.label,
    required this.selected,
    required this.accent,
    required this.textMuted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? accent : textMuted,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            width: 22,
            height: 2.5,
            decoration: BoxDecoration(
              color: selected ? accent : Colors.transparent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool selected;
  final Color accent;
  final Color textPrimary;
  final Color textMuted;
  final VoidCallback onTap;

  const _DeviceOptionTile({
    required this.icon,
    required this.title,
    required this.selected,
    required this.accent,
    required this.textPrimary,
    required this.textMuted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      tileColor: selected ? accent.withValues(alpha: 0.12) : Colors.transparent,
      leading: Icon(icon, size: 20, color: selected ? accent : textMuted),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? accent : textPrimary,
        ),
      ),
      trailing: selected ? Icon(Icons.check_rounded, size: 20, color: accent) : null,
      onTap: onTap,
    );
  }
}
