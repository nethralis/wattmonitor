class LiveSnapshot {
  final DateTime timestamp;
  final String status;
  final double wallPowerWatts;
  final double cpuPackageWatts;
  final bool hasCpuPowerSensor;
  final double cpuTempC;
  final double gpuWatts;
  final bool hasGpuPowerSensor;
  final double gpuTempC;
  final double batteryChargeWatts;
  final double batteryDischargeWatts;
  final double batteryLevelPercent;
  final double batteryHealthPercent;
  final bool isOnAcPower;
  final bool isCharging;
  final bool isChargeLimited;
  final bool isOffline;
  final DateTime? lastSeenAt;
  final double sessionWh;
  final double todayKwh;
  final double todayCostIdr;
  final double monthKwh;
  final double monthCostIdr;
  final double tariffPerKwhIdr;
  final String deviceModel;
  final String cpuName;
  final String gpuName;
  final int ramGb;
  final String profileName;

  const LiveSnapshot({
    required this.timestamp,
    required this.status,
    required this.wallPowerWatts,
    required this.cpuPackageWatts,
    required this.hasCpuPowerSensor,
    this.cpuTempC = 0.0,
    required this.gpuWatts,
    required this.hasGpuPowerSensor,
    this.gpuTempC = 0.0,
    required this.batteryChargeWatts,
    required this.batteryDischargeWatts,
    required this.batteryLevelPercent,
    this.batteryHealthPercent = 0.0,
    required this.isOnAcPower,
    required this.isCharging,
    this.isChargeLimited = false,
    this.isOffline = false,
    this.lastSeenAt,
    required this.sessionWh,
    required this.todayKwh,
    required this.todayCostIdr,
    required this.monthKwh,
    required this.monthCostIdr,
    required this.tariffPerKwhIdr,
    this.deviceModel = '',
    this.cpuName = '',
    this.gpuName = '',
    this.ramGb = 0,
    this.profileName = '',
  });

  LiveSnapshot copyAsOffline(DateTime lastSeen) {
    return LiveSnapshot(
      timestamp: timestamp,
      status: 'Offline',
      wallPowerWatts: 0.0,
      cpuPackageWatts: 0.0,
      hasCpuPowerSensor: hasCpuPowerSensor,
      cpuTempC: 0.0,
      gpuWatts: 0.0,
      hasGpuPowerSensor: hasGpuPowerSensor,
      gpuTempC: 0.0,
      batteryChargeWatts: 0.0,
      batteryDischargeWatts: 0.0,
      batteryLevelPercent: batteryLevelPercent,
      batteryHealthPercent: batteryHealthPercent,
      isOnAcPower: isOnAcPower,
      isCharging: false,
      isChargeLimited: isChargeLimited,
      isOffline: true,
      lastSeenAt: lastSeen,
      sessionWh: sessionWh,
      todayKwh: todayKwh,
      todayCostIdr: todayCostIdr,
      monthKwh: monthKwh,
      monthCostIdr: monthCostIdr,
      tariffPerKwhIdr: tariffPerKwhIdr,
      deviceModel: deviceModel,
      cpuName: cpuName,
      gpuName: gpuName,
      ramGb: ramGb,
      profileName: profileName,
    );
  }

  factory LiveSnapshot.fromJson(Map<String, dynamic> json) {
    double numVal(String key) => (json[key] as num?)?.toDouble() ?? 0.0;
    final battCharge = numVal('batteryChargeWatts');
    final isAc = json['isOnAcPower'] != false;
    return LiveSnapshot(
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ?? DateTime.now(),
      status: json['status']?.toString() ?? 'Idle',
      wallPowerWatts: numVal('wallPowerWatts'),
      cpuPackageWatts: numVal('cpuPackageWatts'),
      hasCpuPowerSensor: json['hasCpuPowerSensor'] == true,
      cpuTempC: numVal('cpuTempC'),
      gpuWatts: numVal('gpuWatts'),
      hasGpuPowerSensor: json['hasGpuPowerSensor'] == true,
      gpuTempC: numVal('gpuTempC'),
      batteryChargeWatts: battCharge,
      batteryDischargeWatts: numVal('batteryDischargeWatts'),
      batteryLevelPercent: numVal('batteryLevelPercent'),
      batteryHealthPercent: numVal('batteryHealthPercent'),
      isOnAcPower: isAc,
      isCharging: json['isCharging'] == true || (isAc && battCharge >= 1.5),
      isChargeLimited: json['isChargeLimited'] == true,
      sessionWh: numVal('sessionWh'),
      todayKwh: numVal('todayKwh'),
      todayCostIdr: numVal('todayCostIdr'),
      monthKwh: numVal('monthKwh'),
      monthCostIdr: numVal('monthCostIdr'),
      tariffPerKwhIdr: numVal('tariffPerKwhIdr'),
      deviceModel: json['deviceModel']?.toString() ?? '',
      cpuName: json['cpuName']?.toString() ?? '',
      gpuName: json['gpuName']?.toString() ?? '',
      ramGb: (json['ramGb'] as num?)?.toInt() ?? 0,
      profileName: json['profileName']?.toString() ?? '',
    );
  }
}

class HistoryItem {
  final String period;
  final double kwh;
  final double costIdr;
  final double avgWatts;
  final double peakWatts;
  final int activeMinutes;

  const HistoryItem({
    required this.period,
    required this.kwh,
    required this.costIdr,
    required this.avgWatts,
    required this.peakWatts,
    required this.activeMinutes,
  });

  factory HistoryItem.fromJson(Map<String, dynamic> json) {
    return HistoryItem(
      period: json['period']?.toString() ?? '',
      kwh: (json['kwh'] as num?)?.toDouble() ?? 0.0,
      costIdr: (json['costIdr'] as num?)?.toDouble() ?? 0.0,
      avgWatts: (json['avgWatts'] as num?)?.toDouble() ?? 0.0,
      peakWatts: (json['peakWatts'] as num?)?.toDouble() ?? 0.0,
      activeMinutes: (json['activeMinutes'] as num?)?.toInt() ?? 0,
    );
  }
}

class HistoryResponse {
  final String range;
  final double tariffPerKwhIdr;
  final List<HistoryItem> items;

  const HistoryResponse({
    required this.range,
    required this.tariffPerKwhIdr,
    required this.items,
  });

  factory HistoryResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>? ?? [])
        .map((e) => HistoryItem.fromJson(e as Map<String, dynamic>))
        .toList();
    return HistoryResponse(
      range: json['range']?.toString() ?? '7d',
      tariffPerKwhIdr: (json['tariffPerKwhIdr'] as num?)?.toDouble() ?? 1444.70,
      items: rawItems,
    );
  }
}

class CalibrationSettings {
  final double tariffPerKwhIdr;
  final double baseSystemWatts;
  final double screenWatts;
  final double adapterEfficiency;
  final double gamingThresholdWatts;
  final String apiPin;

  const CalibrationSettings({
    this.tariffPerKwhIdr = 1444.70,
    this.baseSystemWatts = 10.0,
    this.screenWatts = 5.0,
    this.adapterEfficiency = 0.87,
    this.gamingThresholdWatts = 55.0,
    this.apiPin = '',
  });

  factory CalibrationSettings.fromJson(Map<String, dynamic> json) {
    return CalibrationSettings(
      tariffPerKwhIdr: (json['tariffPerKwhIdr'] as num?)?.toDouble() ?? 1444.70,
      baseSystemWatts: (json['baseSystemWatts'] as num?)?.toDouble() ?? 10.0,
      screenWatts: (json['screenWatts'] as num?)?.toDouble() ?? 5.0,
      adapterEfficiency: (json['adapterEfficiency'] as num?)?.toDouble() ?? 0.87,
      gamingThresholdWatts: (json['gamingThresholdWatts'] as num?)?.toDouble() ?? 55.0,
      apiPin: json['apiPin']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'tariffPerKwhIdr': tariffPerKwhIdr,
        'baseSystemWatts': baseSystemWatts,
        'screenWatts': screenWatts,
        'adapterEfficiency': adapterEfficiency,
        'gamingThresholdWatts': gamingThresholdWatts,
        'apiPin': apiPin,
      };
}

class DiscoveredHost {
  final String ip;
  final String hostName;
  final int port;

  const DiscoveredHost({
    required this.ip,
    required this.hostName,
    required this.port,
  });
}

class PairedDevice {
  final String id;
  final String name;
  final String hostIp;
  final int port;
  final String apiPin;
  final String deviceId;
  final String deviceSecret;

  const PairedDevice({
    required this.id,
    required this.name,
    required this.hostIp,
    required this.port,
    this.apiPin = '',
    this.deviceId = '',
    this.deviceSecret = '',
  });

  bool get hasCloud => deviceId.isNotEmpty && deviceSecret.length >= 16;

  PairedDevice copyWith({
    String? name,
    String? hostIp,
    int? port,
    String? apiPin,
    String? deviceId,
    String? deviceSecret,
  }) {
    return PairedDevice(
      id: id,
      name: name ?? this.name,
      hostIp: hostIp ?? this.hostIp,
      port: port ?? this.port,
      apiPin: apiPin ?? this.apiPin,
      deviceId: deviceId ?? this.deviceId,
      deviceSecret: deviceSecret ?? this.deviceSecret,
    );
  }

  factory PairedDevice.fromJson(Map<String, dynamic> json) {
    return PairedDevice(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Laptop',
      hostIp: json['hostIp']?.toString() ?? '',
      port: (json['port'] as num?)?.toInt() ?? 58420,
      apiPin: json['apiPin']?.toString() ?? '',
      deviceId: json['deviceId']?.toString() ?? '',
      deviceSecret: json['deviceSecret']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'hostIp': hostIp,
        'port': port,
        'apiPin': apiPin,
        'deviceId': deviceId,
        'deviceSecret': deviceSecret,
      };
}
