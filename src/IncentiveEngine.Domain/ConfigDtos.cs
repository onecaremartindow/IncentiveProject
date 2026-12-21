namespace IncentiveEngine.Domain;

// ---- Configuration-side DTOs (the "policy builder" read model) ----

public record CompanyDto(int CompanyId, string Code, string Name, bool IsActive);

public record PeriodDto(int PeriodId, int CompanyId, string PeriodType, string Code, string Name,
    DateOnly StartDate, DateOnly EndDate);

public record PolicyVersionListItemDto(
    int PolicyVersionId, int PolicyId, int CompanyId,
    string CompanyCode, string PolicyCode, string PolicyName,
    string PolicyType, string Frequency,
    int VersionNo, string Status, DateOnly EffectiveFrom, DateOnly? EffectiveTo,
    string? ApprovedBy);

public record SlabDto(
    int SlabId, string? QualifierKey, int SlabNo,
    decimal LowerBound, decimal? UpperBound, bool IsTopSlab,
    decimal OutputValue, decimal? TopBaseThreshold, string? Label);

public record SlabSetDto(
    int SlabSetId, string Code, string Name,
    string SlabKind, string CalcMethod, string MetricType, string OutputType,
    IReadOnlyList<SlabDto> Slabs);

public record RuleDto(
    int RuleId, string RuleType, string RuleScope, string MetricCode,
    string Operator, decimal? ThresholdNumeric, string? ThresholdText,
    string Effect, int SequenceNo, string? Description, int? ComponentId = null);

public record ComponentDto(
    int ComponentId, string Code, string Name, string ComponentType,
    string? RoleGroup, int SequenceNo, bool IsActive,
    // Configurable tier parameters (parsed from ParamsJson) - editable in the builder.
    decimal? BrandThreshold, bool RequireObservation, decimal? ObThreshold,
    IReadOnlyList<SlabSetDto> SlabSets,
    // FK ids for the component editor (prefill dropdowns).
    int? RoleGroupId = null, int? ProductId = null, int? BrandFamilyId = null);

public record UpdateComponentParamsRequest(
    decimal? BrandThreshold, bool RequireObservation, decimal? ObThreshold);

public record PolicyVersionDetailDto(
    PolicyVersionListItemDto Header,
    IReadOnlyList<ComponentDto> Components,
    IReadOnlyList<RuleDto> Rules);

// payload for the "configure without code" demo: change a slab amount
public record UpdateSlabValueRequest(decimal OutputValue);

// ---- Self-service policy configuration (create / clone / lifecycle / slab CRUD) ----

/// <summary>Generic result for a configuration write, with a human-readable message.</summary>
public record ConfigWriteResult(bool Success, string Message, int? Id = null);

// BusinessUnitDto is defined in DashboardDtos.cs and reused here.

/// <summary>Plain-language description of an engine (policy) type, shown in the builder to
/// help non-technical users choose the right one. Static catalogue — not stored in the DB.</summary>
public record PolicyTypeInfoDto(
    string Code, string DisplayName, string Summary, string Example,
    string DefaultFrequency, IReadOnlyList<string> TypicalComponents);

public record CreatePolicyRequest(
    int CompanyId, int? BusinessUnitId, string Code, string Name,
    string PolicyType, string Frequency,
    DateOnly EffectiveFrom, DateOnly? EffectiveTo, string? Notes,
    // Optional: copy components, slab tables/rows, rules, multipliers and scales from this
    // existing version into the new policy's first Draft as an editable baseline.
    int? SourcePolicyVersionId = null,
    // When true, the "Require Observation Month" option is switched ON for the quantitative
    // components of the new version (and OFF when false), keeping the policy's observation
    // choice in sync with its components. See CreatePolicyAsync.
    bool RequireObservation = false);

public record CloneVersionRequest(DateOnly EffectiveFrom, DateOnly? EffectiveTo, string? Notes);

public record UpdateVersionMetaRequest(DateOnly EffectiveFrom, DateOnly? EffectiveTo, string? Notes);

public record SetVersionStatusRequest(string Status, string? ApprovedBy);

/// <summary>Full editable shape of one slab row (add or update).</summary>
public record SlabInput(
    string? QualifierKey, int SlabNo, decimal LowerBound, decimal? UpperBound,
    bool IsTopSlab, decimal OutputValue, decimal? TopBaseThreshold, string? Label);

// ---- Component / slab-set / rule editors ----

/// <summary>A selectable option with a plain-language description (for dropdowns + help).</summary>
public record OptionDto(string Code, string Description);

public record NamedRefDto(int Id, string Code, string Name);

/// <summary>Everything the builder UI needs to offer valid choices, scoped to one version's company.</summary>
public record BuilderLookupsDto(
    IReadOnlyList<OptionDto> ComponentTypes,
    IReadOnlyList<OptionDto> SlabKinds,
    IReadOnlyList<OptionDto> CalcMethods,
    IReadOnlyList<OptionDto> MetricTypes,
    IReadOnlyList<OptionDto> OutputTypes,
    IReadOnlyList<OptionDto> RuleTypes,
    IReadOnlyList<OptionDto> RuleScopes,
    IReadOnlyList<OptionDto> Operators,
    IReadOnlyList<OptionDto> Effects,
    IReadOnlyList<NamedRefDto> RoleGroups,
    IReadOnlyList<NamedRefDto> Products,
    IReadOnlyList<NamedRefDto> BrandFamilies);

public record ComponentInput(
    string Code, string Name, string ComponentType,
    int? RoleGroupId, int? ProductId, int? BrandFamilyId,
    int SequenceNo, bool IsActive);

public record SlabSetInput(
    int? ComponentId, string Code, string Name,
    string SlabKind, string CalcMethod, string MetricType, string OutputType, string? Notes);

public record RuleInput(
    int? ComponentId, string RuleType, string RuleScope, string MetricCode,
    string Operator, decimal? ThresholdNumeric, string? ThresholdText,
    string Effect, int SequenceNo, string? Description);

// ---- Reference-data setup (Business Units, Brand Families, Products) ----
// These are the building blocks policies reference: a company has business units,
// each business unit has brand families (groups of SKUs) and products (individual SKUs).

/// <summary>A business unit row for the setup screen (includes the active flag).</summary>
public record BusinessUnitRowDto(int BusinessUnitId, int CompanyId, string Code, string Name, bool IsActive);

public record CreateBusinessUnitRequest(int CompanyId, string Code, string Name, bool IsActive = true);

public record BrandFamilyDto(int BrandFamilyId, int BusinessUnitId, string Code, string Name, bool IsFocused, bool IsActive = true);

public record CreateBrandFamilyRequest(int BusinessUnitId, string Code, string Name, bool IsFocused);

public record ProductDto(
    int ProductId, int BusinessUnitId, int? BrandFamilyId, string? BrandFamilyName,
    string Code, string Name, bool IsFocusedBrand, bool IsNewLaunch,
    string? SourceGrpId = null, string? SourcePrdId = null, bool IsActive = true);

public record CreateProductRequest(
    int BusinessUnitId, int? BrandFamilyId, string Code, string Name,
    bool IsFocusedBrand, bool IsNewLaunch,
    string? SourceGrpId = null, string? SourcePrdId = null);

// ---- reference-data maintenance (edit / activate-deactivate / import / snapshot) ----

public record UpdateBusinessUnitRequest(string Name, bool IsActive);
public record UpdateBrandFamilyRequest(string Name, bool IsFocused, bool IsActive);
public record UpdateProductRequest(
    int? BrandFamilyId, string Name, bool IsFocusedBrand, bool IsNewLaunch, bool IsActive,
    string? SourceGrpId = null, string? SourcePrdId = null);

/// <summary>Toggle a reference-data row's active flag (soft enable/disable — never a hard delete).</summary>
public record SetActiveRequest(bool IsActive);

/// <summary>Maintain cfg reference data from the synced staging masters (staging wins).</summary>
public record ImportReferenceDataRequest(int CompanyId, string? ChangedBy = null);
public record ImportReferenceDataResult(
    bool Success, string Message,
    int BusinessUnitsInserted, int BusinessUnitsUpdated, int ProductsRefreshed, int BrandFamiliesRefreshed);

/// <summary>One reference entity as it was captured for a historical run (audit.RunReferenceSnapshot).</summary>
public record RunReferenceSnapshotDto(
    string EntityType, int EntityId, string? Code, string? Name, int? ParentId,
    bool? IsFocused, bool? IsNewLaunch, bool? IsActive, string? SourceCode);

/// <summary>A brand family sourced live from the Oracle product-group master
/// (stg.ProductGroups, ACTIVE='Y'). GrpId is the code used to link products.</summary>
public record ProductGroupDto(string GrpId, string Name, string BuId, string? BuName);

/// <summary>A product (cfg.Product) linked to an Oracle product group via
/// cfg.Product.SourceGrpId — the child side of the Brand Family → Products relationship.</summary>
public record GroupProductDto(
    int ProductId, string Code, string Name, string? SourcePrdId,
    int BusinessUnitId, string BusinessUnitCode);

/// <summary>An Oracle product (stg.Products) within a product group — the options for the
/// SourcePrdID dropdown when mapping a cfg.Product to its source.</summary>
public record OracleProductDto(string PrdId, string Name, string GrpId);

/// <summary>Request to set (or clear, when both null) a cfg.Product's Oracle source mapping.</summary>
public record SetProductSourceMappingRequest(string? SourceGrpId, string? SourcePrdId);
