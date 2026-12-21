using IncentiveEngine.Domain;

namespace IncentiveEngine.Infrastructure.Services;

public interface IConfigService
{
    Task<IReadOnlyList<CompanyDto>> GetCompaniesAsync(CancellationToken ct = default);
    Task<IReadOnlyList<PeriodDto>> GetPeriodsAsync(int? companyId, CancellationToken ct = default);
    Task<IReadOnlyList<PolicyVersionListItemDto>> GetPolicyVersionsAsync(int? companyId, CancellationToken ct = default);
    Task<PolicyVersionDetailDto?> GetPolicyVersionDetailAsync(int policyVersionId, CancellationToken ct = default);

    /// <summary>Changes a slab amount/rate - demonstrates reconfiguring a policy without code changes.</summary>
    Task<SlabDto?> UpdateSlabValueAsync(int slabId, decimal newValue, CancellationToken ct = default);

    /// <summary>Updates a component's tier thresholds and the Observation-Month rule (configurable business logic).</summary>
    Task<UpdateComponentParamsRequest?> UpdateComponentParamsAsync(int componentId, UpdateComponentParamsRequest req, CancellationToken ct = default);

    // ---- Self-service policy configuration ----

    /// <summary>Business units for a company (used by the New Policy wizard).</summary>
    Task<IReadOnlyList<BusinessUnitDto>> GetBusinessUnitsAsync(int? companyId, CancellationToken ct = default);

    /// <summary>Static, plain-language catalogue of the engine (policy) types.</summary>
    IReadOnlyList<PolicyTypeInfoDto> GetPolicyTypes();

    /// <summary>Creates a new policy and its first (Draft) version.</summary>
    Task<ConfigWriteResult> CreatePolicyAsync(CreatePolicyRequest req, CancellationToken ct = default);

    /// <summary>Deep-copies an existing version (components, slabs, rules, scales, multipliers)
    /// into a new Draft version — the safe way to start a new, runnable policy from a template.</summary>
    Task<ConfigWriteResult> CloneVersionAsync(int sourcePolicyVersionId, CloneVersionRequest req, CancellationToken ct = default);

    /// <summary>Edits a version's effective dates and notes (Draft or Approved only).</summary>
    Task<ConfigWriteResult> UpdateVersionMetaAsync(int policyVersionId, UpdateVersionMetaRequest req, CancellationToken ct = default);

    /// <summary>Moves a version through its lifecycle (Draft→Approved→Active→Archived).</summary>
    Task<ConfigWriteResult> SetVersionStatusAsync(int policyVersionId, SetVersionStatusRequest req, CancellationToken ct = default);

    /// <summary>Permanently deletes a DRAFT version and all its config (components, slab sets/rows,
    /// rules, multipliers, achievement scales, focused-brand qualifiers). If it was the policy's only
    /// version, the empty policy is removed too. Blocked for non-Draft versions and drafts with runs.</summary>
    Task<ConfigWriteResult> DeleteVersionAsync(int policyVersionId, CancellationToken ct = default);

    /// <summary>Adds a slab row to a slab set (Draft versions only).</summary>
    Task<ConfigWriteResult> AddSlabAsync(int slabSetId, SlabInput input, CancellationToken ct = default);

    /// <summary>Updates all editable fields of a slab row.</summary>
    Task<ConfigWriteResult> UpdateSlabAsync(int slabId, SlabInput input, CancellationToken ct = default);

    /// <summary>Deletes a slab row (Draft versions only).</summary>
    Task<ConfigWriteResult> DeleteSlabAsync(int slabId, CancellationToken ct = default);

    // ---- Component / slab-set / rule editors (Draft versions only) ----

    /// <summary>Valid choices (types, enums, role groups, products, brands) scoped to a version's company.</summary>
    Task<BuilderLookupsDto?> GetBuilderLookupsAsync(int policyVersionId, CancellationToken ct = default);

    Task<ConfigWriteResult> AddComponentAsync(int policyVersionId, ComponentInput input, CancellationToken ct = default);
    Task<ConfigWriteResult> UpdateComponentAsync(int componentId, ComponentInput input, CancellationToken ct = default);
    Task<ConfigWriteResult> DeleteComponentAsync(int componentId, CancellationToken ct = default);

    Task<ConfigWriteResult> AddSlabSetAsync(int policyVersionId, SlabSetInput input, CancellationToken ct = default);
    Task<ConfigWriteResult> DeleteSlabSetAsync(int slabSetId, CancellationToken ct = default);

    Task<ConfigWriteResult> AddRuleAsync(int policyVersionId, RuleInput input, CancellationToken ct = default);
    Task<ConfigWriteResult> UpdateRuleAsync(int ruleId, RuleInput input, CancellationToken ct = default);
    Task<ConfigWriteResult> DeleteRuleAsync(int ruleId, CancellationToken ct = default);

    // ---- Reference-data setup (Business Units, Brand Families, Products) ----

    /// <summary>All business units for a company (active and inactive) for the setup screen.</summary>
    Task<IReadOnlyList<BusinessUnitRowDto>> ListBusinessUnitsAsync(int? companyId, CancellationToken ct = default);
    Task<ConfigWriteResult> CreateBusinessUnitAsync(CreateBusinessUnitRequest input, CancellationToken ct = default);

    /// <summary>Brand families for a business unit.</summary>
    Task<IReadOnlyList<BrandFamilyDto>> GetBrandFamiliesAsync(int businessUnitId, CancellationToken ct = default);
    Task<ConfigWriteResult> CreateBrandFamilyAsync(CreateBrandFamilyRequest input, CancellationToken ct = default);

    /// <summary>Products (SKUs) for a business unit.</summary>
    Task<IReadOnlyList<ProductDto>> GetProductsAsync(int businessUnitId, CancellationToken ct = default);
    Task<ConfigWriteResult> CreateProductAsync(CreateProductRequest input, CancellationToken ct = default);

    /// <summary>Active brand families (Oracle product groups, stg.ProductGroups ACTIVE='Y')
    /// for a company — the parent side of the Brand Family → Products dropdown.</summary>
    Task<IReadOnlyList<ProductGroupDto>> GetProductGroupsAsync(int companyId, CancellationToken ct = default);

    /// <summary>Products (cfg.Product) linked to an Oracle product group (by SourceGrpId),
    /// scoped to the company — the dependent child dropdown.</summary>
    Task<IReadOnlyList<GroupProductDto>> GetProductsByGroupAsync(int companyId, string grpId, CancellationToken ct = default);

    /// <summary>Active Oracle products (stg.Products) within a product group, scoped to the company —
    /// the options for the SourcePrdID dropdown when mapping a cfg.Product.</summary>
    Task<IReadOnlyList<OracleProductDto>> GetOracleProductsByGroupAsync(int companyId, string grpId, CancellationToken ct = default);

    /// <summary>Sets (or clears, when both null) a cfg.Product's Oracle source mapping
    /// (SourceGrpId + SourcePrdId), validating that the PRDID belongs to the group for the company.</summary>
    Task<ConfigWriteResult> SetProductSourceMappingAsync(int productId, string? sourceGrpId, string? sourcePrdId, CancellationToken ct = default);

    // ---- reference-data maintenance (edit / activate-deactivate / import / snapshot) ----
    Task<ConfigWriteResult> UpdateBusinessUnitAsync(int id, UpdateBusinessUnitRequest input, CancellationToken ct = default);
    Task<ConfigWriteResult> UpdateBrandFamilyAsync(int id, UpdateBrandFamilyRequest input, CancellationToken ct = default);
    Task<ConfigWriteResult> UpdateProductAsync(int id, UpdateProductRequest input, CancellationToken ct = default);
    Task<ConfigWriteResult> SetBusinessUnitActiveAsync(int id, bool isActive, CancellationToken ct = default);
    Task<ConfigWriteResult> SetBrandFamilyActiveAsync(int id, bool isActive, CancellationToken ct = default);
    Task<ConfigWriteResult> SetProductActiveAsync(int id, bool isActive, CancellationToken ct = default);

    /// <summary>Maintain cfg reference data from the synced staging masters (staging wins). MDL only.</summary>
    Task<ImportReferenceDataResult> ImportReferenceDataAsync(int companyId, string? changedBy, CancellationToken ct = default);

    /// <summary>The reference-data context captured for a historical run (audit.RunReferenceSnapshot).</summary>
    Task<IReadOnlyList<RunReferenceSnapshotDto>> GetRunReferenceSnapshotAsync(int runId, CancellationToken ct = default);
}
