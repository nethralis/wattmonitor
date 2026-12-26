# WattMonitor

Pantau pemakaian listrik laptop (Watt, kWh, dan estimasi biaya Rupiah PLN) secara real-time dari **Windows Desktop** dan **HP Android** — ringan di background, tanpa ribet, jalan lewat **Wi-Fi lokal (LAN)** maupun **kuota 4G/5G (Cloud Sync)**.

## Download (v1.3.0)

Buka halaman **[Releases](https://github.com/nethralis/wattmonitor/releases/latest)** dan download 2 file:
1. **`WattMonitor-Setup.exe`** — Installer Windows 10/11 64-bit (sudah sepaket .NET, tidak perlu install apa-apa lagi).
2. **`WattMonitor-Android-arm64.apk`** — Aplikasi Android.

## Cara Pakai (30 Detik)

1. **Di Laptop (Windows 10/11):**
   - Jalankan `WattMonitor-Setup.exe` → *Next → Install → Finish*.
   - Firewall & Auto-Start (Admin) otomatis diatur.
   - Klik ikon petir **WattMonitor** di pojok kanan bawah (System Tray) → klik **`Pairing QR`**.
2. **Di HP Android:**
   - Install `WattMonitor-Android-arm64.apk`.
   - Buka aplikasi → tap **`Scan QR Laptop`** → arahkan kamera ke QR di layar laptop.
   - Selesai! Otomatis jalan via LAN saat 1 Wi-Fi, dan langsung pindah ke Cloud saat beda jaringan / pakai 4G/5G.

## Fitur Utama

- **Ringan di Background:** Windows Agent native .NET 8 (~30–80 MB RAM, CPU < 0.5%) — aman buat gaming.
- **Auto-Scan Spek & Profil Otomatis:** otomatis mendeteksi model laptop, CPU, GPU (NVIDIA / AMD / iGPU), RAM, Battery Health (BH%), Conservation/Charge Limit, & suhu CPU/GPU, lalu memilih profil kalibrasi (`Ultrabook / Office` vs `Gaming / Workstation`).
- **Smart CPU Fallback:** tetap akurat menghitung daya walau driver MSR diblokir Windows Defender / Core Isolation.
- **Multi-Device & Energy Monitor:** pantau banyak laptop sekaligus, lihat grafik harian/bulanan & kalender heatmap per laptop atau **Semua Device (Gabungan)**.
- **2-Way Cloud Sync:** ubah tarif PLN (Rp/kWh) dari HP lewat 4G/5G langsung tersinkron ke laptop, plus deteksi otomatis status **OFFLINE** saat laptop mati/sleep.
- **CSV Log Ringan:** pencatatan harian ala MSI Afterburner di `%LocalAppData%\WattMonitor\logs` (auto-cleanup > 30 hari).
