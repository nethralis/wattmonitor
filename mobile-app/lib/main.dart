import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'models/telemetry_models.dart';
import 'screens/connection_guide_sheet.dart';
import 'screens/dashboard_screen.dart';
import 'screens/history_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/qr_scanner_screen.dart';
import 'screens/settings_screen.dart';
import 'services/watt_api_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WattMonitorApp());
}

class WattMonitorApp extends StatefulWidget {
  const WattMonitorApp({super.key});

  @override
  State<WattMonitorApp> createState() => _WattMonitorAppState();
}

class _WattMonitorAppState extends State<WattMonitorApp> {
  static const _prefThemeKey = 'watt_theme_mode';
  ThemeMode _themeMode = ThemeMode.dark;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefThemeKey) ?? 'dark';
    if (!mounted) return;
    setState(() {
      _themeMode = switch (saved) {
        'light' => ThemeMode.light,
        'system' => ThemeMode.system,
        _ => ThemeMode.dark,
      };
    });
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    setState(() => _themeMode = mode);
    final prefs = await SharedPreferences.getInstance();
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      ThemeMode.dark => 'dark',
    };
    await prefs.setString(_prefThemeKey, value);
  }

  ThemeData _buildLightTheme() {
    const bg = Color(0xFFF5F6F8);
    const surface = Color(0xFFFFFFFF);
    const border = Color(0xFFE5E7EB);
    const accent = Color(0xFF1D8FE1);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.light(
        primary: accent,
        secondary: Color(0xFF64748B),
        surface: surface,
        outline: border,
      ),
      dividerColor: border,
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        foregroundColor: Color(0xFF111827),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border),
        ),
      ),
    );
  }

  ThemeData _buildDarkTheme() {
    const bg = Color(0xFF0A0B0E);
    const surface = Color(0xFF14161B);
    const border = Color(0xFF23262F);
    const accent = Color(0xFF10B981);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        secondary: Color(0xFF94A3B8),
        surface: surface,
        outline: border,
      ),
      dividerColor: border,
      appBarTheme: const AppBarTheme(
        backgroundColor: bg,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WattMonitor',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: _buildLightTheme(),
      darkTheme: _buildDarkTheme(),
      home: HomeShell(
        themeMode: _themeMode,
        onThemeModeChanged: _setThemeMode,
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  const HomeShell({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _api = WattApiService();
  int _tabIndex = 0;
  bool _prefsLoaded = false;
  bool _showOnboarding = false;

  LiveSnapshot? _snapshot;
  final Map<String, LiveSnapshot> _liveCache = {};
  final Map<String, bool> _cloudModeCache = {};
  bool _isConnected = false;
  bool _isRefreshing = false;
  bool _isCloudMode = false;
  String? _hostName;
  String? _errorMessage;
  WebSocketChannel? _channel;
  StreamSubscription? _wsSub;
  Timer? _reconnectTimer;
  Timer? _cloudPollTimer;

  @override
  void initState() {
    super.initState();
    _initAndConnect();
  }

  Future<void> _initAndConnect() async {
    await _api.loadConnectionPrefs();
    final prefs = await SharedPreferences.getInstance();
    final skipped = prefs.getBool('watt_onboarding_skipped') ?? false;
    final needsOnboarding = !_api.hasCloudPairing && _api.devices.isEmpty && !skipped;

    if (mounted) {
      setState(() {
        _prefsLoaded = true;
        _showOnboarding = needsOnboarding;
        if (_api.savedHostName.isNotEmpty) {
          _hostName = _api.savedHostName;
        }
      });
    }

    if (!needsOnboarding && _api.devices.isNotEmpty) {
      _connectLive();
    }
  }

  Future<void> _completeOnboarding({required bool skipped}) async {
    if (skipped) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('watt_onboarding_skipped', true);
    }
    if (!mounted) return;
    setState(() {
      _showOnboarding = false;
      if (_api.savedHostName.isNotEmpty) {
        _hostName = _api.savedHostName;
      }
    });
    if (_api.devices.isNotEmpty) {
      _connectLive();
    }
  }

  Future<void> _fetchHostName() async {
    try {
      final health = await _api.checkHealth();
      final name = health['host']?.toString();
      if (mounted && name != null && name.isNotEmpty) {
        setState(() => _hostName = name);
      }
    } catch (_) {}
  }

  /// Connects cleanly without blanking existing UI numbers:
  /// 1. Fast 1.5s LAN check -> if reachable, open LAN WebSocket.
  /// 2. If LAN is unreachable (e.g. 4G/5G mobile data) and Cloud paired -> immediately poll Cloud!
  Future<void> _connectLive({bool silent = false}) async {
    _reconnectTimer?.cancel();
    _cloudPollTimer?.cancel();
    _wsSub?.cancel();
    _channel?.sink.close();

    final targetDeviceId = _api.activeDeviceId;

    if (mounted) {
      setState(() {
        _isRefreshing = !silent;
        if (_snapshot == null) {
          _errorMessage = 'Menghubungkan ke ${_hostName ?? _api.hostIp}...';
        }
      });
    }

    final lanOk = await _api.isLanReachable();
    if (!mounted || _api.activeDeviceId != targetDeviceId) return;

    if (lanOk) {
      _fetchHostName();
      try {
        final ch = _api.connectLiveStream();
        _channel = ch;
        _wsSub = ch.stream.listen(
          (event) {
            try {
              final data = jsonDecode(event.toString()) as Map<String, dynamic>;
              final snap = LiveSnapshot.fromJson(data);
              if (!mounted || _api.activeDeviceId != targetDeviceId) return;
              if (targetDeviceId != null) {
                _liveCache[targetDeviceId] = snap;
                _cloudModeCache[targetDeviceId] = false;
              }
              setState(() {
                _snapshot = snap;
                _isConnected = true;
                _isRefreshing = false;
                _isCloudMode = false;
                _errorMessage = null;
              });
            } catch (_) {}
          },
          onError: (_) {
            if (mounted && _api.activeDeviceId == targetDeviceId) {
              setState(() {
                _isConnected = false;
                _isRefreshing = false;
                _errorMessage = 'Koneksi LAN terputus. Tap refresh untuk pindah ke Cloud.';
              });
            }
          },
          onDone: () {
            if (mounted && _api.activeDeviceId == targetDeviceId) {
              setState(() {
                _isConnected = false;
                _isRefreshing = false;
              });
            }
          },
        );
      } catch (_) {
        if (mounted) setState(() => _isRefreshing = false);
      }
    } else if (_api.hasCloudPairing) {
      await _pollCloudOnce();
      _cloudPollTimer?.cancel();
      _cloudPollTimer = Timer.periodic(const Duration(seconds: 5), (_) => _pollCloudOnce());
    } else {
      setState(() {
        _isConnected = false;
        _isRefreshing = false;
        _isCloudMode = false;
        _errorMessage = 'Laptop tidak terjangkau. Pastikan 1 Wi-Fi atau scan QR Cloud.';
      });
    }
  }

  Future<void> _pollCloudOnce() async {
    final targetDeviceId = _api.activeDeviceId;
    try {
      final snap = await _api.getCloudLive();
      if (!mounted || _api.activeDeviceId != targetDeviceId) return;
      if (targetDeviceId != null) {
        _liveCache[targetDeviceId] = snap;
        _cloudModeCache[targetDeviceId] = true;
      }
      setState(() {
        _snapshot = snap;
        _isConnected = true;
        _isRefreshing = false;
        _isCloudMode = true;
        _errorMessage = null;
      });
    } catch (_) {
      if (!mounted || _api.activeDeviceId != targetDeviceId) return;
      setState(() {
        _isConnected = false;
        _isRefreshing = false;
        _isCloudMode = true;
        _errorMessage = 'Menunggu laptop online di Cloud...';
      });
    }
  }

  Future<void> _addDeviceViaQr() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );
    if (raw == null || !mounted) return;
    try {
      final host = await _api.applyQrPayload(raw);
      if (!mounted) return;
      setState(() {
        _hostName = host;
        _snapshot = null;
      });
      _fetchHostName();
      _connectLive();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Device "$host" berhasil ditambahkan!')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('QR tidak valid: $e')),
        );
      }
    }
  }

  Future<void> _selectDevice(String id) async {
    if (id == _api.activeDeviceId) return;
    await _api.selectDevice(id);
    if (!mounted) return;
    final cachedSnap = _liveCache[id];
    final cachedCloud = _cloudModeCache[id] ?? false;
    setState(() {
      _hostName = _api.savedHostName.isNotEmpty ? _api.savedHostName : null;
      _snapshot = cachedSnap;
      _isConnected = cachedSnap != null;
      _isCloudMode = cachedCloud;
      _errorMessage = null;
    });
    _connectLive(silent: cachedSnap != null);
  }

  Future<void> _renameDevice(PairedDevice dev) async {
    final ctrl = TextEditingController(text: dev.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ganti Nama Device'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nama Laptop'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Batal')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName == null || newName.isEmpty || !mounted) return;
    await _api.renameDevice(dev.id, newName);
    if (mounted) {
      setState(() => _hostName = _api.savedHostName);
    }
  }

  Future<void> _deleteDevice(PairedDevice dev) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Device?'),
        content: Text('Device "${dev.name}" akan dihapus dari HP ini. Kamu bisa scan QR lagi kapan saja.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    await _api.removeDevice(dev.id);
    _reconnectTimer?.cancel();
    _cloudPollTimer?.cancel();
    _wsSub?.cancel();
    _channel?.sink.close();

    if (!mounted) return;
    setState(() {
      _snapshot = null;
      _isConnected = false;
      _hostName = _api.savedHostName.isNotEmpty ? _api.savedHostName : null;
    });

    if (_api.devices.isNotEmpty) {
      _fetchHostName();
      _connectLive();
    }
  }

  Future<void> _resetSession() async {
    try {
      final snap = await _api.resetSession();
      if (mounted) {
        setState(() => _snapshot = snap);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Penghitung sesi di-reset!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal reset sesi: $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _cloudPollTimer?.cancel();
    _wsSub?.cancel();
    _channel?.sink.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_prefsLoaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    if (_showOnboarding) {
      return OnboardingScreen(
        api: _api,
        onPaired: () => _completeOnboarding(skipped: false),
        onSkip: () => _completeOnboarding(skipped: true),
      );
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final titles = ['WattMonitor', 'Energy Monitor', 'Pengaturan'];
    final accent = theme.colorScheme.primary;
    final baseName = _hostName ?? _api.hostIp;
    final hostLabel = _isConnected ? '$baseName  ·  ${_isCloudMode ? "Cloud" : "LAN"}' : baseName;

    return Scaffold(
      extendBody: false,
      appBar: AppBar(
        title: Text(
          titles[_tabIndex],
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 18,
            letterSpacing: -0.3,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Tambah Device (Scan QR)',
            icon: const Icon(Icons.add_circle_outline, size: 22),
            onPressed: _addDeviceViaQr,
          ),
          IconButton(
            tooltip: 'Panduan Koneksi',
            icon: const Icon(Icons.help_outline, size: 20),
            onPressed: () => showConnectionGuideSheet(context),
          ),
          IconButton(
            tooltip: isDark ? 'Mode Terang' : 'Mode Gelap',
            icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 20),
            onPressed: () {
              widget.onThemeModeChanged(isDark ? ThemeMode.light : ThemeMode.dark);
            },
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          DashboardScreen(
            devices: _api.devices,
            activeDeviceId: _api.activeDeviceId,
            snapshot: _snapshot,
            isConnected: _isConnected,
            isRefreshing: _isRefreshing,
            isCloudMode: _isCloudMode,
            hostLabel: hostLabel,
            errorMessage: _errorMessage,
            onReconnect: _connectLive,
            onResetSession: _resetSession,
            onAddDevice: _addDeviceViaQr,
            onSelectDevice: _selectDevice,
            onRenameDevice: _renameDevice,
            onDeleteDevice: _deleteDevice,
          ),
          HistoryScreen(
            key: ValueKey('hist_${_api.devices.length}_${_api.activeDeviceId ?? "none"}'),
            api: _api,
          ),
          SettingsScreen(
            key: ValueKey('settings_${_api.activeDeviceId ?? "none"}'),
            api: _api,
            themeMode: widget.themeMode,
            onThemeModeChanged: widget.onThemeModeChanged,
            onConnectionChanged: () {
              setState(() {
                _hostName = _api.savedHostName.isNotEmpty ? _api.savedHostName : null;
              });
              _connectLive();
            },
          ),
        ],
      ),
      bottomNavigationBar: _FloatingPillNavBar(
        selectedIndex: _tabIndex,
        onSelected: (i) => setState(() => _tabIndex = i),
        accent: accent,
      ),
    );
  }
}

class _FloatingPillNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Color accent;

  const _FloatingPillNavBar({
    required this.selectedIndex,
    required this.onSelected,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final items = const [
      (Icons.bolt_outlined, Icons.bolt_rounded, 'Live'),
      (Icons.bar_chart_outlined, Icons.bar_chart_rounded, 'Monitor'),
      (Icons.tune_outlined, Icons.tune_rounded, 'Pengaturan'),
    ];

    final alignment = switch (selectedIndex) {
      0 => Alignment.centerLeft,
      1 => Alignment.center,
      _ => Alignment.centerRight,
    };

    return Container(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
          child: Container(
            height: 60,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: theme.dividerColor, width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final pillWidth = constraints.maxWidth / items.length;
                return Stack(
                  children: [
                    // Sliding pill indicator that smoothly glides between tabs
                    AnimatedAlign(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      alignment: alignment,
                      child: Container(
                        width: pillWidth,
                        height: double.infinity,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: isDark ? 0.18 : 0.14),
                          borderRadius: BorderRadius.circular(25),
                          border: Border.all(
                            color: accent.withValues(alpha: isDark ? 0.35 : 0.25),
                            width: 1,
                          ),
                        ),
                      ),
                    ),
                    // Tab buttons on top of the sliding pill
                    Row(
                      children: [
                        for (int i = 0; i < items.length; i++)
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onSelected(i),
                              child: Center(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      selectedIndex == i ? items[i].$2 : items[i].$1,
                                      size: 20,
                                      color: selectedIndex == i
                                          ? accent
                                          : (isDark ? const Color(0xFF8B92A5) : const Color(0xFF6B7280)),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      items[i].$3,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: selectedIndex == i ? FontWeight.w600 : FontWeight.w500,
                                        color: selectedIndex == i
                                            ? accent
                                            : (isDark ? const Color(0xFF8B92A5) : const Color(0xFF6B7280)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
