using IncentiveEngine.Domain;
using IncentiveEngine.Infrastructure;
using IncentiveEngine.Infrastructure.Services;
using IncentiveEngine.Infrastructure.Services.OracleSync;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIncentiveInfrastructure(builder.Configuration);
// The API is the always-on host, so the monthly Oracle→SQL sync scheduler lives here.
builder.Services.AddOracleSyncScheduler();
builder.Services.AddOpenApi();
builder.Services.AddCors(o => o.AddPolicy("web", p =>
    p.AllowAnyOrigin().AllowAnyHeader().AllowAnyMethod()));

var app = builder.Build();

if (app.Environment.IsDevelopment())
    app.MapOpenApi();

app.UseCors("web");

var api = app.MapGroup("/api");

// ---- Authentication (credential check for the Blazor web app's cookie login) ----
api.MapPost("/auth/login", async (LoginRequest req, IAuthService svc, CancellationToken ct) =>
    await svc.ValidateCredentialsAsync(req.Username, req.Password, ct) is { } u
        ? Results.Ok(u)
        : Results.Unauthorized());

// ---- Analytical dashboard (with dynamic filters) ----
api.MapGet("/dashboard", (IDashboardService svc, int? companyId, int? year,
        string? frequency, int? businessUnitId, string? q, CancellationToken ct) =>
    svc.GetDashboardAsync(new DashboardQuery(companyId, year, frequency, businessUnitId, q), ct));

// Dependent filter values (years / cadences / business units) for the current scope.
api.MapGet("/dashboard/options", (IDashboardService svc, int? companyId, CancellationToken ct) =>
    svc.GetFilterOptionsAsync(companyId, ct));

// ---- Configuration (policy builder) ----
api.MapGet("/companies", (IConfigService svc, CancellationToken ct) => svc.GetCompaniesAsync(ct));

api.MapGet("/periods", (IConfigService svc, int? companyId, CancellationToken ct) =>
    svc.GetPeriodsAsync(companyId, ct));

api.MapGet("/policy-versions", (IConfigService svc, int? companyId, CancellationToken ct) =>
    svc.GetPolicyVersionsAsync(companyId, ct));

api.MapGet("/policy-versions/{id:int}", async (int id, IConfigService svc, CancellationToken ct) =>
    await svc.GetPolicyVersionDetailAsync(id, ct) is { } d ? Results.Ok(d) : Results.NotFound());

api.MapPut("/slabs/{id:int}", async (int id, UpdateSlabValueRequest req, IConfigService svc, CancellationToken ct) =>
    await svc.UpdateSlabValueAsync(id, req.OutputValue, ct) is { } s ? Results.Ok(s) : Results.NotFound());

api.MapPut("/components/{id:int}/params", async (int id, UpdateComponentParamsRequest req, IConfigService svc, CancellationToken ct) =>
    await svc.UpdateComponentParamsAsync(id, req, ct) is { } r ? Results.Ok(r) : Results.NotFound());

// ---- Self-service policy configuration (create / clone / lifecycle / slab CRUD) ----
api.MapGet("/business-units", (IConfigService svc, int? companyId, CancellationToken ct) =>
    svc.GetBusinessUnitsAsync(companyId, ct));

api.MapGet("/policy-types", (IConfigService svc) => Results.Ok(svc.GetPolicyTypes()));

api.MapPost("/policies", async (CreatePolicyRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.CreatePolicyAsync(req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapPost("/policy-versions/{id:int}/clone", async (int id, CloneVersionRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.CloneVersionAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapPut("/policy-versions/{id:int}/meta", async (int id, UpdateVersionMetaRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.UpdateVersionMetaAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapPut("/policy-versions/{id:int}/status", async (int id, SetVersionStatusRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.SetVersionStatusAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapDelete("/policy-versions/{id:int}", async (int id, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.DeleteVersionAsync(id, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapPost("/slab-sets/{id:int}/slabs", async (int id, SlabInput req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.AddSlabAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapPut("/slabs/{id:int}/full", async (int id, SlabInput req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.UpdateSlabAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapDelete("/slabs/{id:int}", async (int id, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.DeleteSlabAsync(id, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

// ---- Component / slab-set / rule editors ----
api.MapGet("/policy-versions/{id:int}/builder-lookups", async (int id, IConfigService svc, CancellationToken ct) =>
    await svc.GetBuilderLookupsAsync(id, ct) is { } l ? Results.Ok(l) : Results.NotFound());

api.MapPost("/policy-versions/{id:int}/components", async (int id, ComponentInput req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.AddComponentAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapPut("/components/{id:int}", async (int id, ComponentInput req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.UpdateComponentAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapDelete("/components/{id:int}", async (int id, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.DeleteComponentAsync(id, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapPost("/policy-versions/{id:int}/slab-sets", async (int id, SlabSetInput req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.AddSlabSetAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapDelete("/slab-sets/{id:int}", async (int id, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.DeleteSlabSetAsync(id, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapPost("/policy-versions/{id:int}/rules", async (int id, RuleInput req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.AddRuleAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapPut("/rules/{id:int}", async (int id, RuleInput req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.UpdateRuleAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapDelete("/rules/{id:int}", async (int id, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.DeleteRuleAsync(id, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

// ---- Reference-data setup (Business Units, Brand Families, Products) ----
api.MapGet("/setup/business-units", (IConfigService svc, int? companyId, CancellationToken ct) =>
    svc.ListBusinessUnitsAsync(companyId, ct));

api.MapPost("/setup/business-units", async (CreateBusinessUnitRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.CreateBusinessUnitAsync(req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapGet("/setup/brand-families", (IConfigService svc, int businessUnitId, CancellationToken ct) =>
    svc.GetBrandFamiliesAsync(businessUnitId, ct));

api.MapPost("/setup/brand-families", async (CreateBrandFamilyRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.CreateBrandFamilyAsync(req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapGet("/setup/products", (IConfigService svc, int businessUnitId, CancellationToken ct) =>
    svc.GetProductsAsync(businessUnitId, ct));

api.MapPost("/setup/products", async (CreateProductRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.CreateProductAsync(req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

// Brand Family (Oracle product group) -> Products dependent dropdowns.
api.MapGet("/setup/product-groups", (IConfigService svc, int companyId, CancellationToken ct) =>
    svc.GetProductGroupsAsync(companyId, ct));

api.MapGet("/setup/products-by-group", (IConfigService svc, int companyId, string grpId, CancellationToken ct) =>
    svc.GetProductsByGroupAsync(companyId, grpId, ct));

// Oracle products within a group (options for the SourcePrdID dropdown).
api.MapGet("/setup/oracle-products-by-group", (IConfigService svc, int companyId, string grpId, CancellationToken ct) =>
    svc.GetOracleProductsByGroupAsync(companyId, grpId, ct));

// Set (or clear) a cfg.Product's Oracle source mapping (SourceGrpId + SourcePrdId).
api.MapPost("/setup/products/{id:int}/source-mapping",
    async (int id, SetProductSourceMappingRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.SetProductSourceMappingAsync(id, req.SourceGrpId, req.SourcePrdId, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

// ---- Reference-data maintenance: edit, activate/deactivate, import-from-staging ----
api.MapPut("/setup/business-units/{id:int}", async (int id, UpdateBusinessUnitRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.UpdateBusinessUnitAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});
api.MapPut("/setup/brand-families/{id:int}", async (int id, UpdateBrandFamilyRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.UpdateBrandFamilyAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});
api.MapPut("/setup/products/{id:int}", async (int id, UpdateProductRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.UpdateProductAsync(id, req, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

api.MapPost("/setup/business-units/{id:int}/active", async (int id, SetActiveRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.SetBusinessUnitActiveAsync(id, req.IsActive, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});
api.MapPost("/setup/brand-families/{id:int}/active", async (int id, SetActiveRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.SetBrandFamilyActiveAsync(id, req.IsActive, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});
api.MapPost("/setup/products/{id:int}/active", async (int id, SetActiveRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.SetProductActiveAsync(id, req.IsActive, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

// Maintain reference data from the synced staging masters (staging wins). MDL only.
api.MapPost("/setup/reference-data/import", async (ImportReferenceDataRequest req, IConfigService svc, CancellationToken ct) =>
{
    var r = await svc.ImportReferenceDataAsync(req.CompanyId, req.ChangedBy, ct);
    return r.Success ? Results.Ok(r) : Results.BadRequest(r);
});

// Reference-data context captured for a historical run (audit.RunReferenceSnapshot).
api.MapGet("/runs/{runId:int}/reference-snapshot", (int runId, IConfigService svc, CancellationToken ct) =>
    svc.GetRunReferenceSnapshotAsync(runId, ct));

// ---- Policy Excel round-trip (download existing / upload new or updated) ----
api.MapGet("/policy-versions/{id:int}/export.xlsx", async (int id, IPolicyIoService svc, CancellationToken ct) =>
    await svc.ExportAsync(id, ct) is { } f ? Results.File(f.Bytes, f.ContentType, f.FileName) : Results.NotFound());

api.MapPost("/policy-versions/import", async (IFormFile file, IPolicyIoService svc, CancellationToken ct) =>
{
    if (file is null || file.Length == 0) return Results.BadRequest(new { error = "No file uploaded." });
    using var ms = new MemoryStream();
    await file.CopyToAsync(ms, ct);
    ms.Position = 0;
    var result = await svc.ImportAsync(ms, ct);
    return result.Success ? Results.Ok(result) : Results.BadRequest(result);
}).DisableAntiforgery();

// ---- Execution ----
api.MapPost("/runs", async (RunRequest req, IRunService svc, CancellationToken ct) =>
{
    var runId = await svc.ExecuteAsync(req.PolicyVersionId, req.PeriodId, ct);
    var results = await svc.GetRunResultsAsync(runId, ct);
    return Results.Ok(results);
});

api.MapGet("/runs", (IRunService svc, CancellationToken ct) => svc.GetRunsAsync(50, ct));

api.MapGet("/runs/{id:int}", async (int id, IRunService svc, CancellationToken ct) =>
    await svc.GetRunResultsAsync(id, ct) is { } r ? Results.Ok(r) : Results.NotFound());

// ---- Reports (BH-style quarterly report in Excel / PDF) ----
api.MapGet("/runs/{id:int}/report.xlsx", async (int id, IReportService svc, CancellationToken ct) =>
    await svc.GenerateExcelAsync(id, ct) is { } f ? Results.File(f.Bytes, f.ContentType, f.FileName) : Results.NotFound());

api.MapGet("/runs/{id:int}/report.pdf", async (int id, IReportService svc, CancellationToken ct) =>
    await svc.GeneratePdfAsync(id, ct) is { } f ? Results.File(f.Bytes, f.ContentType, f.FileName) : Results.NotFound());

// ---- Oracle → SQL Server data synchronization (multiple sources) ----

// Configured sources (metadata) for the UI / listing.
api.MapGet("/sync/sources", (IOracleSyncService svc) => Results.Ok(svc.ListSources()));

// Trigger one source by key. Body optional; Year/Month apply to Monthly/Yearly sources
// (resolved from config when omitted), ignored by Full-snapshot sources.
api.MapPost("/sync/sources/{key}", async (string key, OracleSyncRequest? req, IOracleSyncService svc, CancellationToken ct) =>
{
    if (req is { Month: int m } && m is < 1 or > 12)
        return Results.BadRequest(new { error = "Month must be between 1 and 12." });
    var result = await svc.SyncSourceAsync(key, req?.Year, req?.Month, "Manual", ct);
    return result.Success ? Results.Ok(result) : Results.Json(result, statusCode: 500);
});

// Trigger all enabled sources in one operation.
api.MapPost("/sync/all", async (OracleSyncRequest? req, IOracleSyncService svc, CancellationToken ct) =>
{
    if (req is { Month: int m } && m is < 1 or > 12)
        return Results.BadRequest(new { error = "Month must be between 1 and 12." });
    var results = await svc.SyncAllAsync(req?.Year, req?.Month, "Manual", ct);
    var allOk = results.All(r => r.Success);
    return allOk ? Results.Ok(results) : Results.Json(results, statusCode: 207);
});

// Recent synchronization-log rows, for monitoring executions.
api.MapGet("/sync/logs", (IOracleSyncService svc, int? take, CancellationToken ct) =>
    svc.GetRecentLogsAsync(take is int t and > 0 ? Math.Min(t, 1000) : 100, ct));

app.Run();
