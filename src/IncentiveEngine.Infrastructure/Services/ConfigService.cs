using System.Data;
using System.Data.Common;
using System.Text.Json;
using IncentiveEngine.Domain;
using IncentiveEngine.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace IncentiveEngine.Infrastructure.Services;

public class ConfigService(IncentiveDbContext db) : IConfigService
{
    public async Task<IReadOnlyList<CompanyDto>> GetCompaniesAsync(CancellationToken ct = default) =>
        await db.Companies.OrderBy(c => c.Code)
            .Select(c => new CompanyDto(c.CompanyId, c.Code, c.Name, c.IsActive))
            .ToListAsync(ct);

    public async Task<IReadOnlyList<PeriodDto>> GetPeriodsAsync(int? companyId, CancellationToken ct = default) =>
        await db.Periods
            .Where(p => companyId == null || p.CompanyId == companyId)
            .OrderByDescending(p => p.StartDate)
            .Select(p => new PeriodDto(p.PeriodId, p.CompanyId, p.PeriodType, p.Code, p.Name, p.StartDate, p.EndDate))
            .ToListAsync(ct);

    public async Task<IReadOnlyList<PolicyVersionListItemDto>> GetPolicyVersionsAsync(int? companyId, CancellationToken ct = default) =>
        await (from pv in db.PolicyVersions
               join pol in db.Policies on pv.PolicyId equals pol.PolicyId
               join co in db.Companies on pol.CompanyId equals co.CompanyId
               where companyId == null || co.CompanyId == companyId
               orderby co.Code, pol.Code, pv.VersionNo descending
               select new PolicyVersionListItemDto(
                   pv.PolicyVersionId, pv.PolicyId, co.CompanyId,
                   co.Code, pol.Code, pol.Name, pol.PolicyType, pol.Frequency,
                   pv.VersionNo, pv.Status, pv.EffectiveFrom, pv.EffectiveTo, pv.ApprovedBy))
            .ToListAsync(ct);

    public async Task<PolicyVersionDetailDto?> GetPolicyVersionDetailAsync(int policyVersionId, CancellationToken ct = default)
    {
        var header = await (from pv in db.PolicyVersions
                            join pol in db.Policies on pv.PolicyId equals pol.PolicyId
                            join co in db.Companies on pol.CompanyId equals co.CompanyId
                            where pv.PolicyVersionId == policyVersionId
                            select new PolicyVersionListItemDto(
                                pv.PolicyVersionId, pv.PolicyId, co.CompanyId,
                                co.Code, pol.Code, pol.Name, pol.PolicyType, pol.Frequency,
                                pv.VersionNo, pv.Status, pv.EffectiveFrom, pv.EffectiveTo, pv.ApprovedBy))
            .FirstOrDefaultAsync(ct);
        if (header is null) return null;

        var components = await db.Components.Where(c => c.PolicyVersionId == policyVersionId)
            .OrderBy(c => c.SequenceNo).ThenBy(c => c.Code).ToListAsync(ct);
        var roleGroups = await db.RoleGroups.ToDictionaryAsync(r => r.RoleGroupId, r => r.Name, ct);
        var slabSets = await db.SlabSets.Where(s => s.PolicyVersionId == policyVersionId).ToListAsync(ct);
        var slabSetIds = slabSets.Select(s => s.SlabSetId).ToHashSet();
        var slabs = await db.Slabs.Where(s => slabSetIds.Contains(s.SlabSetId))
            .OrderBy(s => s.QualifierKey).ThenBy(s => s.SlabNo).ToListAsync(ct);

        var slabsBySet = slabs.GroupBy(s => s.SlabSetId)
            .ToDictionary(g => g.Key, g => g.Select(ToSlabDto).ToList());
        var setsByComponent = slabSets.GroupBy(s => s.ComponentId ?? 0)
            .ToDictionary(g => g.Key, g => g.ToList());

        var componentDtos = components.Select(c =>
        {
            var sets = setsByComponent.TryGetValue(c.ComponentId, out var cs) ? cs : new List<SlabSet>();
            var setDtos = sets.Select(ss => new SlabSetDto(
                ss.SlabSetId, ss.Code, ss.Name, ss.SlabKind, ss.CalcMethod, ss.MetricType, ss.OutputType,
                slabsBySet.TryGetValue(ss.SlabSetId, out var sl) ? sl : new List<SlabDto>())).ToList();
            string? rg = c.RoleGroupId.HasValue && roleGroups.TryGetValue(c.RoleGroupId.Value, out var n) ? n : null;
            var (bt, ob, ot) = ParseParams(c.ParamsJson);
            return new ComponentDto(c.ComponentId, c.Code, c.Name, c.ComponentType, rg, c.SequenceNo, c.IsActive, bt, ob, ot, setDtos,
                c.RoleGroupId, c.ProductId, c.BrandFamilyId);
        }).ToList();

        var rules = await db.Rules.Where(r => r.PolicyVersionId == policyVersionId)
            .OrderBy(r => r.RuleType).ThenBy(r => r.SequenceNo)
            .Select(r => new RuleDto(r.RuleId, r.RuleType, r.RuleScope, r.MetricCode, r.Operator,
                r.ThresholdNumeric, r.ThresholdText, r.Effect, r.SequenceNo, r.Description, r.ComponentId))
            .ToListAsync(ct);

        return new PolicyVersionDetailDto(header, componentDtos, rules);
    }

    public async Task<SlabDto?> UpdateSlabValueAsync(int slabId, decimal newValue, CancellationToken ct = default)
    {
        var slab = await db.Slabs.FirstOrDefaultAsync(s => s.SlabId == slabId, ct);
        if (slab is null) return null;

        var oldValue = slab.OutputValue;
        slab.OutputValue = newValue;

        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "Slab",
            EntityId = slabId,
            Action = "Update",
            OldValueJson = $"{{\"OutputValue\":{oldValue}}}",
            NewValueJson = $"{{\"OutputValue\":{newValue}}}"
        });

        await db.SaveChangesAsync(ct);
        return ToSlabDto(slab);
    }

    public async Task<UpdateComponentParamsRequest?> UpdateComponentParamsAsync(
        int componentId, UpdateComponentParamsRequest req, CancellationToken ct = default)
    {
        var c = await db.Components.FirstOrDefaultAsync(x => x.ComponentId == componentId, ct);
        if (c is null) return null;

        var old = c.ParamsJson;
        var obj = new Dictionary<string, object>();
        if (req.BrandThreshold.HasValue) obj["brandThreshold"] = req.BrandThreshold.Value;
        obj["requireObservation"] = req.RequireObservation ? 1 : 0;
        if (req.ObThreshold.HasValue) obj["obThreshold"] = req.ObThreshold.Value;
        c.ParamsJson = JsonSerializer.Serialize(obj);

        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "PolicyComponent", EntityId = componentId, Action = "Update",
            OldValueJson = old, NewValueJson = c.ParamsJson
        });
        await db.SaveChangesAsync(ct);
        return req;
    }

    // ---------------------------------------------------------------- lookups ----

    public async Task<IReadOnlyList<BusinessUnitDto>> GetBusinessUnitsAsync(int? companyId, CancellationToken ct = default) =>
        await db.BusinessUnits
            .Where(b => (companyId == null || b.CompanyId == companyId) && b.IsActive)
            .OrderBy(b => b.Code)
            .Select(b => new BusinessUnitDto(b.BusinessUnitId, b.CompanyId, b.Code, b.Name))
            .ToListAsync(ct);

    public IReadOnlyList<PolicyTypeInfoDto> GetPolicyTypes() => PolicyTypeCatalog;

    private static readonly IReadOnlyList<PolicyTypeInfoDto> PolicyTypeCatalog = new List<PolicyTypeInfoDto>
    {
        new("QuarterlyValue", "Quarterly value-based (MDL style)",
            "Pays a fixed PKR amount based on how much of the quarter's sales-value target the employee achieves. "
          + "The amount is looked up by role group and by how many focused brands individually cleared their threshold (all / two / one).",
            "A Field Manager who achieves 100–105% on all three focused brands earns a flat PKR 200,000 for the quarter.",
            "Quarterly",
            new[] { "Quantitative value slab (FixedAmountValueSlab)", "Qualitative UCC/GOLQ (QualitativeUCC)", "Eligibility gate rule" }),
        new("PerformanceBonus", "Per-pack performance bonus (MDM D&C style)",
            "Pays a per-pack PKR rate chosen from a units-sold ladder, then scales the result by an achievement→bonus% table. "
          + "Can be combined with fixed brand incentives.",
            "An MIE selling 12,000 packs earns the ladder's per-pack rate for that band, scaled up because they reached 110% of target.",
            "Quarterly",
            new[] { "Per-pack unit ladder (PerPackUnitSlab)", "Achievement→bonus scale", "Brand fixed incentive (BrandValueFixed)" }),
        new("MonthlyPerPack", "Monthly per-pack (MDL Knights style)",
            "Pays a per-pack PKR amount for each focused product, every month.",
            "PKR 50 for every pack of a focused product sold in February.",
            "Monthly",
            new[] { "Per-product per-pack slab (PerPackUnitSlab)" }),
        new("AG2Monthly", "Product-wise monthly, per-pack by achievement band (AG2 style)",
            "Pays a per-pack PKR rate for one product every month. The rate is chosen from the employee's "
          + "value-achievement band (sales value vs target) and varies by designation (TM / FM / SM-HOS). "
          + "Below the minimum band the incentive is zero.",
            "A TM who sells 54 packs and reaches 123% of value target earns PKR 25/pack = PKR 1,350 for the month.",
            "Monthly",
            new[] { "Per-pack by achievement band & designation (AchievementBandPerPack)", "Value-achievement eligibility floor", "SFE call/coverage clause" }),
    };

    // ---------------------------------------------------------- create policy ----

    public async Task<ConfigWriteResult> CreatePolicyAsync(CreatePolicyRequest r, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(r.Code)) return new(false, "A policy code is required.");
        if (string.IsNullOrWhiteSpace(r.Name)) return new(false, "A policy name is required.");
        if (!PolicyTypeCatalog.Any(t => t.Code == r.PolicyType))
            return new(false, $"Unknown policy type '{r.PolicyType}'.");
        if (string.IsNullOrWhiteSpace(r.Frequency)) return new(false, "A frequency is required.");

        var company = await db.Companies.FirstOrDefaultAsync(c => c.CompanyId == r.CompanyId, ct);
        if (company is null) return new(false, "That company does not exist.");

        var code = r.Code.Trim();
        if (await db.Policies.AnyAsync(p => p.CompanyId == r.CompanyId && p.Code == code, ct))
            return new(false, $"A policy with code '{code}' already exists for {company.Code}. Choose a different code.");

        if (r.BusinessUnitId is int buId &&
            !await db.BusinessUnits.AnyAsync(b => b.BusinessUnitId == buId && b.CompanyId == r.CompanyId, ct))
            return new(false, "The selected business unit does not belong to that company.");

        // Optional template: validate the source version before creating anything.
        if (r.SourcePolicyVersionId is int srcPvId &&
            !await db.PolicyVersions.AnyAsync(v => v.PolicyVersionId == srcPvId, ct))
            return new(false, "The policy to copy settings from was not found.");

        var policy = new Policy
        {
            CompanyId = r.CompanyId,
            BusinessUnitId = r.BusinessUnitId,
            Code = code,
            Name = r.Name.Trim(),
            PolicyType = r.PolicyType,
            Frequency = r.Frequency,
            IsActive = true,
        };
        db.Policies.Add(policy);
        await db.SaveChangesAsync(ct);   // get PolicyId

        var pv = new PolicyVersion
        {
            PolicyId = policy.PolicyId,
            VersionNo = 1,
            EffectiveFrom = r.EffectiveFrom,
            EffectiveTo = r.EffectiveTo,
            Status = "Draft",
            Notes = string.IsNullOrWhiteSpace(r.Notes) ? null : r.Notes.Trim(),
            CreatedAt = DateTime.UtcNow,
        };
        db.PolicyVersions.Add(pv);
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "Policy", EntityId = policy.PolicyId, Action = "Create",
            NewValueJson = JsonSerializer.Serialize(new { policy.Code, policy.Name, policy.PolicyType, policy.Frequency })
        });
        await db.SaveChangesAsync(ct);   // get PolicyVersionId

        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "PolicyVersion", EntityId = pv.PolicyVersionId, Action = "Create",
            NewValueJson = JsonSerializer.Serialize(new { pv.VersionNo, pv.Status, pv.EffectiveFrom, CopiedFromVersionId = r.SourcePolicyVersionId })
        });
        await db.SaveChangesAsync(ct);

        // If a template was chosen, copy its components, slabs, rules, multipliers and scales into v1.
        if (r.SourcePolicyVersionId is int copyFrom)
        {
            await CopyVersionConfigAsync(copyFrom, pv.PolicyVersionId, ct);
            // Keep the observation choice in sync with the copied quantitative components.
            var obsApplied = await ApplyObservationAsync(pv.PolicyVersionId, r.RequireObservation, ct);
            var copied = await db.Components.CountAsync(c => c.PolicyVersionId == pv.PolicyVersionId, ct);
            var obsNote = obsApplied > 0
                ? $" Require Observation Month was {(r.RequireObservation ? "enabled" : "disabled")} on {obsApplied} quantitative component(s)."
                : "";
            return new(true,
                $"Policy '{policy.Name}' created as Draft (v1) with {copied} component(s) copied from the template.{obsNote} " +
                "Open it to reassign products and brand families, then approve and activate.",
                pv.PolicyVersionId);
        }

        return new(true,
            $"Policy '{policy.Name}' created as a Draft (v1). Add its slabs and rules, then approve and activate it.",
            pv.PolicyVersionId);
    }

    /// <summary>Switches the "Require Observation Month" flag on/off for the quantitative
    /// (FixedAmountValueSlab) components of a version, preserving their other params. Returns
    /// the number of components changed. Logged to audit.ConfigHistory.</summary>
    private async Task<int> ApplyObservationAsync(int pvId, bool require, CancellationToken ct)
    {
        var comps = await db.Components
            .Where(c => c.PolicyVersionId == pvId && c.ComponentType == "FixedAmountValueSlab")
            .ToListAsync(ct);
        foreach (var c in comps)
        {
            var (bt, _, ot) = ParseParams(c.ParamsJson);
            var obj = new Dictionary<string, object>();
            if (bt.HasValue) obj["brandThreshold"] = bt.Value;
            obj["requireObservation"] = require ? 1 : 0;
            if (ot.HasValue) obj["obThreshold"] = ot.Value;
            var old = c.ParamsJson;
            c.ParamsJson = JsonSerializer.Serialize(obj);
            db.ConfigHistory.Add(new ConfigHistory
            {
                EntityType = "PolicyComponent", EntityId = c.ComponentId, Action = "Update",
                OldValueJson = old, NewValueJson = c.ParamsJson
            });
        }
        if (comps.Count > 0) await db.SaveChangesAsync(ct);
        return comps.Count;
    }

    // ------------------------------------------------------------- clone version -

    public async Task<ConfigWriteResult> CloneVersionAsync(int sourcePvId, CloneVersionRequest req, CancellationToken ct = default)
    {
        var src = await db.PolicyVersions.FirstOrDefaultAsync(v => v.PolicyVersionId == sourcePvId, ct);
        if (src is null) return new(false, "The version to copy was not found.");

        var nextVer = (await db.PolicyVersions.Where(v => v.PolicyId == src.PolicyId)
            .MaxAsync(v => (int?)v.VersionNo, ct) ?? 0) + 1;

        var pv = new PolicyVersion
        {
            PolicyId = src.PolicyId,
            VersionNo = nextVer,
            EffectiveFrom = req.EffectiveFrom,
            EffectiveTo = req.EffectiveTo,
            Status = "Draft",
            Notes = string.IsNullOrWhiteSpace(req.Notes) ? $"Cloned from v{src.VersionNo}." : req.Notes.Trim(),
            CreatedAt = DateTime.UtcNow,
        };
        db.PolicyVersions.Add(pv);
        await db.SaveChangesAsync(ct);   // newPvId

        await CopyVersionConfigAsync(sourcePvId, pv.PolicyVersionId, ct);

        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "PolicyVersion", EntityId = pv.PolicyVersionId, Action = "Clone",
            OldValueJson = JsonSerializer.Serialize(new { SourceVersionId = sourcePvId, SourceVersionNo = src.VersionNo }),
            NewValueJson = JsonSerializer.Serialize(new { pv.VersionNo, pv.Status })
        });
        await db.SaveChangesAsync(ct);

        return new(true, $"Created v{pv.VersionNo} as an editable Draft, copied from v{src.VersionNo}.", pv.PolicyVersionId);
    }

    // Deep-copies all config from one version into another (already-saved) version: achievement
    // scales + points, components, slab sets + slabs, rules, multipliers and focused-brand qualifiers.
    // Product / brand-family / role-group references are carried over as a baseline and stay editable.
    // The caller owns the ConfigHistory entry.
    private async Task CopyVersionConfigAsync(int sourcePvId, int targetPvId, CancellationToken ct)
    {
        // 1) Achievement scales + points
        var scaleMap = new Dictionary<int, int>();
        foreach (var s in await db.AchievementScales.Where(s => s.PolicyVersionId == sourcePvId).ToListAsync(ct))
        {
            var ns = new AchievementBonusScale { PolicyVersionId = targetPvId, Code = s.Code, Name = s.Name, CapBonusPct = s.CapBonusPct };
            db.AchievementScales.Add(ns);
            await db.SaveChangesAsync(ct);
            scaleMap[s.ScaleId] = ns.ScaleId;
            foreach (var p in await db.AchievementPoints.Where(p => p.ScaleId == s.ScaleId).ToListAsync(ct))
                db.AchievementPoints.Add(new AchievementBonusPoint { ScaleId = ns.ScaleId, AchievementPct = p.AchievementPct, BonusPct = p.BonusPct });
        }
        await db.SaveChangesAsync(ct);

        // 2) Components
        var compMap = new Dictionary<int, int>();
        var comps = await db.Components.Where(c => c.PolicyVersionId == sourcePvId).ToListAsync(ct);
        foreach (var c in comps)
        {
            var nc = new PolicyComponent
            {
                PolicyVersionId = targetPvId, Code = c.Code, Name = c.Name, ComponentType = c.ComponentType,
                RoleGroupId = c.RoleGroupId, ProductId = c.ProductId, BrandFamilyId = c.BrandFamilyId,
                AchievementScaleId = c.AchievementScaleId is int sid && scaleMap.TryGetValue(sid, out var nsid) ? nsid : null,
                SequenceNo = c.SequenceNo, IsActive = c.IsActive, ParamsJson = c.ParamsJson,
            };
            db.Components.Add(nc);
            await db.SaveChangesAsync(ct);
            compMap[c.ComponentId] = nc.ComponentId;
        }

        // 3) Slab sets + slabs
        foreach (var ss in await db.SlabSets.Where(s => s.PolicyVersionId == sourcePvId).ToListAsync(ct))
        {
            var nss = new SlabSet
            {
                PolicyVersionId = targetPvId,
                ComponentId = ss.ComponentId is int cid && compMap.TryGetValue(cid, out var ncid) ? ncid : null,
                Code = ss.Code, Name = ss.Name, SlabKind = ss.SlabKind, CalcMethod = ss.CalcMethod,
                MetricType = ss.MetricType, OutputType = ss.OutputType, Notes = ss.Notes,
            };
            db.SlabSets.Add(nss);
            await db.SaveChangesAsync(ct);
            foreach (var s in await db.Slabs.Where(x => x.SlabSetId == ss.SlabSetId).ToListAsync(ct))
                db.Slabs.Add(new Slab
                {
                    SlabSetId = nss.SlabSetId, QualifierKey = s.QualifierKey, SlabNo = s.SlabNo,
                    LowerBound = s.LowerBound, UpperBound = s.UpperBound, IsTopSlab = s.IsTopSlab,
                    OutputValue = s.OutputValue, TopBaseThreshold = s.TopBaseThreshold, Label = s.Label,
                });
        }
        await db.SaveChangesAsync(ct);

        // 4) Rules
        foreach (var r in await db.Rules.Where(x => x.PolicyVersionId == sourcePvId).ToListAsync(ct))
            db.Rules.Add(new RuleDef
            {
                PolicyVersionId = targetPvId,
                ComponentId = r.ComponentId is int cid && compMap.TryGetValue(cid, out var ncid) ? ncid : null,
                RuleType = r.RuleType, RuleScope = r.RuleScope, MetricCode = r.MetricCode, Operator = r.Operator,
                ThresholdNumeric = r.ThresholdNumeric, ThresholdText = r.ThresholdText, Effect = r.Effect,
                SequenceNo = r.SequenceNo, Description = r.Description, ParamsJson = r.ParamsJson,
            });

        // 5) Multipliers
        foreach (var m in await db.Multipliers.Where(x => x.PolicyVersionId == sourcePvId).ToListAsync(ct))
            db.Multipliers.Add(new Multiplier
            {
                PolicyVersionId = targetPvId, Code = m.Code, Name = m.Name,
                AppliesToRoleGroupId = m.AppliesToRoleGroupId, Condition = m.Condition, Factor = m.Factor,
                DivideByReportingCount = m.DivideByReportingCount, ComponentTypeFilter = m.ComponentTypeFilter,
            });

        // 6) Focused-brand qualifiers (component-scoped)
        var srcCompIds = comps.Select(c => c.ComponentId).ToHashSet();
        foreach (var q in await db.FocusedBrandQualifiers.Where(x => srcCompIds.Contains(x.ComponentId)).ToListAsync(ct))
            if (compMap.TryGetValue(q.ComponentId, out var ncid))
                db.FocusedBrandQualifiers.Add(new FocusedBrandQualifier
                {
                    ComponentId = ncid, BrandFamilyId = q.BrandFamilyId,
                    ThresholdMetric = q.ThresholdMetric, ThresholdValue = q.ThresholdValue,
                });

        await db.SaveChangesAsync(ct);
    }

    // --------------------------------------------------------- version metadata --

    public async Task<ConfigWriteResult> UpdateVersionMetaAsync(int pvId, UpdateVersionMetaRequest req, CancellationToken ct = default)
    {
        var pv = await db.PolicyVersions.FirstOrDefaultAsync(v => v.PolicyVersionId == pvId, ct);
        if (pv is null) return new(false, "Version not found.");
        // Editable on any version status (per policy owner's choice); changes are logged to audit.ConfigHistory.
        if (req.EffectiveTo is DateOnly to && to < req.EffectiveFrom)
            return new(false, "The 'effective to' date can't be before the 'effective from' date.");

        var old = JsonSerializer.Serialize(new { pv.EffectiveFrom, pv.EffectiveTo, pv.Notes });
        pv.EffectiveFrom = req.EffectiveFrom;
        pv.EffectiveTo = req.EffectiveTo;
        pv.Notes = string.IsNullOrWhiteSpace(req.Notes) ? null : req.Notes.Trim();
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "PolicyVersion", EntityId = pvId, Action = "Update",
            OldValueJson = old, NewValueJson = JsonSerializer.Serialize(new { pv.EffectiveFrom, pv.EffectiveTo, pv.Notes })
        });
        await db.SaveChangesAsync(ct);
        return new(true, "Version details saved.");
    }

    // Allowed lifecycle transitions.
    private static readonly Dictionary<string, string[]> StatusTransitions = new()
    {
        ["Draft"] = new[] { "Approved" },
        ["Approved"] = new[] { "Active", "Draft" },
        ["Active"] = new[] { "Archived" },
        ["Archived"] = Array.Empty<string>(),
    };

    public async Task<ConfigWriteResult> SetVersionStatusAsync(int pvId, SetVersionStatusRequest req, CancellationToken ct = default)
    {
        var pv = await db.PolicyVersions.FirstOrDefaultAsync(v => v.PolicyVersionId == pvId, ct);
        if (pv is null) return new(false, "Version not found.");

        var target = req.Status?.Trim() ?? "";
        if (!StatusTransitions.TryGetValue(pv.Status, out var allowed) || !allowed.Contains(target))
            return new(false, $"Can't move a {pv.Status} version to {target}.");

        var old = pv.Status;
        pv.Status = target;
        if (target == "Approved")
        {
            pv.ApprovedBy = string.IsNullOrWhiteSpace(req.ApprovedBy) ? "—" : req.ApprovedBy.Trim();
            pv.ApprovedAt = DateTime.UtcNow;
        }
        else if (target == "Draft")
        {
            pv.ApprovedBy = null; pv.ApprovedAt = null;
        }

        // Only one Active version per policy: archive any sibling that is currently Active.
        var archivedSiblings = 0;
        if (target == "Active")
        {
            var siblings = await db.PolicyVersions
                .Where(v => v.PolicyId == pv.PolicyId && v.PolicyVersionId != pvId && v.Status == "Active")
                .ToListAsync(ct);
            foreach (var s in siblings)
            {
                s.Status = "Archived";
                db.ConfigHistory.Add(new ConfigHistory
                {
                    EntityType = "PolicyVersion", EntityId = s.PolicyVersionId, Action = "Update",
                    OldValueJson = "{\"Status\":\"Active\"}", NewValueJson = "{\"Status\":\"Archived\"}"
                });
            }
            archivedSiblings = siblings.Count;
        }

        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "PolicyVersion", EntityId = pvId, Action = "Update",
            OldValueJson = $"{{\"Status\":\"{old}\"}}", NewValueJson = $"{{\"Status\":\"{target}\"}}"
        });
        await db.SaveChangesAsync(ct);

        var extra = archivedSiblings > 0 ? $" The previously active version was archived." : "";
        return new(true, $"Version is now {target}.{extra}");
    }

    public async Task<ConfigWriteResult> DeleteVersionAsync(int pvId, CancellationToken ct = default)
    {
        var pv = await db.PolicyVersions.FirstOrDefaultAsync(v => v.PolicyVersionId == pvId, ct);
        if (pv is null) return new(false, "Version not found.");
        // Only Draft versions can be deleted — Approved/Active/Archived may have paid people, so they're kept.
        if (pv.Status != "Draft")
            return new(false, $"Only Draft versions can be deleted (this one is {pv.Status}). Archive it instead.");

        var policyId = pv.PolicyId;
        var versionNo = pv.VersionNo;
        var runCount = await db.Runs.CountAsync(r => r.PolicyVersionId == pvId, ct);

        // If this is the policy's only version, the empty policy shell goes too.
        var siblingsLeft = await db.PolicyVersions.CountAsync(v => v.PolicyId == policyId && v.PolicyVersionId != pvId, ct);
        var deleteEmptyPolicy = siblingsLeft == 0;

        // All FKs are RESTRICT (no cascade in the DB), so delete strictly child → parent, as
        // set-based ExecuteDelete statements inside one transaction. The runs made from this draft
        // (and their results/detail/log rows) are removed too, so nothing is left orphaned.
        var runIds = db.Runs.Where(r => r.PolicyVersionId == pvId).Select(r => r.RunId);
        var resultIds = db.Results.Where(r => runIds.Contains(r.RunId)).Select(r => r.ResultId);
        var compIds = db.Components.Where(c => c.PolicyVersionId == pvId).Select(c => c.ComponentId);
        var setIds = db.SlabSets.Where(s => s.PolicyVersionId == pvId).Select(s => s.SlabSetId);
        var scaleIds = db.AchievementScales.Where(s => s.PolicyVersionId == pvId).Select(s => s.ScaleId);

        var strategy = db.Database.CreateExecutionStrategy();
        await strategy.ExecuteAsync(async () =>
        {
            await using var tx = await db.Database.BeginTransactionAsync(ct);

            // 1) Run artefacts (log → detail → result → run).
            await db.ExecutionLogs
                .Where(l => (l.RunId != null && runIds.Contains(l.RunId.Value))
                         || (l.ResultId != null && resultIds.Contains(l.ResultId.Value)))
                .ExecuteDeleteAsync(ct);
            await db.ResultDetails.Where(d => resultIds.Contains(d.ResultId)).ExecuteDeleteAsync(ct);
            await db.Results.Where(r => runIds.Contains(r.RunId)).ExecuteDeleteAsync(ct);
            await db.Runs.Where(r => r.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);

            // 2) Version config (FBQ/slabs/sets/rules/multipliers → components → points/scales).
            await db.FocusedBrandQualifiers.Where(q => compIds.Contains(q.ComponentId)).ExecuteDeleteAsync(ct);
            await db.Slabs.Where(s => setIds.Contains(s.SlabSetId)).ExecuteDeleteAsync(ct);
            await db.SlabSets.Where(s => s.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);
            await db.Rules.Where(r => r.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);
            await db.Multipliers.Where(m => m.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);
            await db.Components.Where(c => c.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);   // before scales (Component → Scale FK)
            await db.AchievementPoints.Where(p => scaleIds.Contains(p.ScaleId)).ExecuteDeleteAsync(ct);
            await db.AchievementScales.Where(s => s.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);

            // 3) The version itself, and the empty policy shell if nothing else is left.
            await db.PolicyVersions.Where(v => v.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);
            if (deleteEmptyPolicy)
                await db.Policies.Where(p => p.PolicyId == policyId).ExecuteDeleteAsync(ct);

            // 4) Audit row for the deletion.
            db.ConfigHistory.Add(new ConfigHistory
            {
                EntityType = "PolicyVersion", EntityId = pvId, Action = "Delete",
                OldValueJson = JsonSerializer.Serialize(new { PolicyId = policyId, VersionNo = versionNo, Status = "Draft", RunsDeleted = runCount, DeletedEmptyPolicy = deleteEmptyPolicy })
            });
            await db.SaveChangesAsync(ct);

            await tx.CommitAsync(ct);
        });

        var runNote = runCount > 0 ? $" {runCount} run(s) made from it were also removed." : "";
        var policyNote = deleteEmptyPolicy ? " The now-empty policy was removed too." : "";
        return new(true, $"Draft v{versionNo} deleted.{runNote}{policyNote}");
    }

    // ------------------------------------------------------------- slab CRUD -----

    private async Task<(bool ok, string status, string msg)> SlabVersionStatusAsync(int slabSetId, CancellationToken ct)
    {
        var status = await (from ss in db.SlabSets
                            join pv in db.PolicyVersions on ss.PolicyVersionId equals pv.PolicyVersionId
                            where ss.SlabSetId == slabSetId
                            select pv.Status).FirstOrDefaultAsync(ct);
        return status is null ? (false, "", "Slab set not found.") : (true, status, "");
    }

    public async Task<ConfigWriteResult> AddSlabAsync(int slabSetId, SlabInput input, CancellationToken ct = default)
    {
        var (ok, _, msg) = await SlabVersionStatusAsync(slabSetId, ct);
        if (!ok) return new(false, msg);
        // Rows editable on any version status (per policy owner's choice); the change is logged to audit.ConfigHistory below.

        var qk = string.IsNullOrWhiteSpace(input.QualifierKey) ? null : input.QualifierKey.Trim();
        if (await db.Slabs.AnyAsync(s => s.SlabSetId == slabSetId && s.QualifierKey == qk && s.SlabNo == input.SlabNo, ct))
            return new(false, $"Row #{input.SlabNo}{(qk is null ? "" : $" for {qk}")} already exists in this table.");
        if (input.UpperBound is decimal ub && ub < input.LowerBound)
            return new(false, "The upper bound can't be below the lower bound.");

        var slab = new Slab
        {
            SlabSetId = slabSetId, QualifierKey = qk, SlabNo = input.SlabNo,
            LowerBound = input.LowerBound, UpperBound = input.UpperBound, IsTopSlab = input.IsTopSlab,
            OutputValue = input.OutputValue, TopBaseThreshold = input.TopBaseThreshold,
            Label = string.IsNullOrWhiteSpace(input.Label) ? null : input.Label.Trim(),
        };
        db.Slabs.Add(slab);
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "Slab", EntityId = null, Action = "Create",
            NewValueJson = JsonSerializer.Serialize(new { slab.SlabSetId, slab.SlabNo, slab.LowerBound, slab.UpperBound, slab.OutputValue })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Row #{slab.SlabNo} added.", slab.SlabId);
    }

    public async Task<ConfigWriteResult> UpdateSlabAsync(int slabId, SlabInput input, CancellationToken ct = default)
    {
        var slab = await db.Slabs.FirstOrDefaultAsync(s => s.SlabId == slabId, ct);
        if (slab is null) return new(false, "Row not found.");
        if (input.UpperBound is decimal ub && ub < input.LowerBound)
            return new(false, "The upper bound can't be below the lower bound.");

        var qk = string.IsNullOrWhiteSpace(input.QualifierKey) ? null : input.QualifierKey.Trim();
        if (await db.Slabs.AnyAsync(s => s.SlabSetId == slab.SlabSetId && s.SlabId != slabId
                                      && s.QualifierKey == qk && s.SlabNo == input.SlabNo, ct))
            return new(false, $"Another row already uses #{input.SlabNo}{(qk is null ? "" : $" for {qk}")}.");

        var old = JsonSerializer.Serialize(new { slab.QualifierKey, slab.SlabNo, slab.LowerBound, slab.UpperBound, slab.IsTopSlab, slab.OutputValue, slab.TopBaseThreshold, slab.Label });
        slab.QualifierKey = qk; slab.SlabNo = input.SlabNo;
        slab.LowerBound = input.LowerBound; slab.UpperBound = input.UpperBound; slab.IsTopSlab = input.IsTopSlab;
        slab.OutputValue = input.OutputValue; slab.TopBaseThreshold = input.TopBaseThreshold;
        slab.Label = string.IsNullOrWhiteSpace(input.Label) ? null : input.Label.Trim();
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "Slab", EntityId = slabId, Action = "Update",
            OldValueJson = old, NewValueJson = JsonSerializer.Serialize(new { slab.QualifierKey, slab.SlabNo, slab.LowerBound, slab.UpperBound, slab.IsTopSlab, slab.OutputValue, slab.TopBaseThreshold, slab.Label })
        });
        await db.SaveChangesAsync(ct);
        return new(true, "Row saved. Re-run the policy to see the effect.", slabId);
    }

    public async Task<ConfigWriteResult> DeleteSlabAsync(int slabId, CancellationToken ct = default)
    {
        var slab = await db.Slabs.FirstOrDefaultAsync(s => s.SlabId == slabId, ct);
        if (slab is null) return new(false, "Row not found.");
        // Rows deletable on any version status (per policy owner's choice); the deletion is logged to audit.ConfigHistory below.

        db.Slabs.Remove(slab);
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "Slab", EntityId = slabId, Action = "Delete",
            OldValueJson = JsonSerializer.Serialize(new { slab.SlabSetId, slab.SlabNo, slab.LowerBound, slab.UpperBound, slab.OutputValue })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Row #{slab.SlabNo} deleted.");
    }

    // ------------------------------------- component / slab-set / rule editors --

    private static readonly IReadOnlyList<OptionDto> ComponentTypeOptions = new List<OptionDto>
    {
        new("FixedAmountValueSlab", "Flat PKR amount by value-achievement band and tier (MDL quantitative)."),
        new("QualitativeUCC", "Qualitative reward driven by Unique Chemist Count growth (GOLQ)."),
        new("PerPackUnitSlab", "Per-pack PKR rate chosen from a units-sold ladder (MDM / Knights)."),
        new("BrandValueFixed", "Fixed PKR amount for one brand when its value achievement is in range."),
        new("BottomLineReward", "Team bottom-line reward."),
        new("AchievementBandPerPack", "Per-pack PKR rate chosen by value-achievement band and designation (AG2)."),
        new("TeamUnitLadderEarning", "Sales-unit ladder earning shared up the team: TM keeps a share of their own, FM/SM-HOS roll up their team (AG2 Musidin Brand)."),
    };
    private static readonly IReadOnlyList<OptionDto> SlabKindOptions = new List<OptionDto>
    {
        new("FixedAmountByAchievementBand", "Rows are achievement bands; each pays a flat amount."),
        new("PerUnitByUnitBand", "Rows are unit bands; each sets a per-pack rate."),
        new("FixedAmountByValueRange", "Rows are value-achievement ranges; each pays a flat amount."),
        new("PerPackByAchievementBand", "Rows are value-achievement bands per designation; each sets a per-pack rate."),
        new("TeamUnitLadder", "LADDER rows set PKR/unit by Sales-Unit band; role rows set each designation's share of the laddered base."),
    };
    private static readonly IReadOnlyList<OptionDto> CalcMethodOptions = new List<OptionDto>
    {
        new("LookupFixedAmount", "Find the matching row and pay its amount."),
        new("WholeQtyAtAchievedSlab", "Apply the achieved row's rate to the whole quantity."),
        new("CumulativeMarginal", "Pay each band's rate on the units that fall in that band."),
        new("PerPackByBandRate", "Pick the per-pack rate for the achieved band & designation, then multiply by units."),
        new("UnitLadderRollup", "Ladder each TM's Sales Units to a base, then pay each designation its share (TM own, FM/SM-HOS their team)."),
    };
    private static readonly IReadOnlyList<OptionDto> MetricTypeOptions = new List<OptionDto>
    {
        new("PortfolioAchievementPct", "Overall value achievement as a percentage of target."),
        new("Units", "Total packs / units sold."),
        new("BrandValueAchievementPct", "A single brand's value achievement percentage."),
        new("SalesUnit", "The employee's Sales Unit figure driving the team earning ladder."),
    };
    private static readonly IReadOnlyList<OptionDto> OutputTypeOptions = new List<OptionDto>
    {
        new("Amount", "Each row pays a flat PKR amount."),
        new("PerPackRate", "Each row pays a PKR rate per pack."),
        new("TeamEarning", "Rows define a Sales-Unit ladder and designation shares for a team earning."),
    };
    private static readonly IReadOnlyList<OptionDto> RuleTypeOptions = new List<OptionDto>
    {
        new("Eligibility", "Must be met to earn anything."),
        new("Disqualification", "If met, removes earning."),
        new("Deduction", "Reduces the payout by a configured amount (e.g. SFE/coverage, payroll)."),
        new("ObservationMonth", "Performance must hold in the month after the period."),
        new("QualitativeGate", "A qualitative threshold (e.g. UCC) that must pass."),
        new("DiscountCap", "Caps earning when discount exceeds a limit."),
        new("GrowthGate", "Requires growth over a prior period."),
    };
    private static readonly IReadOnlyList<OptionDto> RuleScopeOptions = new List<OptionDto>
    {
        new("Portfolio", "Applies to the whole portfolio."),
        new("FocusedBrand", "Applies to focused brands."),
        new("Brand", "Applies to a single brand."),
        new("Employee", "Applies to the employee overall."),
    };
    private static readonly IReadOnlyList<OptionDto> OperatorOptions = new List<OptionDto>
    {
        new(">=", "at least"), new("<=", "at most"), new(">", "greater than"),
        new("<", "less than"), new("=", "equal to"), new("!=", "not equal to"),
    };
    private static readonly IReadOnlyList<OptionDto> EffectOptions = new List<OptionDto>
    {
        new("GateContinue", "Must pass to keep earning."),
        new("DisqualifyAll", "Removes the whole payout."),
        new("DisqualifyComponent", "Removes only this component's payout."),
        new("DeductAmount", "Deducts a per-employee amount (SFE/coverage, payroll) from the payout."),
    };

    private static readonly HashSet<string> ComponentTypeCodes = ComponentTypeOptions.Select(o => o.Code).ToHashSet();
    private static readonly HashSet<string> SlabKindCodes = SlabKindOptions.Select(o => o.Code).ToHashSet();
    private static readonly HashSet<string> CalcMethodCodes = CalcMethodOptions.Select(o => o.Code).ToHashSet();
    private static readonly HashSet<string> MetricTypeCodes = MetricTypeOptions.Select(o => o.Code).ToHashSet();
    private static readonly HashSet<string> OutputTypeCodes = OutputTypeOptions.Select(o => o.Code).ToHashSet();
    private static readonly HashSet<string> RuleTypeCodes = RuleTypeOptions.Select(o => o.Code).ToHashSet();
    private static readonly HashSet<string> RuleScopeCodes = RuleScopeOptions.Select(o => o.Code).ToHashSet();
    private static readonly HashSet<string> OperatorCodes = OperatorOptions.Select(o => o.Code).ToHashSet();
    private static readonly HashSet<string> EffectCodes = EffectOptions.Select(o => o.Code).ToHashSet();

    // Resolves a version's status and owning company in one trip.
    private async Task<(bool found, string status, int companyId)> VersionInfoAsync(int pvId, CancellationToken ct) =>
        await (from pv in db.PolicyVersions
               join pol in db.Policies on pv.PolicyId equals pol.PolicyId
               where pv.PolicyVersionId == pvId
               select new { pv.Status, pol.CompanyId }).FirstOrDefaultAsync(ct) is { } x
            ? (true, x.Status, x.CompanyId) : (false, "", 0);

    public async Task<BuilderLookupsDto?> GetBuilderLookupsAsync(int pvId, CancellationToken ct = default)
    {
        var (found, _, companyId) = await VersionInfoAsync(pvId, ct);
        if (!found) return null;

        var roleGroups = await db.RoleGroups.Where(r => r.CompanyId == companyId).OrderBy(r => r.Code)
            .Select(r => new NamedRefDto(r.RoleGroupId, r.Code, r.Name)).ToListAsync(ct);
        var products = await (from p in db.Products
                              join b in db.BusinessUnits on p.BusinessUnitId equals b.BusinessUnitId
                              where b.CompanyId == companyId
                              orderby p.Code
                              select new NamedRefDto(p.ProductId, p.Code, p.Name)).ToListAsync(ct);
        var brands = await (from bf in db.BrandFamilies
                            join b in db.BusinessUnits on bf.BusinessUnitId equals b.BusinessUnitId
                            where b.CompanyId == companyId
                            orderby bf.Code
                            select new NamedRefDto(bf.BrandFamilyId, bf.Code, bf.Name)).ToListAsync(ct);

        return new BuilderLookupsDto(ComponentTypeOptions, SlabKindOptions, CalcMethodOptions, MetricTypeOptions,
            OutputTypeOptions, RuleTypeOptions, RuleScopeOptions, OperatorOptions, EffectOptions,
            roleGroups, products, brands);
    }

    public async Task<ConfigWriteResult> AddComponentAsync(int pvId, ComponentInput r, CancellationToken ct = default)
    {
        var (found, _, _) = await VersionInfoAsync(pvId, ct);
        if (!found) return new(false, "Version not found.");
        // Components addable on any version status (per policy owner's choice); the change is logged to audit.ConfigHistory below.
        if (string.IsNullOrWhiteSpace(r.Code)) return new(false, "A component code is required.");
        if (string.IsNullOrWhiteSpace(r.Name)) return new(false, "A component name is required.");
        if (!ComponentTypeCodes.Contains(r.ComponentType)) return new(false, "Choose a component type.");

        var code = r.Code.Trim();
        if (await db.Components.AnyAsync(c => c.PolicyVersionId == pvId && c.Code == code, ct))
            return new(false, $"A component with code '{code}' already exists in this version.");

        var c = new PolicyComponent
        {
            PolicyVersionId = pvId, Code = code, Name = r.Name.Trim(), ComponentType = r.ComponentType,
            RoleGroupId = r.RoleGroupId, ProductId = r.ProductId, BrandFamilyId = r.BrandFamilyId,
            SequenceNo = r.SequenceNo <= 0 ? 1 : r.SequenceNo, IsActive = r.IsActive,
        };
        db.Components.Add(c);
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "PolicyComponent", EntityId = null, Action = "Create",
            NewValueJson = JsonSerializer.Serialize(new { c.PolicyVersionId, c.Code, c.ComponentType })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Component '{c.Name}' added. Add a slab set to give it a rate table.", c.ComponentId);
    }

    public async Task<ConfigWriteResult> UpdateComponentAsync(int componentId, ComponentInput r, CancellationToken ct = default)
    {
        var c = await db.Components.FirstOrDefaultAsync(x => x.ComponentId == componentId, ct);
        if (c is null) return new(false, "Component not found.");
        // Components editable on any version status (per policy owner's choice); the change is logged to audit.ConfigHistory below.
        if (string.IsNullOrWhiteSpace(r.Name)) return new(false, "A component name is required.");
        if (!ComponentTypeCodes.Contains(r.ComponentType)) return new(false, "Choose a component type.");

        var code = string.IsNullOrWhiteSpace(r.Code) ? c.Code : r.Code.Trim();
        if (code != c.Code && await db.Components.AnyAsync(x => x.PolicyVersionId == c.PolicyVersionId && x.Code == code && x.ComponentId != componentId, ct))
            return new(false, $"Another component already uses code '{code}'.");

        var old = JsonSerializer.Serialize(new { c.Code, c.Name, c.ComponentType, c.RoleGroupId, c.ProductId, c.BrandFamilyId, c.SequenceNo, c.IsActive });
        c.Code = code; c.Name = r.Name.Trim(); c.ComponentType = r.ComponentType;
        c.RoleGroupId = r.RoleGroupId; c.ProductId = r.ProductId; c.BrandFamilyId = r.BrandFamilyId;
        c.SequenceNo = r.SequenceNo <= 0 ? 1 : r.SequenceNo; c.IsActive = r.IsActive;
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "PolicyComponent", EntityId = componentId, Action = "Update",
            OldValueJson = old, NewValueJson = JsonSerializer.Serialize(new { c.Code, c.Name, c.ComponentType, c.RoleGroupId, c.ProductId, c.BrandFamilyId, c.SequenceNo, c.IsActive })
        });
        await db.SaveChangesAsync(ct);
        return new(true, "Component saved.", componentId);
    }

    public async Task<ConfigWriteResult> DeleteComponentAsync(int componentId, CancellationToken ct = default)
    {
        var c = await db.Components.FirstOrDefaultAsync(x => x.ComponentId == componentId, ct);
        if (c is null) return new(false, "Component not found.");
        // Components deletable on any version status (per policy owner's choice); the deletion is logged to audit.ConfigHistory below.

        // All DB FKs are RESTRICT (no ON DELETE CASCADE), and these POCO entities don't map the
        // relationships, so EF can't order the deletes itself. Delete strictly child -> parent with
        // set-based ExecuteDeleteAsync inside one transaction (execution strategy because EF retry is on).
        var code = c.Code;
        var name = c.Name;
        var compType = c.ComponentType;
        var setIds = db.SlabSets.Where(s => s.ComponentId == componentId).Select(s => s.SlabSetId);

        var strategy = db.Database.CreateExecutionStrategy();
        await strategy.ExecuteAsync(async () =>
        {
            await using var tx = await db.Database.BeginTransactionAsync(ct);
            // Completed runs keep their stored results: detach their detail rows from this component
            // (CalculationResultDetail.ComponentId is nullable, FK_Det_Comp) instead of deleting them.
            await db.ResultDetails.Where(d => d.ComponentId == componentId)
                .ExecuteUpdateAsync(s => s.SetProperty(d => d.ComponentId, (int?)null), ct);
            await db.Slabs.Where(s => setIds.Contains(s.SlabSetId)).ExecuteDeleteAsync(ct);
            await db.SlabSets.Where(s => s.ComponentId == componentId).ExecuteDeleteAsync(ct);
            await db.FocusedBrandQualifiers.Where(q => q.ComponentId == componentId).ExecuteDeleteAsync(ct);
            await db.Rules.Where(x => x.ComponentId == componentId).ExecuteDeleteAsync(ct);
            await db.Components.Where(x => x.ComponentId == componentId).ExecuteDeleteAsync(ct);
            db.ConfigHistory.Add(new ConfigHistory
            {
                EntityType = "PolicyComponent", EntityId = componentId, Action = "Delete",
                OldValueJson = JsonSerializer.Serialize(new { Code = code, ComponentType = compType })
            });
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);
        });
        return new(true, $"Component '{name}' and its slab tables were deleted.");
    }

    public async Task<ConfigWriteResult> AddSlabSetAsync(int pvId, SlabSetInput r, CancellationToken ct = default)
    {
        var (found, _, _) = await VersionInfoAsync(pvId, ct);
        if (!found) return new(false, "Version not found.");
        // Slab tables addable on any version status (per policy owner's choice); the change is logged to audit.ConfigHistory below.
        if (string.IsNullOrWhiteSpace(r.Code)) return new(false, "A slab-table code is required.");
        if (string.IsNullOrWhiteSpace(r.Name)) return new(false, "A slab-table name is required.");
        if (!SlabKindCodes.Contains(r.SlabKind)) return new(false, "Choose a slab kind.");
        if (!CalcMethodCodes.Contains(r.CalcMethod)) return new(false, "Choose a calculation method.");
        if (!MetricTypeCodes.Contains(r.MetricType)) return new(false, "Choose a metric.");
        if (!OutputTypeCodes.Contains(r.OutputType)) return new(false, "Choose an output type.");

        var code = r.Code.Trim();
        if (await db.SlabSets.AnyAsync(s => s.PolicyVersionId == pvId && s.Code == code, ct))
            return new(false, $"A slab table with code '{code}' already exists in this version.");
        if (r.ComponentId is int cid && !await db.Components.AnyAsync(c => c.ComponentId == cid && c.PolicyVersionId == pvId, ct))
            return new(false, "The chosen component is not in this version.");

        var ss = new SlabSet
        {
            PolicyVersionId = pvId, ComponentId = r.ComponentId, Code = code, Name = r.Name.Trim(),
            SlabKind = r.SlabKind, CalcMethod = r.CalcMethod, MetricType = r.MetricType, OutputType = r.OutputType,
            Notes = string.IsNullOrWhiteSpace(r.Notes) ? null : r.Notes.Trim(),
        };
        db.SlabSets.Add(ss);
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "SlabSet", EntityId = null, Action = "Create",
            NewValueJson = JsonSerializer.Serialize(new { ss.PolicyVersionId, ss.ComponentId, ss.Code, ss.SlabKind })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Slab table '{ss.Name}' added. Now add its rows.", ss.SlabSetId);
    }

    public async Task<ConfigWriteResult> DeleteSlabSetAsync(int slabSetId, CancellationToken ct = default)
    {
        var ss = await db.SlabSets.FirstOrDefaultAsync(s => s.SlabSetId == slabSetId, ct);
        if (ss is null) return new(false, "Slab table not found.");
        // Slab tables deletable on any version status (per policy owner's choice); the deletion is logged to audit.ConfigHistory below.

        db.Slabs.RemoveRange(db.Slabs.Where(s => s.SlabSetId == slabSetId));
        db.SlabSets.Remove(ss);
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "SlabSet", EntityId = slabSetId, Action = "Delete",
            OldValueJson = JsonSerializer.Serialize(new { ss.Code, ss.SlabKind })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Slab table '{ss.Name}' and its rows were deleted.");
    }

    private ConfigWriteResult? ValidateRule(RuleInput r)
    {
        if (!RuleTypeCodes.Contains(r.RuleType)) return new(false, "Choose a rule type.");
        if (!RuleScopeCodes.Contains(r.RuleScope)) return new(false, "Choose a scope.");
        if (!OperatorCodes.Contains(r.Operator)) return new(false, "Choose an operator.");
        if (!EffectCodes.Contains(r.Effect)) return new(false, "Choose an effect.");
        if (string.IsNullOrWhiteSpace(r.MetricCode)) return new(false, "A metric code is required.");
        return null;
    }

    public async Task<ConfigWriteResult> AddRuleAsync(int pvId, RuleInput r, CancellationToken ct = default)
    {
        var (found, _, _) = await VersionInfoAsync(pvId, ct);
        if (!found) return new(false, "Version not found.");
        // Rules are editable on any version status (per policy owner's choice); every change is logged to audit.ConfigHistory below.
        if (ValidateRule(r) is { } bad) return bad;
        if (r.ComponentId is int cid && !await db.Components.AnyAsync(c => c.ComponentId == cid && c.PolicyVersionId == pvId, ct))
            return new(false, "The chosen component is not in this version.");

        var rule = new RuleDef
        {
            PolicyVersionId = pvId, ComponentId = r.ComponentId, RuleType = r.RuleType, RuleScope = r.RuleScope,
            MetricCode = r.MetricCode.Trim(), Operator = r.Operator, ThresholdNumeric = r.ThresholdNumeric,
            ThresholdText = string.IsNullOrWhiteSpace(r.ThresholdText) ? null : r.ThresholdText.Trim(),
            Effect = r.Effect, SequenceNo = r.SequenceNo <= 0 ? 1 : r.SequenceNo,
            Description = string.IsNullOrWhiteSpace(r.Description) ? null : r.Description.Trim(),
        };
        db.Rules.Add(rule);
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "RuleDef", EntityId = null, Action = "Create",
            NewValueJson = JsonSerializer.Serialize(new { rule.PolicyVersionId, rule.RuleType, rule.MetricCode, rule.Operator, rule.ThresholdNumeric })
        });
        await db.SaveChangesAsync(ct);
        return new(true, "Rule added.", rule.RuleId);
    }

    public async Task<ConfigWriteResult> UpdateRuleAsync(int ruleId, RuleInput r, CancellationToken ct = default)
    {
        var rule = await db.Rules.FirstOrDefaultAsync(x => x.RuleId == ruleId, ct);
        if (rule is null) return new(false, "Rule not found.");
        // Rules are editable on any version status (per policy owner's choice); the change is logged to audit.ConfigHistory below.
        if (ValidateRule(r) is { } bad) return bad;
        if (r.ComponentId is int cid && !await db.Components.AnyAsync(c => c.ComponentId == cid && c.PolicyVersionId == rule.PolicyVersionId, ct))
            return new(false, "The chosen component is not in this version.");

        var old = JsonSerializer.Serialize(new { rule.ComponentId, rule.RuleType, rule.RuleScope, rule.MetricCode, rule.Operator, rule.ThresholdNumeric, rule.ThresholdText, rule.Effect, rule.SequenceNo, rule.Description });
        rule.ComponentId = r.ComponentId; rule.RuleType = r.RuleType; rule.RuleScope = r.RuleScope;
        rule.MetricCode = r.MetricCode.Trim(); rule.Operator = r.Operator; rule.ThresholdNumeric = r.ThresholdNumeric;
        rule.ThresholdText = string.IsNullOrWhiteSpace(r.ThresholdText) ? null : r.ThresholdText.Trim();
        rule.Effect = r.Effect; rule.SequenceNo = r.SequenceNo <= 0 ? 1 : r.SequenceNo;
        rule.Description = string.IsNullOrWhiteSpace(r.Description) ? null : r.Description.Trim();
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "RuleDef", EntityId = ruleId, Action = "Update",
            OldValueJson = old, NewValueJson = JsonSerializer.Serialize(new { rule.ComponentId, rule.RuleType, rule.RuleScope, rule.MetricCode, rule.Operator, rule.ThresholdNumeric, rule.ThresholdText, rule.Effect, rule.SequenceNo, rule.Description })
        });
        await db.SaveChangesAsync(ct);
        return new(true, "Rule saved.", ruleId);
    }

    public async Task<ConfigWriteResult> DeleteRuleAsync(int ruleId, CancellationToken ct = default)
    {
        var rule = await db.Rules.FirstOrDefaultAsync(x => x.RuleId == ruleId, ct);
        if (rule is null) return new(false, "Rule not found.");
        // Rules are deletable on any version status (per policy owner's choice); the deletion is logged to audit.ConfigHistory below.

        db.Rules.Remove(rule);
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "RuleDef", EntityId = ruleId, Action = "Delete",
            OldValueJson = JsonSerializer.Serialize(new { rule.RuleType, rule.MetricCode })
        });
        await db.SaveChangesAsync(ct);
        return new(true, "Rule deleted.");
    }

    // ---------------------------------------- reference-data setup (BU/brand/product) -

    public async Task<IReadOnlyList<BusinessUnitRowDto>> ListBusinessUnitsAsync(int? companyId, CancellationToken ct = default) =>
        await db.BusinessUnits
            .Where(b => companyId == null || b.CompanyId == companyId)
            .OrderBy(b => b.Code)
            .Select(b => new BusinessUnitRowDto(b.BusinessUnitId, b.CompanyId, b.Code, b.Name, b.IsActive))
            .ToListAsync(ct);

    public async Task<ConfigWriteResult> CreateBusinessUnitAsync(CreateBusinessUnitRequest r, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(r.Code)) return new(false, "A business-unit code is required.");
        if (string.IsNullOrWhiteSpace(r.Name)) return new(false, "A business-unit name is required.");

        var company = await db.Companies.FirstOrDefaultAsync(c => c.CompanyId == r.CompanyId, ct);
        if (company is null) return new(false, "That company does not exist.");

        var code = r.Code.Trim();
        if (await db.BusinessUnits.AnyAsync(b => b.CompanyId == r.CompanyId && b.Code == code, ct))
            return new(false, $"A business unit with code '{code}' already exists for {company.Code}. Choose a different code.");

        var bu = new BusinessUnit { CompanyId = r.CompanyId, Code = code, Name = r.Name.Trim(), IsActive = r.IsActive };
        db.BusinessUnits.Add(bu);
        await db.SaveChangesAsync(ct);   // get BusinessUnitId

        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "BusinessUnit", EntityId = bu.BusinessUnitId, Action = "Create",
            NewValueJson = JsonSerializer.Serialize(new { bu.CompanyId, bu.Code, bu.Name, bu.IsActive })
        });
        await db.SaveChangesAsync(ct);

        return new(true, $"Business unit '{bu.Name}' ({bu.Code}) created.", bu.BusinessUnitId);
    }

    public async Task<IReadOnlyList<BrandFamilyDto>> GetBrandFamiliesAsync(int businessUnitId, CancellationToken ct = default) =>
        await db.BrandFamilies
            .Where(bf => bf.BusinessUnitId == businessUnitId)
            .OrderBy(bf => bf.Code)
            .Select(bf => new BrandFamilyDto(bf.BrandFamilyId, bf.BusinessUnitId, bf.Code, bf.Name, bf.IsFocused, bf.IsActive))
            .ToListAsync(ct);

    public async Task<ConfigWriteResult> CreateBrandFamilyAsync(CreateBrandFamilyRequest r, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(r.Code)) return new(false, "A brand-family code is required.");
        if (string.IsNullOrWhiteSpace(r.Name)) return new(false, "A brand-family name is required.");

        var bu = await db.BusinessUnits.FirstOrDefaultAsync(b => b.BusinessUnitId == r.BusinessUnitId, ct);
        if (bu is null) return new(false, "Choose a business unit first.");

        var code = r.Code.Trim();
        if (await db.BrandFamilies.AnyAsync(bf => bf.BusinessUnitId == r.BusinessUnitId && bf.Code == code, ct))
            return new(false, $"A brand family with code '{code}' already exists in {bu.Code}. Choose a different code.");

        var bf = new BrandFamily { BusinessUnitId = r.BusinessUnitId, Code = code, Name = r.Name.Trim(), IsFocused = r.IsFocused };
        db.BrandFamilies.Add(bf);
        await db.SaveChangesAsync(ct);   // get BrandFamilyId

        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "BrandFamily", EntityId = bf.BrandFamilyId, Action = "Create",
            NewValueJson = JsonSerializer.Serialize(new { bf.BusinessUnitId, bf.Code, bf.Name, bf.IsFocused })
        });
        await db.SaveChangesAsync(ct);

        return new(true, $"Brand family '{bf.Name}' ({bf.Code}) created.", bf.BrandFamilyId);
    }

    public async Task<IReadOnlyList<ProductDto>> GetProductsAsync(int businessUnitId, CancellationToken ct = default) =>
        await (from p in db.Products
               where p.BusinessUnitId == businessUnitId
               join bf in db.BrandFamilies on p.BrandFamilyId equals bf.BrandFamilyId into bfj
               from bf in bfj.DefaultIfEmpty()
               orderby p.Code
               select new ProductDto(p.ProductId, p.BusinessUnitId, p.BrandFamilyId,
                   bf != null ? bf.Name : null, p.Code, p.Name, p.IsFocusedBrand, p.IsNewLaunch,
                   p.SourceGrpId, p.SourcePrdId, p.IsActive))
            .ToListAsync(ct);

    public async Task<ConfigWriteResult> CreateProductAsync(CreateProductRequest r, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(r.Code)) return new(false, "A product code is required.");
        if (string.IsNullOrWhiteSpace(r.Name)) return new(false, "A product name is required.");

        var bu = await db.BusinessUnits.FirstOrDefaultAsync(b => b.BusinessUnitId == r.BusinessUnitId, ct);
        if (bu is null) return new(false, "Choose a business unit first.");

        if (r.BrandFamilyId is int bfId &&
            !await db.BrandFamilies.AnyAsync(bf => bf.BrandFamilyId == bfId && bf.BusinessUnitId == r.BusinessUnitId, ct))
            return new(false, "The selected brand family does not belong to that business unit.");

        var code = r.Code.Trim();
        if (await db.Products.AnyAsync(p => p.BusinessUnitId == r.BusinessUnitId && p.Code == code, ct))
            return new(false, $"A product with code '{code}' already exists in {bu.Code}. Choose a different code.");

        var p = new Product
        {
            BusinessUnitId = r.BusinessUnitId, BrandFamilyId = r.BrandFamilyId,
            Code = code, Name = r.Name.Trim(), IsFocusedBrand = r.IsFocusedBrand, IsNewLaunch = r.IsNewLaunch,
            SourceGrpId = Norm(r.SourceGrpId), SourcePrdId = Norm(r.SourcePrdId),
        };
        db.Products.Add(p);
        await db.SaveChangesAsync(ct);   // get ProductId

        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "Product", EntityId = p.ProductId, Action = "Create",
            NewValueJson = JsonSerializer.Serialize(new { p.BusinessUnitId, p.BrandFamilyId, p.Code, p.Name, p.IsFocusedBrand, p.IsNewLaunch, p.SourceGrpId, p.SourcePrdId })
        });
        await db.SaveChangesAsync(ct);

        return new(true, $"Product '{p.Name}' ({p.Code}) created.", p.ProductId);
    }

    // Normalise an optional source-id string: trim; empty/whitespace -> null.
    private static string? Norm(string? s) => string.IsNullOrWhiteSpace(s) ? null : s.Trim();

    // -------------------------------------------- reference-data maintenance (edit / activate / import) -
    // Soft-activation only (never hard delete) so FK-referenced history stays intact; every change is
    // logged to audit.ConfigHistory. Deactivated rows are excluded from FUTURE calcs by the SQL layer
    // (transform #prd/#fprd + engine IsActive filters); past runs keep their audit.RunReferenceSnapshot.

    public async Task<ConfigWriteResult> UpdateBusinessUnitAsync(int id, UpdateBusinessUnitRequest r, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(r.Name)) return new(false, "A business-unit name is required.");
        var bu = await db.BusinessUnits.FirstOrDefaultAsync(b => b.BusinessUnitId == id, ct);
        if (bu is null) return new(false, "That business unit no longer exists.");

        var old = new { bu.Name, bu.IsActive };
        bu.Name = r.Name.Trim(); bu.IsActive = r.IsActive;
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "BusinessUnit", EntityId = bu.BusinessUnitId, Action = "Update",
            OldValueJson = JsonSerializer.Serialize(old),
            NewValueJson = JsonSerializer.Serialize(new { bu.Name, bu.IsActive })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Business unit '{bu.Code}' updated.", bu.BusinessUnitId);
    }

    public async Task<ConfigWriteResult> UpdateBrandFamilyAsync(int id, UpdateBrandFamilyRequest r, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(r.Name)) return new(false, "A brand-family name is required.");
        var bf = await db.BrandFamilies.FirstOrDefaultAsync(x => x.BrandFamilyId == id, ct);
        if (bf is null) return new(false, "That brand family no longer exists.");

        var old = new { bf.Name, bf.IsFocused, bf.IsActive };
        bf.Name = r.Name.Trim(); bf.IsFocused = r.IsFocused; bf.IsActive = r.IsActive;
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "BrandFamily", EntityId = bf.BrandFamilyId, Action = "Update",
            OldValueJson = JsonSerializer.Serialize(old),
            NewValueJson = JsonSerializer.Serialize(new { bf.Name, bf.IsFocused, bf.IsActive })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Brand family '{bf.Code}' updated.", bf.BrandFamilyId);
    }

    public async Task<ConfigWriteResult> UpdateProductAsync(int id, UpdateProductRequest r, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(r.Name)) return new(false, "A product name is required.");
        var p = await db.Products.FirstOrDefaultAsync(x => x.ProductId == id, ct);
        if (p is null) return new(false, "That product no longer exists.");

        if (r.BrandFamilyId is int bfId &&
            !await db.BrandFamilies.AnyAsync(bf => bf.BrandFamilyId == bfId && bf.BusinessUnitId == p.BusinessUnitId, ct))
            return new(false, "The selected brand family does not belong to that business unit.");

        var old = new { p.BrandFamilyId, p.Name, p.IsFocusedBrand, p.IsNewLaunch, p.IsActive, p.SourceGrpId, p.SourcePrdId };
        p.BrandFamilyId = r.BrandFamilyId; p.Name = r.Name.Trim();
        p.IsFocusedBrand = r.IsFocusedBrand; p.IsNewLaunch = r.IsNewLaunch; p.IsActive = r.IsActive;
        p.SourceGrpId = Norm(r.SourceGrpId); p.SourcePrdId = Norm(r.SourcePrdId);
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "Product", EntityId = p.ProductId, Action = "Update",
            OldValueJson = JsonSerializer.Serialize(old),
            NewValueJson = JsonSerializer.Serialize(new { p.BrandFamilyId, p.Name, p.IsFocusedBrand, p.IsNewLaunch, p.IsActive, p.SourceGrpId, p.SourcePrdId })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Product '{p.Code}' updated.", p.ProductId);
    }

    public async Task<ConfigWriteResult> SetBusinessUnitActiveAsync(int id, bool isActive, CancellationToken ct = default)
    {
        var bu = await db.BusinessUnits.FirstOrDefaultAsync(b => b.BusinessUnitId == id, ct);
        if (bu is null) return new(false, "That business unit no longer exists.");
        bu.IsActive = isActive;
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "BusinessUnit", EntityId = id, Action = isActive ? "Activate" : "Deactivate",
            NewValueJson = JsonSerializer.Serialize(new { IsActive = isActive })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Business unit '{bu.Code}' {(isActive ? "activated" : "deactivated")}.", id);
    }

    public async Task<ConfigWriteResult> SetBrandFamilyActiveAsync(int id, bool isActive, CancellationToken ct = default)
    {
        var bf = await db.BrandFamilies.FirstOrDefaultAsync(x => x.BrandFamilyId == id, ct);
        if (bf is null) return new(false, "That brand family no longer exists.");
        bf.IsActive = isActive;
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "BrandFamily", EntityId = id, Action = isActive ? "Activate" : "Deactivate",
            NewValueJson = JsonSerializer.Serialize(new { IsActive = isActive })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Brand family '{bf.Code}' {(isActive ? "activated" : "deactivated")}.", id);
    }

    public async Task<ConfigWriteResult> SetProductActiveAsync(int id, bool isActive, CancellationToken ct = default)
    {
        var p = await db.Products.FirstOrDefaultAsync(x => x.ProductId == id, ct);
        if (p is null) return new(false, "That product no longer exists.");
        p.IsActive = isActive;
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "Product", EntityId = id, Action = isActive ? "Activate" : "Deactivate",
            NewValueJson = JsonSerializer.Serialize(new { IsActive = isActive })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Product '{p.Code}' {(isActive ? "activated" : "deactivated")}.", id);
    }

    /// <summary>Maintain cfg reference data from staging (staging wins) via calc.usp_SyncReferenceData_MDL.
    /// MDL only; upserts BUs from stg.Teams and refreshes matched product/brand-family names + active + mapping.</summary>
    public async Task<ImportReferenceDataResult> ImportReferenceDataAsync(int companyId, string? changedBy, CancellationToken ct = default)
    {
        var company = await db.Companies.FirstOrDefaultAsync(c => c.CompanyId == companyId, ct);
        if (company is null) return new(false, "That company does not exist.", 0, 0, 0, 0);
        if (company.Code != "MDL") return new(false, "Reference-data import from staging is currently supported for MDL only.", 0, 0, 0, 0);

        var conn = db.Database.GetDbConnection();
        if (conn.State != ConnectionState.Open) await conn.OpenAsync(ct);
        using var cmd = conn.CreateCommand();
        cmd.CommandText = "calc.usp_SyncReferenceData_MDL";
        cmd.CommandType = CommandType.StoredProcedure;
        void AddIn(string n, object v) { var p = cmd.CreateParameter(); p.ParameterName = n; p.Value = v; cmd.Parameters.Add(p); }
        DbParameter AddOut(string n) { var p = cmd.CreateParameter(); p.ParameterName = n; p.DbType = DbType.Int32; p.Direction = ParameterDirection.Output; cmd.Parameters.Add(p); return p; }
        AddIn("@CompanyCode", company.Code);
        AddIn("@ChangedBy", (object?)changedBy ?? DBNull.Value);
        var pBi = AddOut("@BuInserted"); var pBu = AddOut("@BuUpdated");
        var pPu = AddOut("@PrdUpdated"); var pBf = AddOut("@BfUpdated");
        await cmd.ExecuteNonQueryAsync(ct);

        int I(DbParameter p) => p.Value is int v ? v : 0;
        int bi = I(pBi), bu = I(pBu), pu = I(pPu), bf = I(pBf);
        return new(true,
            $"Imported from staging: {bi} business unit(s) added, {bu} renamed; {pu} product(s) and {bf} brand family(ies) refreshed.",
            bi, bu, pu, bf);
    }

    /// <summary>The reference-data context captured for a run (audit.RunReferenceSnapshot) — what the
    /// run actually used, frozen at run time regardless of later cfg changes.</summary>
    public async Task<IReadOnlyList<RunReferenceSnapshotDto>> GetRunReferenceSnapshotAsync(int runId, CancellationToken ct = default)
    {
        const string sql = @"
SELECT EntityType, EntityId, Code, Name, ParentId, IsFocused, IsNewLaunch, IsActive, SourceCode
FROM audit.RunReferenceSnapshot WHERE RunId = @run
ORDER BY CASE EntityType WHEN 'BusinessUnit' THEN 1 WHEN 'BrandFamily' THEN 2 ELSE 3 END, Code;";
        var list = new List<RunReferenceSnapshotDto>();
        var conn = db.Database.GetDbConnection();
        if (conn.State != ConnectionState.Open) await conn.OpenAsync(ct);
        using var cmd = conn.CreateCommand();
        cmd.CommandText = sql;
        var pr = cmd.CreateParameter(); pr.ParameterName = "@run"; pr.Value = runId; cmd.Parameters.Add(pr);
        await using var rd = await cmd.ExecuteReaderAsync(ct);
        while (await rd.ReadAsync(ct))
            list.Add(new RunReferenceSnapshotDto(
                rd.GetString(0), rd.GetInt32(1),
                rd.IsDBNull(2) ? null : rd.GetString(2),
                rd.IsDBNull(3) ? null : rd.GetString(3),
                rd.IsDBNull(4) ? null : rd.GetInt32(4),
                rd.IsDBNull(5) ? null : rd.GetBoolean(5),
                rd.IsDBNull(6) ? null : rd.GetBoolean(6),
                rd.IsDBNull(7) ? null : rd.GetBoolean(7),
                rd.IsDBNull(8) ? null : rd.GetString(8)));
        return list;
    }

    // ---- Brand Family (Oracle product group) -> Products linked lookup ----
    // stg.ProductGroups is not an EF entity and cfg.Product.SourceGrpId is a reference-mapping
    // column (added by 31_reference_data_mapping.sql), so these read via the raw ADO connection.

    public async Task<IReadOnlyList<ProductGroupDto>> GetProductGroupsAsync(int companyId, CancellationToken ct = default)
    {
        const string sql = @"
SELECT LTRIM(RTRIM(g.GRPID)) AS GrpId, g.GRP AS Name,
       LTRIM(RTRIM(g.BUID))  AS BuId, b.BU AS BuName
FROM stg.ProductGroups g
JOIN cfg.Company c ON LTRIM(RTRIM(g.CMPID)) = c.SourceCmpId
LEFT JOIN stg.BusinessUnits b
       ON LTRIM(RTRIM(b.BUID)) = LTRIM(RTRIM(g.BUID))
      AND LTRIM(RTRIM(b.CMPID)) = LTRIM(RTRIM(g.CMPID))
WHERE c.CompanyId = @cmp AND g.ACTIVE = 'Y'
ORDER BY g.GRP;";

        var list = new List<ProductGroupDto>();
        var conn = db.Database.GetDbConnection();
        if (conn.State != ConnectionState.Open) await conn.OpenAsync(ct);
        using var cmd = conn.CreateCommand();
        cmd.CommandText = sql;
        var p = cmd.CreateParameter(); p.ParameterName = "@cmp"; p.Value = companyId; cmd.Parameters.Add(p);
        await using var r = await cmd.ExecuteReaderAsync(ct);
        while (await r.ReadAsync(ct))
            list.Add(new ProductGroupDto(
                r.GetString(0),
                r.IsDBNull(1) ? "" : r.GetString(1),
                r.IsDBNull(2) ? "" : r.GetString(2),
                r.IsDBNull(3) ? null : r.GetString(3)));
        return list;
    }

    public async Task<IReadOnlyList<GroupProductDto>> GetProductsByGroupAsync(int companyId, string grpId, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(grpId)) return [];
        const string sql = @"
SELECT p.ProductId, p.Code, p.Name, p.SourcePrdId, p.BusinessUnitId, bu.Code AS BuCode
FROM cfg.Product p
JOIN cfg.BusinessUnit bu ON bu.BusinessUnitId = p.BusinessUnitId
WHERE bu.CompanyId = @cmp AND p.SourceGrpId = @grp
ORDER BY p.Name;";

        var list = new List<GroupProductDto>();
        var conn = db.Database.GetDbConnection();
        if (conn.State != ConnectionState.Open) await conn.OpenAsync(ct);
        using var cmd = conn.CreateCommand();
        cmd.CommandText = sql;
        var pc = cmd.CreateParameter(); pc.ParameterName = "@cmp"; pc.Value = companyId; cmd.Parameters.Add(pc);
        var pg = cmd.CreateParameter(); pg.ParameterName = "@grp"; pg.Value = grpId.Trim(); cmd.Parameters.Add(pg);
        await using var r = await cmd.ExecuteReaderAsync(ct);
        while (await r.ReadAsync(ct))
            list.Add(new GroupProductDto(
                r.GetInt32(0), r.GetString(1), r.GetString(2),
                r.IsDBNull(3) ? null : r.GetString(3),
                r.GetInt32(4), r.GetString(5)));
        return list;
    }

    public async Task<IReadOnlyList<OracleProductDto>> GetOracleProductsByGroupAsync(int companyId, string grpId, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(grpId)) return [];
        const string sql = @"
SELECT LTRIM(RTRIM(sp.PRDID)) AS PrdId, sp.PRD AS Name, LTRIM(RTRIM(sp.GRPID)) AS GrpId
FROM stg.Products sp
JOIN stg.ProductGroups g ON LTRIM(RTRIM(g.GRPID)) = LTRIM(RTRIM(sp.GRPID))
JOIN cfg.Company c       ON c.SourceCmpId = LTRIM(RTRIM(g.CMPID))
WHERE c.CompanyId = @cmp AND LTRIM(RTRIM(sp.GRPID)) = @grp AND sp.ACTIVE = 'Y'
ORDER BY sp.PRD;";

        var list = new List<OracleProductDto>();
        var conn = db.Database.GetDbConnection();
        if (conn.State != ConnectionState.Open) await conn.OpenAsync(ct);
        using var cmd = conn.CreateCommand();
        cmd.CommandText = sql;
        var pc = cmd.CreateParameter(); pc.ParameterName = "@cmp"; pc.Value = companyId; cmd.Parameters.Add(pc);
        var pg = cmd.CreateParameter(); pg.ParameterName = "@grp"; pg.Value = grpId.Trim(); cmd.Parameters.Add(pg);
        await using var r = await cmd.ExecuteReaderAsync(ct);
        while (await r.ReadAsync(ct))
            list.Add(new OracleProductDto(r.GetString(0), r.IsDBNull(1) ? "" : r.GetString(1), r.GetString(2)));
        return list;
    }

    public async Task<ConfigWriteResult> SetProductSourceMappingAsync(int productId, string? sourceGrpId, string? sourcePrdId, CancellationToken ct = default)
    {
        var p = await db.Products.FirstOrDefaultAsync(x => x.ProductId == productId, ct);
        if (p is null) return new(false, "Product not found.");

        sourceGrpId = string.IsNullOrWhiteSpace(sourceGrpId) ? null : sourceGrpId.Trim();
        sourcePrdId = string.IsNullOrWhiteSpace(sourcePrdId) ? null : sourcePrdId.Trim();

        // Clearing the mapping (both empty) is allowed.
        if (sourceGrpId is null && sourcePrdId is null)
        {
            p.SourceGrpId = null; p.SourcePrdId = null;
            db.ConfigHistory.Add(new ConfigHistory
            {
                EntityType = "Product", EntityId = p.ProductId, Action = "ClearSourceMapping",
                NewValueJson = JsonSerializer.Serialize(new { p.ProductId, SourceGrpId = (string?)null, SourcePrdId = (string?)null })
            });
            await db.SaveChangesAsync(ct);
            return new(true, $"Cleared the source mapping for '{p.Name}' ({p.Code}).", p.ProductId);
        }

        if (sourceGrpId is null || sourcePrdId is null)
            return new(false, "Select both a brand family (group) and an Oracle product — or clear both.");

        // Validate the pair against the Oracle masters, scoped to the product's company.
        var companyId = await db.BusinessUnits.Where(b => b.BusinessUnitId == p.BusinessUnitId)
                                              .Select(b => b.CompanyId).FirstAsync(ct);

        const string vsql = @"
SELECT COUNT(*) FROM stg.Products sp
JOIN stg.ProductGroups g ON LTRIM(RTRIM(g.GRPID)) = LTRIM(RTRIM(sp.GRPID))
JOIN cfg.Company c       ON c.SourceCmpId = LTRIM(RTRIM(g.CMPID))
WHERE c.CompanyId = @cmp AND LTRIM(RTRIM(sp.PRDID)) = @prd AND LTRIM(RTRIM(sp.GRPID)) = @grp;";

        var conn = db.Database.GetDbConnection();
        if (conn.State != ConnectionState.Open) await conn.OpenAsync(ct);
        int hits;
        using (var cmd = conn.CreateCommand())
        {
            cmd.CommandText = vsql;
            var a = cmd.CreateParameter(); a.ParameterName = "@cmp"; a.Value = companyId; cmd.Parameters.Add(a);
            var b = cmd.CreateParameter(); b.ParameterName = "@prd"; b.Value = sourcePrdId; cmd.Parameters.Add(b);
            var c = cmd.CreateParameter(); c.ParameterName = "@grp"; c.Value = sourceGrpId; cmd.Parameters.Add(c);
            hits = Convert.ToInt32(await cmd.ExecuteScalarAsync(ct));
        }
        if (hits == 0)
            return new(false, $"Oracle product '{sourcePrdId}' does not belong to brand family '{sourceGrpId}' for this company. Pick a product from the selected family.");

        p.SourceGrpId = sourceGrpId;
        p.SourcePrdId = sourcePrdId;
        db.ConfigHistory.Add(new ConfigHistory
        {
            EntityType = "Product", EntityId = p.ProductId, Action = "SetSourceMapping",
            NewValueJson = JsonSerializer.Serialize(new { p.ProductId, p.SourceGrpId, p.SourcePrdId })
        });
        await db.SaveChangesAsync(ct);
        return new(true, $"Mapped '{p.Name}' ({p.Code}) → group {sourceGrpId}, PRDID {sourcePrdId}.", p.ProductId);
    }

    private static (decimal?, bool, decimal?) ParseParams(string? json)
    {
        if (string.IsNullOrWhiteSpace(json)) return (null, false, null);
        try
        {
            using var doc = JsonDocument.Parse(json);
            var r = doc.RootElement;
            decimal? bt = r.TryGetProperty("brandThreshold", out var b) && b.ValueKind == JsonValueKind.Number ? b.GetDecimal() : null;
            bool ob = r.TryGetProperty("requireObservation", out var o)
                      && (o.ValueKind == JsonValueKind.True || (o.ValueKind == JsonValueKind.Number && o.GetInt32() == 1));
            decimal? ot = r.TryGetProperty("obThreshold", out var t) && t.ValueKind == JsonValueKind.Number ? t.GetDecimal() : null;
            return (bt, ob, ot);
        }
        catch { return (null, false, null); }
    }

    private static SlabDto ToSlabDto(Slab s) => new(
        s.SlabId, s.QualifierKey, s.SlabNo, s.LowerBound, s.UpperBound,
        s.IsTopSlab, s.OutputValue, s.TopBaseThreshold, s.Label);
}
