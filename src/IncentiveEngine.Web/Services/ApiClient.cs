using System.Net.Http.Headers;
using System.Net.Http.Json;
using IncentiveEngine.Domain;

namespace IncentiveEngine.Web.Services;

public class ApiClient(HttpClient http)
{
    // Base address of the Web API, used to build direct download links for report files.
    public string BaseUrl => http.BaseAddress?.ToString().TrimEnd('/') ?? "";

    // Validates credentials against the API; returns the user on success, null on 401.
    public async Task<AppUserDto?> LoginAsync(string username, string password)
    {
        var resp = await http.PostAsJsonAsync("/api/auth/login", new LoginRequest(username, password));
        return resp.IsSuccessStatusCode ? await resp.Content.ReadFromJsonAsync<AppUserDto>() : null;
    }

    public async Task<DashboardDto?> GetDashboardAsync(
        int? companyId = null, int? year = null, string? frequency = null,
        int? businessUnitId = null, string? employeeSearch = null)
    {
        var qp = new List<string>();
        if (companyId is int c) qp.Add($"companyId={c}");
        if (year is int y) qp.Add($"year={y}");
        if (!string.IsNullOrWhiteSpace(frequency)) qp.Add($"frequency={Uri.EscapeDataString(frequency)}");
        if (businessUnitId is int b) qp.Add($"businessUnitId={b}");
        if (!string.IsNullOrWhiteSpace(employeeSearch)) qp.Add($"q={Uri.EscapeDataString(employeeSearch.Trim())}");
        var url = qp.Count == 0 ? "/api/dashboard" : "/api/dashboard?" + string.Join("&", qp);
        return await http.GetFromJsonAsync<DashboardDto>(url);
    }

    public async Task<DashboardFilterOptionsDto?> GetDashboardOptionsAsync(int? companyId = null) =>
        await http.GetFromJsonAsync<DashboardFilterOptionsDto>(
            companyId is null ? "/api/dashboard/options" : $"/api/dashboard/options?companyId={companyId}");

    public async Task<IReadOnlyList<CompanyDto>> GetCompaniesAsync() =>
        await http.GetFromJsonAsync<List<CompanyDto>>("/api/companies") ?? [];

    public async Task<IReadOnlyList<PeriodDto>> GetPeriodsAsync(int? companyId = null) =>
        await http.GetFromJsonAsync<List<PeriodDto>>(
            companyId is null ? "/api/periods" : $"/api/periods?companyId={companyId}") ?? [];

    public async Task<IReadOnlyList<PolicyVersionListItemDto>> GetPolicyVersionsAsync(int? companyId = null) =>
        await http.GetFromJsonAsync<List<PolicyVersionListItemDto>>(
            companyId is null ? "/api/policy-versions" : $"/api/policy-versions?companyId={companyId}") ?? [];

    public async Task<PolicyVersionDetailDto?> GetPolicyVersionAsync(int id) =>
        await http.GetFromJsonAsync<PolicyVersionDetailDto>($"/api/policy-versions/{id}");

    public async Task<SlabDto?> UpdateSlabAsync(int slabId, decimal value)
    {
        var resp = await http.PutAsJsonAsync($"/api/slabs/{slabId}", new UpdateSlabValueRequest(value));
        return resp.IsSuccessStatusCode ? await resp.Content.ReadFromJsonAsync<SlabDto>() : null;
    }

    public async Task<bool> UpdateComponentParamsAsync(int componentId, UpdateComponentParamsRequest req)
    {
        var resp = await http.PutAsJsonAsync($"/api/components/{componentId}/params", req);
        return resp.IsSuccessStatusCode;
    }

    // ---- Self-service policy configuration ----

    public async Task<IReadOnlyList<BusinessUnitDto>> GetBusinessUnitsAsync(int? companyId = null) =>
        await http.GetFromJsonAsync<List<BusinessUnitDto>>(
            companyId is null ? "/api/business-units" : $"/api/business-units?companyId={companyId}") ?? [];

    public async Task<IReadOnlyList<PolicyTypeInfoDto>> GetPolicyTypesAsync() =>
        await http.GetFromJsonAsync<List<PolicyTypeInfoDto>>("/api/policy-types") ?? [];

    public async Task<ConfigWriteResult> CreatePolicyAsync(CreatePolicyRequest req) =>
        await PostResult("/api/policies", req);

    public async Task<ConfigWriteResult> CloneVersionAsync(int policyVersionId, CloneVersionRequest req) =>
        await PostResult($"/api/policy-versions/{policyVersionId}/clone", req);

    public async Task<ConfigWriteResult> UpdateVersionMetaAsync(int policyVersionId, UpdateVersionMetaRequest req) =>
        await PutResult($"/api/policy-versions/{policyVersionId}/meta", req);

    public async Task<ConfigWriteResult> SetVersionStatusAsync(int policyVersionId, SetVersionStatusRequest req) =>
        await PutResult($"/api/policy-versions/{policyVersionId}/status", req);

    public async Task<ConfigWriteResult> DeleteVersionAsync(int policyVersionId) =>
        await DeleteResult($"/api/policy-versions/{policyVersionId}");

    public async Task<ConfigWriteResult> AddSlabAsync(int slabSetId, SlabInput req) =>
        await PostResult($"/api/slab-sets/{slabSetId}/slabs", req);

    public async Task<ConfigWriteResult> UpdateSlabFullAsync(int slabId, SlabInput req) =>
        await PutResult($"/api/slabs/{slabId}/full", req);

    public async Task<ConfigWriteResult> DeleteSlabAsync(int slabId)
    {
        try
        {
            var resp = await http.DeleteAsync($"/api/slabs/{slabId}");
            return await ReadResult(resp);
        }
        catch (Exception ex) { return new ConfigWriteResult(false, ex.Message); }
    }

    // ---- component / slab-set / rule editors ----

    public async Task<BuilderLookupsDto?> GetBuilderLookupsAsync(int policyVersionId) =>
        await http.GetFromJsonAsync<BuilderLookupsDto>($"/api/policy-versions/{policyVersionId}/builder-lookups");

    public async Task<ConfigWriteResult> AddComponentAsync(int policyVersionId, ComponentInput req) =>
        await PostResult($"/api/policy-versions/{policyVersionId}/components", req);

    public async Task<ConfigWriteResult> UpdateComponentAsync(int componentId, ComponentInput req) =>
        await PutResult($"/api/components/{componentId}", req);

    public async Task<ConfigWriteResult> DeleteComponentAsync(int componentId) =>
        await DeleteResult($"/api/components/{componentId}");

    public async Task<ConfigWriteResult> AddSlabSetAsync(int policyVersionId, SlabSetInput req) =>
        await PostResult($"/api/policy-versions/{policyVersionId}/slab-sets", req);

    public async Task<ConfigWriteResult> DeleteSlabSetAsync(int slabSetId) =>
        await DeleteResult($"/api/slab-sets/{slabSetId}");

    public async Task<ConfigWriteResult> AddRuleAsync(int policyVersionId, RuleInput req) =>
        await PostResult($"/api/policy-versions/{policyVersionId}/rules", req);

    public async Task<ConfigWriteResult> UpdateRuleAsync(int ruleId, RuleInput req) =>
        await PutResult($"/api/rules/{ruleId}", req);

    public async Task<ConfigWriteResult> DeleteRuleAsync(int ruleId) =>
        await DeleteResult($"/api/rules/{ruleId}");

    // ---- Reference-data setup (Business Units, Brand Families, Products) ----

    public async Task<IReadOnlyList<BusinessUnitRowDto>> ListBusinessUnitsAsync(int? companyId = null) =>
        await http.GetFromJsonAsync<List<BusinessUnitRowDto>>(
            companyId is null ? "/api/setup/business-units" : $"/api/setup/business-units?companyId={companyId}") ?? [];

    public async Task<ConfigWriteResult> CreateBusinessUnitAsync(CreateBusinessUnitRequest req) =>
        await PostResult("/api/setup/business-units", req);

    public async Task<IReadOnlyList<BrandFamilyDto>> GetBrandFamiliesAsync(int businessUnitId) =>
        await http.GetFromJsonAsync<List<BrandFamilyDto>>($"/api/setup/brand-families?businessUnitId={businessUnitId}") ?? [];

    public async Task<ConfigWriteResult> CreateBrandFamilyAsync(CreateBrandFamilyRequest req) =>
        await PostResult("/api/setup/brand-families", req);

    public async Task<IReadOnlyList<ProductDto>> GetProductsAsync(int businessUnitId) =>
        await http.GetFromJsonAsync<List<ProductDto>>($"/api/setup/products?businessUnitId={businessUnitId}") ?? [];

    public async Task<ConfigWriteResult> CreateProductAsync(CreateProductRequest req) =>
        await PostResult("/api/setup/products", req);

    // Brand Family (Oracle product group) -> Products dependent dropdowns.
    public async Task<IReadOnlyList<ProductGroupDto>> GetProductGroupsAsync(int companyId) =>
        await http.GetFromJsonAsync<List<ProductGroupDto>>($"/api/setup/product-groups?companyId={companyId}") ?? [];

    public async Task<IReadOnlyList<GroupProductDto>> GetProductsByGroupAsync(int companyId, string grpId) =>
        await http.GetFromJsonAsync<List<GroupProductDto>>(
            $"/api/setup/products-by-group?companyId={companyId}&grpId={Uri.EscapeDataString(grpId)}") ?? [];

    public async Task<IReadOnlyList<OracleProductDto>> GetOracleProductsByGroupAsync(int companyId, string grpId) =>
        await http.GetFromJsonAsync<List<OracleProductDto>>(
            $"/api/setup/oracle-products-by-group?companyId={companyId}&grpId={Uri.EscapeDataString(grpId)}") ?? [];

    public async Task<ConfigWriteResult> SetProductSourceMappingAsync(int productId, SetProductSourceMappingRequest req) =>
        await PostResult($"/api/setup/products/{productId}/source-mapping", req);

    // ---- Reference-data maintenance: edit, activate/deactivate, import, run snapshot ----
    public async Task<ConfigWriteResult> UpdateBusinessUnitAsync(int id, UpdateBusinessUnitRequest req) =>
        await PutResult($"/api/setup/business-units/{id}", req);
    public async Task<ConfigWriteResult> UpdateBrandFamilyAsync(int id, UpdateBrandFamilyRequest req) =>
        await PutResult($"/api/setup/brand-families/{id}", req);
    public async Task<ConfigWriteResult> UpdateProductAsync(int id, UpdateProductRequest req) =>
        await PutResult($"/api/setup/products/{id}", req);

    public async Task<ConfigWriteResult> SetBusinessUnitActiveAsync(int id, bool isActive) =>
        await PostResult($"/api/setup/business-units/{id}/active", new SetActiveRequest(isActive));
    public async Task<ConfigWriteResult> SetBrandFamilyActiveAsync(int id, bool isActive) =>
        await PostResult($"/api/setup/brand-families/{id}/active", new SetActiveRequest(isActive));
    public async Task<ConfigWriteResult> SetProductActiveAsync(int id, bool isActive) =>
        await PostResult($"/api/setup/products/{id}/active", new SetActiveRequest(isActive));

    public async Task<ImportReferenceDataResult> ImportReferenceDataAsync(int companyId, string? changedBy)
    {
        try
        {
            var resp = await http.PostAsJsonAsync("/api/setup/reference-data/import",
                new ImportReferenceDataRequest(companyId, changedBy));
            var r = await resp.Content.ReadFromJsonAsync<ImportReferenceDataResult>();
            if (r is not null) return r;
            return new ImportReferenceDataResult(false, $"Request failed ({(int)resp.StatusCode}).", 0, 0, 0, 0);
        }
        catch (Exception ex) { return new ImportReferenceDataResult(false, ex.Message, 0, 0, 0, 0); }
    }

    public async Task<IReadOnlyList<RunReferenceSnapshotDto>> GetRunReferenceSnapshotAsync(int runId) =>
        await http.GetFromJsonAsync<List<RunReferenceSnapshotDto>>($"/api/runs/{runId}/reference-snapshot") ?? [];

    private async Task<ConfigWriteResult> DeleteResult(string url)
    {
        try { return await ReadResult(await http.DeleteAsync(url)); }
        catch (Exception ex) { return new ConfigWriteResult(false, ex.Message); }
    }

    private async Task<ConfigWriteResult> PostResult<T>(string url, T body)
    {
        try { return await ReadResult(await http.PostAsJsonAsync(url, body)); }
        catch (Exception ex) { return new ConfigWriteResult(false, ex.Message); }
    }

    private async Task<ConfigWriteResult> PutResult<T>(string url, T body)
    {
        try { return await ReadResult(await http.PutAsJsonAsync(url, body)); }
        catch (Exception ex) { return new ConfigWriteResult(false, ex.Message); }
    }

    private static async Task<ConfigWriteResult> ReadResult(HttpResponseMessage resp)
    {
        try
        {
            var r = await resp.Content.ReadFromJsonAsync<ConfigWriteResult>();
            if (r is not null) return r;
        }
        catch { /* fall through */ }
        return new ConfigWriteResult(resp.IsSuccessStatusCode,
            resp.IsSuccessStatusCode ? "Saved." : $"Request failed ({(int)resp.StatusCode}).");
    }

    public async Task<RunResultsDto?> RunAsync(int policyVersionId, int periodId)
    {
        var resp = await http.PostAsJsonAsync("/api/runs", new RunRequest(policyVersionId, periodId));
        return resp.IsSuccessStatusCode ? await resp.Content.ReadFromJsonAsync<RunResultsDto>() : null;
    }

    // Uploads a policy workbook (.xlsx) to overwrite/create a version. Returns the parsed
    // result on both success (200) and validation failure (400) so the UI can show the message.
    public async Task<PolicyImportResultDto?> ImportPolicyAsync(Stream content, string fileName)
    {
        using var form = new MultipartFormDataContent();
        var sc = new StreamContent(content);
        sc.Headers.ContentType = new MediaTypeHeaderValue(
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
        form.Add(sc, "file", fileName);
        var resp = await http.PostAsync("/api/policy-versions/import", form);
        try { return await resp.Content.ReadFromJsonAsync<PolicyImportResultDto>(); }
        catch { return null; }
    }

    // ---- Oracle → SQL Server data synchronization (multiple sources) ----

    public async Task<IReadOnlyList<OracleSyncSourceDto>> GetSyncSourcesAsync() =>
        await http.GetFromJsonAsync<List<OracleSyncSourceDto>>("/api/sync/sources") ?? [];

    // Triggers one source by key. Year/Month apply to Monthly/Yearly sources (resolved from
    // config when null). The API returns the result body on both success (200) and failure (500).
    public async Task<OracleSyncResult?> TriggerSyncSourceAsync(string key, int? year = null, int? month = null)
    {
        try
        {
            var resp = await http.PostAsJsonAsync($"/api/sync/sources/{key}", new OracleSyncRequest(year, month));
            return await resp.Content.ReadFromJsonAsync<OracleSyncResult>();
        }
        catch { return null; }
    }

    // Triggers all enabled sources. Returns one result per source (200 = all OK, 207 = some failed).
    public async Task<IReadOnlyList<OracleSyncResult>> TriggerSyncAllAsync(int? year = null, int? month = null)
    {
        try
        {
            var resp = await http.PostAsJsonAsync("/api/sync/all", new OracleSyncRequest(year, month));
            return await resp.Content.ReadFromJsonAsync<List<OracleSyncResult>>() ?? [];
        }
        catch { return []; }
    }

    public async Task<IReadOnlyList<OracleSyncLogDto>> GetOracleSyncLogsAsync(int take = 100) =>
        await http.GetFromJsonAsync<List<OracleSyncLogDto>>($"/api/sync/logs?take={take}") ?? [];

    public async Task<IReadOnlyList<RunSummaryDto>> GetRunsAsync() =>
        await http.GetFromJsonAsync<List<RunSummaryDto>>("/api/runs") ?? [];

    public async Task<RunResultsDto?> GetRunAsync(int id) =>
        await http.GetFromJsonAsync<RunResultsDto>($"/api/runs/{id}");
}
