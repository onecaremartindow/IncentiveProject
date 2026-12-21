using IncentiveEngine.Infrastructure.Persistence;
using IncentiveEngine.Infrastructure.Services;
using IncentiveEngine.Infrastructure.Services.OracleSync;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

namespace IncentiveEngine.Infrastructure;

public static class DependencyInjection
{
    public static IServiceCollection AddIncentiveInfrastructure(
        this IServiceCollection services, IConfiguration config)
    {
        var cs = config.GetConnectionString("IncentiveDb")
                 ?? throw new InvalidOperationException("Connection string 'IncentiveDb' is not configured.");

        services.AddDbContext<IncentiveDbContext>(o => o.UseSqlServer(cs, sql =>
            // Resilience against transient SQL connectivity drops (error 40 / network reset).
            sql.EnableRetryOnFailure(
                maxRetryCount: 5,
                maxRetryDelay: TimeSpan.FromSeconds(4),
                errorNumbersToAdd: null)));
        services.AddScoped<IConfigService, ConfigService>();
        services.AddScoped<IRunService, RunService>();
        services.AddScoped<IReportService, ReportService>();
        services.AddScoped<IPolicyIoService, PolicyIoService>();
        services.AddScoped<IAuthService, AuthService>();
        services.AddScoped<IDashboardService, DashboardService>();

        // Oracle → SQL Server monthly sync: bind options + register the sync service.
        // (The background scheduler itself is added separately by the API host only,
        //  via AddOracleSyncScheduler, so it runs in exactly one process.)
        var syncOptions = new OracleSyncOptions();
        config.GetSection(OracleSyncOptions.SectionName).Bind(syncOptions);
        services.AddSingleton(syncOptions);
        services.AddScoped<IOracleSyncService, OracleSyncService>();

        return services;
    }

    /// <summary>
    /// Registers the background scheduler for the monthly Oracle → SQL Server sync.
    /// Call this ONLY from the always-on host (the API), never from the Web app, so the
    /// scheduler runs in a single process. The scheduler is inert unless OracleSync.Enabled.
    /// </summary>
    public static IServiceCollection AddOracleSyncScheduler(this IServiceCollection services)
    {
        services.AddHostedService<OracleSyncHostedService>();
        return services;
    }
}
