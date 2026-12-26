namespace WattMonitor.Agent.Telemetry;

public static class PowerEstimator
{
    /// <summary>
    /// Estimates AC wall power draw (Watts) from internal DC telemetry + laptop overhead + adapter efficiency.
    /// Workload status is classified strictly from compute load (CPU + GPU) so fast-charging a battery
    /// never falsely triggers Heavy load.
    /// </summary>
    public static (double WallWatts, WorkloadStatus Status, bool IsCharging) Estimate(
        double cpuPackageWatts,
        double gpuWatts,
        double batteryChargeWatts,
        double dynamicScreenWatts,
        bool isOnAcPower,
        CalibrationConfig config)
    {
        bool isCharging = isOnAcPower && batteryChargeWatts >= 1.5;
        var status = ClassifyWorkload(cpuPackageWatts, gpuWatts, config);

        if (!isOnAcPower)
        {
            return (0.0, status, false);
        }

        double totalDcWatts = cpuPackageWatts
                              + gpuWatts
                              + config.BaseSystemWatts
                              + dynamicScreenWatts
                              + Math.Max(0.0, batteryChargeWatts);

        double efficiency = Math.Clamp(config.AdapterEfficiency, 0.5, 1.0);
        double wallWatts = totalDcWatts / efficiency;

        return (Math.Round(wallWatts, 2), status, isCharging);
    }

    private static WorkloadStatus ClassifyWorkload(double cpuWatts, double gpuWatts, CalibrationConfig config)
    {
        double computeWatts = cpuWatts + gpuWatts;
        bool isGamingProfile = config.GamingThresholdWatts >= 40.0;
        double cpuHeavyLimit = isGamingProfile ? 32.0 : 16.0;

        if (gpuWatts >= 20.0 || cpuWatts >= cpuHeavyLimit || computeWatts >= config.GamingThresholdWatts)
        {
            return WorkloadStatus.Heavy;
        }

        if (computeWatts >= 12.0 || gpuWatts >= 8.0)
        {
            return WorkloadStatus.Normal;
        }

        return WorkloadStatus.Idle;
    }
}
