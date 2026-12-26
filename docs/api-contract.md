# WattMonitor API Contract (Windows Agent <-> Flutter App)

Base URL (LAN): `http://<laptop-ip>:58420/api/v1`
Discovery: mDNS service `_wattmonitor._tcp.local`
Auth: Header `X-Api-Pin: <pin>` (configurable)

## 1. `GET /api/v1/live`
Returns real-time telemetry snapshot (polled or streamed via WebSocket `/ws/live`).

```json
{
  "timestamp": "2026-12-26T16:10:00+07:00",
  "status": "Gaming",
  "wallPowerWatts": 78.4,
  "cpuPackageWatts": 24.5,
  "gpuWatts": 32.1,
  "batteryChargeWatts": 0.0,
  "batteryLevelPercent": 58.0,
  "isOnAcPower": true,
  "sessionWh": 42.3,
  "todayKwh": 0.312,
  "todayCostIdr": 450.75,
  "monthKwh": 8.42,
  "monthCostIdr": 12164.37
}
```

## 2. `GET /api/v1/history?range=7d|30d|12m`
Returns daily or monthly aggregated usage & cost.

```json
{
  "range": "7d",
  "tariffPerKwhIdr": 1444.70,
  "items": [
    {
      "date": "2026-12-26",
      "kwh": 0.312,
      "costIdr": 450.75,
      "avgWatts": 48.2,
      "peakWatts": 96.5,
      "activeMinutes": 388
    }
  ]
}
```

## 3. `GET /api/v1/settings` & `PUT /api/v1/settings`
Reads or updates PLN tariff and power estimation calibration constants.

```json
{
  "tariffPerKwhIdr": 1444.70,
  "baseSystemWatts": 10.0,
  "screenWatts": 5.0,
  "adapterEfficiency": 0.87,
  "gamingThresholdWatts": 55.0
}
```
