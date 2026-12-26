import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/telemetry_models.dart';

class WattApiService {
  static const _prefHostKey = 'watt_host_ip';
  static const _prefPortKey = 'watt_host_port';
  static const _prefPinKey = 'watt_api_pin';
  static const _prefDeviceIdKey = 'watt_device_id';
  static const _prefDeviceSecretKey = 'watt_device_secret';
  static const _prefHostNameKey = 'watt_host_name';
  static const _prefDevicesListKey = 'watt_paired_devices';
  static const _prefActiveDeviceKey = 'watt_active_device_id';

  static const int discoveryPort = 58421;
  static const String supabaseUrl = 'https://srcjurvxgxkeuaeyhlqe.supabase.co';
  static const String supabasePublishableKey = 'sb_publishable_q5-c1rT90DxOvnJ7zg5ptA_LacRSnlh';

  String hostIp = '192.168.100.155';
  int port = 58420;
  String apiPin = '';
  String deviceId = '';
  String deviceSecret = '';
  String savedHostName = '';

  List<PairedDevice> devices = [];
  String? activeDeviceId;

  bool get hasCloudPairing => deviceId.isNotEmpty && deviceSecret.length >= 16;

  PairedDevice? get activeDevice {
    if (devices.isEmpty) return null;
    return devices.firstWhere(
      (d) => d.id == activeDeviceId,
      orElse: () => devices.first,
    );
  }

  Future<void> loadConnectionPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    hostIp = prefs.getString(_prefHostKey) ?? hostIp;
    port = prefs.getInt(_prefPortKey) ?? port;
    apiPin = prefs.getString(_prefPinKey) ?? '';
    deviceId = prefs.getString(_prefDeviceIdKey) ?? '';
    deviceSecret = prefs.getString(_prefDeviceSecretKey) ?? '';
    savedHostName = prefs.getString(_prefHostNameKey) ?? '';

    final rawList = prefs.getString(_prefDevicesListKey);
    if (rawList != null && rawList.isNotEmpty) {
      try {
        final decoded = (jsonDecode(rawList) as List<dynamic>)
            .map((e) => PairedDevice.fromJson(e as Map<String, dynamic>))
            .toList();
        devices = decoded;
      } catch (_) {
        devices = [];
      }
    }

    // Migrate legacy single device into multi-device list if needed
    if (devices.isEmpty && (deviceId.isNotEmpty || savedHostName.isNotEmpty)) {
      final migrated = PairedDevice(
        id: deviceId.isNotEmpty ? deviceId : '$hostIp:$port',
        name: savedHostName.isNotEmpty ? savedHostName : hostIp,
        hostIp: hostIp,
        port: port,
        apiPin: apiPin,
        deviceId: deviceId,
        deviceSecret: deviceSecret,
      );
      devices = [migrated];
      activeDeviceId = migrated.id;
      await _persistDevices(prefs);
    } else {
      activeDeviceId = prefs.getString(_prefActiveDeviceKey);
      _syncActiveFieldsFromList();
    }
  }

  void _syncActiveFieldsFromList() {
    final active = activeDevice;
    if (active == null) {
      deviceId = '';
      deviceSecret = '';
      savedHostName = '';
      return;
    }
    activeDeviceId = active.id;
    hostIp = active.hostIp;
    port = active.port;
    apiPin = active.apiPin;
    deviceId = active.deviceId;
    deviceSecret = active.deviceSecret;
    savedHostName = active.name;
  }

  Future<void> _persistDevices([SharedPreferences? existingPrefs]) async {
    final prefs = existingPrefs ?? await SharedPreferences.getInstance();
    await prefs.setString(
      _prefDevicesListKey,
      jsonEncode(devices.map((d) => d.toJson()).toList()),
    );
    if (activeDeviceId != null) {
      await prefs.setString(_prefActiveDeviceKey, activeDeviceId!);
    } else {
      await prefs.remove(_prefActiveDeviceKey);
    }
    await prefs.setString(_prefHostKey, hostIp);
    await prefs.setInt(_prefPortKey, port);
    await prefs.setString(_prefPinKey, apiPin);
    await prefs.setString(_prefDeviceIdKey, deviceId);
    await prefs.setString(_prefDeviceSecretKey, deviceSecret);
    await prefs.setString(_prefHostNameKey, savedHostName);
  }

  Future<void> addOrUpdateDevice(PairedDevice device) async {
    final idx = devices.indexWhere((d) =>
        d.id == device.id ||
        (device.deviceId.isNotEmpty && d.deviceId == device.deviceId));
    if (idx >= 0) {
      devices[idx] = device;
    } else {
      devices.add(device);
    }
    activeDeviceId = device.id;
    _syncActiveFieldsFromList();
    await _persistDevices();
  }

  Future<void> selectDevice(String id) async {
    if (devices.any((d) => d.id == id)) {
      activeDeviceId = id;
      _syncActiveFieldsFromList();
      await _persistDevices();
    }
  }

  Future<void> renameDevice(String id, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final idx = devices.indexWhere((d) => d.id == id);
    if (idx >= 0) {
      devices[idx] = devices[idx].copyWith(name: trimmed);
      _syncActiveFieldsFromList();
      await _persistDevices();
    }
  }

  Future<void> removeDevice(String id) async {
    devices.removeWhere((d) => d.id == id);
    if (activeDeviceId == id) {
      activeDeviceId = devices.isNotEmpty ? devices.first.id : null;
    }
    _syncActiveFieldsFromList();
    await _persistDevices();
  }

  Future<void> saveConnectionPrefs({
    required String ip,
    required int portNumber,
    required String pin,
    String? newDeviceId,
    String? newDeviceSecret,
    String? newHostName,
  }) async {
    final cleanIp = ip.trim();
    final cleanPin = pin.trim();
    final cleanId = (newDeviceId ?? deviceId).trim();
    final cleanSecret = (newDeviceSecret ?? deviceSecret).trim();
    final cleanName = (newHostName ?? (savedHostName.isNotEmpty ? savedHostName : cleanIp)).trim();

    final dev = PairedDevice(
      id: cleanId.isNotEmpty ? cleanId : '$cleanIp:$portNumber',
      name: cleanName.isNotEmpty ? cleanName : cleanIp,
      hostIp: cleanIp,
      port: portNumber,
      apiPin: cleanPin,
      deviceId: cleanId,
      deviceSecret: cleanSecret,
    );
    await addOrUpdateDevice(dev);
  }

  /// Parses QR payload from Desktop QrPairingForm and saves both LAN + Cloud credentials.
  Future<String> applyQrPayload(String rawText) async {
    final data = jsonDecode(rawText.trim()) as Map<String, dynamic>;
    final id = data['deviceId']?.toString() ?? '';
    final secret = data['secret']?.toString() ?? '';
    final host = data['host']?.toString() ?? '';
    final ip = data['ip']?.toString() ?? hostIp;
    final p = (data['port'] as num?)?.toInt() ?? 58420;
    final pin = data['pin']?.toString() ?? '';

    if (id.isEmpty || secret.length < 16) {
      throw const FormatException('QR Code WattMonitor tidak valid.');
    }

    await saveConnectionPrefs(
      ip: ip,
      portNumber: p,
      pin: pin,
      newDeviceId: id,
      newDeviceSecret: secret,
      newHostName: host,
    );
    return host.isNotEmpty ? host : ip;
  }

  Map<String, String> get _lanHeaders => {
        'Content-Type': 'application/json',
        if (apiPin.isNotEmpty) 'X-Api-Pin': apiPin,
      };

  Map<String, String> get _cloudHeaders => {
        'Content-Type': 'application/json',
        'apikey': supabasePublishableKey,
        'x-device-secret': deviceSecret,
      };

  Uri _lanUri(String path, [Map<String, String>? query]) =>
      Uri(scheme: 'http', host: hostIp, port: port, path: path, queryParameters: query);

  Future<Map<String, dynamic>> checkHealth({String? overrideIp, int? overridePort}) async {
    final uri = Uri(
      scheme: 'http',
      host: (overrideIp ?? hostIp).trim(),
      port: overridePort ?? port,
      path: '/api/v1/health',
    );
    final res = await http.get(uri).timeout(const Duration(milliseconds: 1500));
    if (res.statusCode != 200) {
      throw Exception('HTTP ${res.statusCode}');
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  /// Fast 1.5s probe so 4G/5G mobile data never hangs 60s on an unreachable LAN IP.
  Future<bool> isLanReachable() async {
    try {
      await checkHealth();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<LiveSnapshot> getLive() async {
    try {
      final res = await http
          .get(_lanUri('/api/v1/live'), headers: _lanHeaders)
          .timeout(const Duration(seconds: 2));
      if (res.statusCode == 200) {
        return LiveSnapshot.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
      }
    } catch (_) {}

    if (hasCloudPairing) {
      return getCloudLive();
    }
    throw Exception('Laptop tidak terjangkau di LAN dan belum pairing Cloud.');
  }

  Future<LiveSnapshot> getCloudLive() async {
    if (!hasCloudPairing) throw Exception('Belum pairing QR Cloud.');
    final uri = Uri.parse(
      '$supabaseUrl/rest/v1/devices?device_id=eq.$deviceId&select=host_name,live_snapshot,last_seen_at',
    );
    final res = await http.get(uri, headers: _cloudHeaders).timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) throw Exception('Cloud HTTP ${res.statusCode}');

    final rows = jsonDecode(res.body) as List<dynamic>;
    if (rows.isEmpty) throw Exception('Data laptop belum tersinkron ke Cloud.');
    final row = rows.first as Map<String, dynamic>;
    final snapMap = row['live_snapshot'] as Map<String, dynamic>?;
    if (snapMap == null) throw Exception('Live snapshot kosong.');
    final snap = LiveSnapshot.fromJson(snapMap);

    final lastSeenRaw = row['last_seen_at']?.toString();
    final lastSeen = lastSeenRaw != null ? DateTime.tryParse(lastSeenRaw)?.toLocal() : null;
    if (lastSeen != null && DateTime.now().difference(lastSeen).inSeconds > 45) {
      return snap.copyAsOffline(lastSeen);
    }
    return snap;
  }

  Future<HistoryResponse> getHistory(String range) async {
    final active = activeDevice;
    if (active != null) {
      return getHistoryForDevice(active, range);
    }
    try {
      final res = await http
          .get(_lanUri('/api/v1/history', {'range': range}), headers: _lanHeaders)
          .timeout(const Duration(milliseconds: 1500));
      if (res.statusCode == 200) {
        return HistoryResponse.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
      }
    } catch (_) {}

    if (hasCloudPairing) {
      return getCloudHistoryFor(deviceId, deviceSecret, range);
    }
    throw Exception('Tidak bisa mengambil riwayat dari LAN maupun Cloud.');
  }

  Future<HistoryResponse> getHistoryForDevice(PairedDevice dev, String range) async {
    try {
      final uri = Uri(
        scheme: 'http',
        host: dev.hostIp,
        port: dev.port,
        path: '/api/v1/history',
        queryParameters: {'range': range},
      );
      final headers = {
        'Content-Type': 'application/json',
        if (dev.apiPin.isNotEmpty) 'X-Api-Pin': dev.apiPin,
      };
      final res = await http.get(uri, headers: headers).timeout(const Duration(milliseconds: 1500));
      if (res.statusCode == 200) {
        return HistoryResponse.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
      }
    } catch (_) {}

    if (dev.hasCloud) {
      return getCloudHistoryFor(dev.deviceId, dev.deviceSecret, range);
    }
    throw Exception('Device ${dev.name} tidak terjangkau.');
  }

  /// Fetches history for every paired device in parallel and merges/sums them by period.
  Future<HistoryResponse> getCombinedHistory(String range) async {
    if (devices.isEmpty) {
      return HistoryResponse(range: range, tariffPerKwhIdr: 1444.70, items: const []);
    }

    final futures = devices.map((d) async {
      try {
        return await getHistoryForDevice(d, range);
      } catch (_) {
        return null;
      }
    });

    final results = (await Future.wait(futures)).whereType<HistoryResponse>().toList();
    if (results.isEmpty) {
      throw Exception('Gagal mengambil riwayat dari semua device.');
    }

    final merged = <String, _MergedBucket>{};
    for (final res in results) {
      for (final item in res.items) {
        final b = merged.putIfAbsent(item.period, () => _MergedBucket());
        b.kwh += item.kwh;
        b.costIdr += item.costIdr;
        b.avgWatts += item.avgWatts;
        b.peakWatts += item.peakWatts;
        b.activeMinutes += item.activeMinutes;
      }
    }

    final sortedKeys = merged.keys.toList()..sort();
    final items = sortedKeys.map((k) {
      final b = merged[k]!;
      return HistoryItem(
        period: k,
        kwh: b.kwh,
        costIdr: b.costIdr,
        avgWatts: b.avgWatts,
        peakWatts: b.peakWatts,
        activeMinutes: b.activeMinutes,
      );
    }).toList();

    return HistoryResponse(
      range: range,
      tariffPerKwhIdr: results.first.tariffPerKwhIdr,
      items: items,
    );
  }

  Future<HistoryResponse> getCloudHistoryFor(String devId, String devSecret, String range) async {
    final uri = Uri.parse(
      '$supabaseUrl/rest/v1/daily_usage?device_id=eq.$devId&order=date_key.asc',
    );
    final headers = {
      'Content-Type': 'application/json',
      'apikey': supabasePublishableKey,
      'x-device-secret': devSecret,
    };
    final res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) throw Exception('Cloud HTTP ${res.statusCode}');

    final rows = (jsonDecode(res.body) as List<dynamic>).cast<Map<String, dynamic>>();
    final items = rows
        .map(
          (r) => HistoryItem(
            period: r['date_key']?.toString() ?? '',
            kwh: (r['kwh'] as num?)?.toDouble() ?? 0.0,
            costIdr: (r['cost_idr'] as num?)?.toDouble() ?? 0.0,
            avgWatts: (r['avg_watts'] as num?)?.toDouble() ?? 0.0,
            peakWatts: (r['peak_watts'] as num?)?.toDouble() ?? 0.0,
            activeMinutes: (r['active_minutes'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();

    if (range == '12m') {
      final byMonth = <String, List<HistoryItem>>{};
      for (final item in items) {
        final key = item.period.length >= 7 ? item.period.substring(0, 7) : item.period;
        byMonth.putIfAbsent(key, () => []).add(item);
      }
      final monthly = byMonth.entries.map((e) {
        final list = e.value;
        final kwh = list.fold<double>(0, (s, i) => s + i.kwh);
        final cost = list.fold<double>(0, (s, i) => s + i.costIdr);
        final mins = list.fold<int>(0, (s, i) => s + i.activeMinutes);
        final peak = list.fold<double>(0, (m, i) => i.peakWatts > m ? i.peakWatts : m);
        final avg = list.isEmpty ? 0.0 : list.fold<double>(0, (s, i) => s + i.avgWatts) / list.length;
        return HistoryItem(
          period: e.key,
          kwh: kwh,
          costIdr: cost,
          avgWatts: avg,
          peakWatts: peak,
          activeMinutes: mins,
        );
      }).toList();
      return HistoryResponse(range: '12m', tariffPerKwhIdr: 1444.70, items: monthly);
    }

    final limit = range == '7d' ? 7 : 30;
    final trimmed = items.length > limit ? items.sublist(items.length - limit) : items;
    return HistoryResponse(range: range, tariffPerKwhIdr: 1444.70, items: trimmed);
  }

  Future<CalibrationSettings> getSettings() async {
    try {
      final res = await http
          .get(_lanUri('/api/v1/settings'), headers: _lanHeaders)
          .timeout(const Duration(seconds: 2));
      if (res.statusCode == 200) {
        return CalibrationSettings.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
      }
    } catch (_) {}

    if (hasCloudPairing) {
      final uri = Uri.parse(
        '$supabaseUrl/rest/v1/devices?device_id=eq.$deviceId&select=tariff_per_kwh_idr,base_system_watts,screen_watts,adapter_efficiency,gaming_threshold_watts',
      );
      final res = await http.get(uri, headers: _cloudHeaders).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final rows = jsonDecode(res.body) as List<dynamic>;
        if (rows.isNotEmpty) {
          final r = rows.first as Map<String, dynamic>;
          return CalibrationSettings(
            tariffPerKwhIdr: (r['tariff_per_kwh_idr'] as num?)?.toDouble() ?? 1444.70,
            baseSystemWatts: (r['base_system_watts'] as num?)?.toDouble() ?? 10.0,
            screenWatts: (r['screen_watts'] as num?)?.toDouble() ?? 5.0,
            adapterEfficiency: (r['adapter_efficiency'] as num?)?.toDouble() ?? 0.87,
            gamingThresholdWatts: (r['gaming_threshold_watts'] as num?)?.toDouble() ?? 55.0,
            apiPin: apiPin,
          );
        }
      }
    }
    throw Exception('Gagal mengambil settings.');
  }

  Future<CalibrationSettings> updateSettings(CalibrationSettings settings) async {
    bool lanUpdated = false;
    CalibrationSettings result = settings;
    try {
      final res = await http
          .put(_lanUri('/api/v1/settings'), headers: _lanHeaders, body: jsonEncode(settings.toJson()))
          .timeout(const Duration(seconds: 2));
      if (res.statusCode == 200) {
        result = CalibrationSettings.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
        lanUpdated = true;
      }
    } catch (_) {}

    bool cloudUpdated = false;
    if (hasCloudPairing) {
      try {
        final uri = Uri.parse('$supabaseUrl/rest/v1/devices?device_id=eq.$deviceId');
        final payload = {
          'tariff_per_kwh_idr': settings.tariffPerKwhIdr,
          'base_system_watts': settings.baseSystemWatts,
          'screen_watts': settings.screenWatts,
          'adapter_efficiency': settings.adapterEfficiency,
          'gaming_threshold_watts': settings.gamingThresholdWatts,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        };
        final res = await http
            .patch(uri, headers: _cloudHeaders, body: jsonEncode(payload))
            .timeout(const Duration(seconds: 5));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          cloudUpdated = true;
        }
      } catch (_) {}
    }

    if (!lanUpdated && !cloudUpdated) {
      throw Exception('Gagal menyimpan ke LAN maupun Cloud.');
    }
    return result;
  }

  Future<LiveSnapshot> resetSession() async {
    final res = await http
        .post(_lanUri('/api/v1/session/reset'), headers: _lanHeaders)
        .timeout(const Duration(seconds: 4));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    return LiveSnapshot.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  WebSocketChannel connectLiveStream() {
    final wsUri = Uri(
      scheme: 'ws',
      host: hostIp,
      port: port,
      path: '/ws/live',
      queryParameters: apiPin.isNotEmpty ? {'pin': apiPin} : null,
    );
    return WebSocketChannel.connect(wsUri);
  }

  /// Sends UDP broadcast on local Wi-Fi to auto-discover Windows WattMonitor Agent.
  Future<List<DiscoveredHost>> discoverLanHosts({Duration timeout = const Duration(seconds: 3)}) async {
    final found = <String, DiscoveredHost>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      final completer = Completer<void>();
      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final datagram = socket!.receive();
          if (datagram == null) return;
          try {
            final text = utf8.decode(datagram.data);
            final data = jsonDecode(text) as Map<String, dynamic>;
            if (data['service'] == 'wattmonitor') {
              final ip = datagram.address.address;
              found[ip] = DiscoveredHost(
                ip: ip,
                hostName: data['host']?.toString() ?? ip,
                port: (data['port'] as num?)?.toInt() ?? 58420,
              );
            }
          } catch (_) {}
        }
      });

      final payload = utf8.encode('DISCOVER_WATTMONITOR');
      socket.send(payload, InternetAddress('255.255.255.255'), discoveryPort);
      Timer(const Duration(milliseconds: 700), () {
        try {
          socket?.send(payload, InternetAddress('255.255.255.255'), discoveryPort);
        } catch (_) {}
      });

      Timer(timeout, () {
        if (!completer.isCompleted) completer.complete();
      });

      await completer.future;
      await sub.cancel();
    } catch (_) {
    } finally {
      socket?.close();
    }
    return found.values.toList();
  }
}

class _MergedBucket {
  double kwh = 0;
  double costIdr = 0;
  double avgWatts = 0;
  double peakWatts = 0;
  int activeMinutes = 0;
}
