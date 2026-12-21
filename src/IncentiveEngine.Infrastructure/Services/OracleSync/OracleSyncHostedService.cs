using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace IncentiveEngine.Infrastructure.Services.OracleSync;

/// <summary>
/// Nightly scheduler that synchronizes all enabled Oracle sources once per day at the configured
/// time (OracleSync.NightlyAt, local). No manual intervention required. Disabled unless
/// OracleSync.Enabled is true, so the app never contacts Oracle before credentials are configured.
/// Manual triggers (API / UI) work regardless of this flag.
/// </summary>
public sealed class OracleSyncHostedService(
    IServiceScopeFactory scopeFactory,
    OracleSyncOptions options,
    ILogger<OracleSyncHostedService> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (!options.Enabled)
        {
            log.LogInformation("OracleSync nightly scheduler is disabled (OracleSync.Enabled=false). Not scheduling.");
            return;
        }

        var runAt = ParseTime(options.NightlyAt);
        log.LogInformation("OracleSync nightly scheduler started. Runs daily at {Time}; {Count} source(s) configured.",
            runAt, options.Sources.Count);

        if (options.RunOnStartup)
            await RunAllAsync("Startup", stoppingToken);

        try
        {
            while (!stoppingToken.IsCancellationRequested)
            {
                var delay = NextDelay(DateTime.Now, runAt);
                log.LogInformation("OracleSync next nightly run in {Delay} (at {When}).", delay, DateTime.Now.Add(delay));
                await Task.Delay(delay, stoppingToken);
                await RunAllAsync("Scheduled", stoppingToken);
            }
        }
        catch (OperationCanceledException)
        {
            // Normal shutdown.
        }
    }

    private async Task RunAllAsync(string triggerType, CancellationToken ct)
    {
        try
        {
            using var scope = scopeFactory.CreateScope();
            var svc = scope.ServiceProvider.GetRequiredService<IOracleSyncService>();
            var results = await svc.SyncAllAsync(null, null, triggerType, ct);
            var ok = results.Count(r => r.Success);
            log.LogInformation("OracleSync nightly ({Trigger}) completed: {Ok}/{Total} sources succeeded.",
                triggerType, ok, results.Count);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            log.LogError(ex, "OracleSync nightly run failed unexpectedly.");
        }
    }

    private static TimeSpan ParseTime(string? hhmm) =>
        TimeSpan.TryParse(hhmm, out var t) && t >= TimeSpan.Zero && t < TimeSpan.FromDays(1)
            ? t : new TimeSpan(2, 0, 0); // default 02:00

    private static TimeSpan NextDelay(DateTime now, TimeSpan runAt)
    {
        var next = now.Date.Add(runAt);
        if (next <= now) next = next.AddDays(1);
        return next - now;
    }
}
