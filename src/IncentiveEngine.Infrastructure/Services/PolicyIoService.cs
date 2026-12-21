using System.Globalization;
using ClosedXML.Excel;
using IncentiveEngine.Domain;
using IncentiveEngine.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace IncentiveEngine.Infrastructure.Services;

// Round-trips a whole policy version to/from a multi-sheet Excel workbook.
//   Export  -> one .xlsx with Policy / Components / SlabSets / Slabs / Rules /
//              AchievementScales / AchievementPoints / Multipliers / FocusedBrandQualifiers.
//   Import  -> OVERWRITE the matching version in place (delete its children and reinsert),
//              or CREATE it if absent. Master data (companies, BUs, role groups, products,
//              brand families) is resolved by code and must already exist.
public class PolicyIoService(IncentiveDbContext db) : IPolicyIoService
{
    private static readonly StringComparer OIC = StringComparer.OrdinalIgnoreCase;

    // Sheet names + the column order used for both writing and reading.
    private const string ShPolicy = "Policy", ShComp = "Components", ShSets = "SlabSets",
        ShSlabs = "Slabs", ShRules = "Rules", ShScales = "AchievementScales",
        ShPoints = "AchievementPoints", ShMult = "Multipliers", ShFbq = "FocusedBrandQualifiers";

    // ==========================================================================  EXPORT
    public async Task<ReportFile?> ExportAsync(int policyVersionId, CancellationToken ct = default)
    {
        var pv = await db.PolicyVersions.AsNoTracking().FirstOrDefaultAsync(v => v.PolicyVersionId == policyVersionId, ct);
        if (pv is null) return null;
        var policy = await db.Policies.AsNoTracking().FirstAsync(p => p.PolicyId == pv.PolicyId, ct);
        var company = await db.Companies.AsNoTracking().FirstAsync(c => c.CompanyId == policy.CompanyId, ct);
        var bu = policy.BusinessUnitId is null ? null
            : await db.BusinessUnits.AsNoTracking().FirstOrDefaultAsync(b => b.BusinessUnitId == policy.BusinessUnitId, ct);

        var components = await db.Components.AsNoTracking().Where(c => c.PolicyVersionId == policyVersionId)
            .OrderBy(c => c.SequenceNo).ThenBy(c => c.Code).ToListAsync(ct);
        var sets = await db.SlabSets.AsNoTracking().Where(s => s.PolicyVersionId == policyVersionId)
            .OrderBy(s => s.Code).ToListAsync(ct);
        var setIds = sets.Select(s => s.SlabSetId).ToHashSet();
        var slabs = await db.Slabs.AsNoTracking().Where(s => setIds.Contains(s.SlabSetId))
            .OrderBy(s => s.SlabSetId).ThenBy(s => s.QualifierKey).ThenBy(s => s.SlabNo).ToListAsync(ct);
        var rules = await db.Rules.AsNoTracking().Where(r => r.PolicyVersionId == policyVersionId)
            .OrderBy(r => r.RuleType).ThenBy(r => r.SequenceNo).ToListAsync(ct);
        var scales = await db.AchievementScales.AsNoTracking().Where(s => s.PolicyVersionId == policyVersionId)
            .OrderBy(s => s.Code).ToListAsync(ct);
        var scaleIds = scales.Select(s => s.ScaleId).ToHashSet();
        var points = await db.AchievementPoints.AsNoTracking().Where(p => scaleIds.Contains(p.ScaleId))
            .OrderBy(p => p.ScaleId).ThenBy(p => p.AchievementPct).ToListAsync(ct);
        var mults = await db.Multipliers.AsNoTracking().Where(m => m.PolicyVersionId == policyVersionId)
            .OrderBy(m => m.Code).ToListAsync(ct);
        var compIds = components.Select(c => c.ComponentId).ToHashSet();
        var fbqs = await db.FocusedBrandQualifiers.AsNoTracking().Where(f => compIds.Contains(f.ComponentId))
            .OrderBy(f => f.ComponentId).ToListAsync(ct);

        // id -> code lookups so the workbook is human-editable (no raw FKs)
        var rgCode = await db.RoleGroups.AsNoTracking().Where(r => r.CompanyId == company.CompanyId)
            .ToDictionaryAsync(r => r.RoleGroupId, r => r.Code, ct);
        var prodCode = await db.Products.AsNoTracking().ToDictionaryAsync(p => p.ProductId, p => p.Code, ct);
        var bfCode = await db.BrandFamilies.AsNoTracking().ToDictionaryAsync(f => f.BrandFamilyId, f => f.Code, ct);
        var scCode = scales.ToDictionary(s => s.ScaleId, s => s.Code);
        var compCode = components.ToDictionary(c => c.ComponentId, c => c.Code);
        string? C<T>(IReadOnlyDictionary<T, string> d, T? key) where T : struct =>
            key is { } k && d.TryGetValue(k, out var v) ? v : null;

        using var wb = new XLWorkbook();

        // ---- Policy (key/value) ----
        var pws = wb.AddWorksheet(ShPolicy);
        WriteKvHeader(pws);
        int kr = 2;
        void Kv(string k, object? v) { pws.Cell(kr, 1).Value = k; SetVal(pws.Cell(kr, 2), v); kr++; }
        Kv("CompanyCode", company.Code);
        Kv("BusinessUnitCode", bu?.Code);
        Kv("PolicyCode", policy.Code);
        Kv("PolicyName", policy.Name);
        Kv("PolicyType", policy.PolicyType);
        Kv("Frequency", policy.Frequency);
        Kv("VersionNo", pv.VersionNo);
        Kv("EffectiveFrom", pv.EffectiveFrom.ToString("yyyy-MM-dd"));
        Kv("EffectiveTo", pv.EffectiveTo?.ToString("yyyy-MM-dd"));
        Kv("Status", pv.Status);
        Kv("ApprovedBy", pv.ApprovedBy);
        Kv("Notes", pv.Notes);
        pws.Column(1).Width = 20; pws.Column(2).Width = 48;
        pws.Cell(kr + 1, 1).Value = "Edit values then re-upload. CompanyCode + PolicyCode + VersionNo identify the version to overwrite.";
        pws.Cell(kr + 1, 1).Style.Font.Italic = true; pws.Cell(kr + 1, 1).Style.Font.FontColor = XLColor.FromHtml("#64748b");

        // ---- Components ----
        WriteTable(wb, ShComp,
            new[] { "Code", "Name", "ComponentType", "RoleGroupCode", "ProductCode", "BrandFamilyCode", "AchievementScaleCode", "SequenceNo", "IsActive", "ParamsJson" },
            components.Select(c => new object?[]
            {
                c.Code, c.Name, c.ComponentType, C(rgCode, c.RoleGroupId), C(prodCode, c.ProductId),
                C(bfCode, c.BrandFamilyId), C(scCode, c.AchievementScaleId), c.SequenceNo, c.IsActive, c.ParamsJson
            }));

        // ---- SlabSets ----
        var setCodeById = sets.ToDictionary(s => s.SlabSetId, s => s.Code);
        WriteTable(wb, ShSets,
            new[] { "ComponentCode", "Code", "Name", "SlabKind", "CalcMethod", "MetricType", "OutputType", "Notes" },
            sets.Select(s => new object?[]
            {
                C(compCode, s.ComponentId), s.Code, s.Name, s.SlabKind, s.CalcMethod, s.MetricType, s.OutputType, s.Notes
            }));

        // ---- Slabs ----
        WriteTable(wb, ShSlabs,
            new[] { "SlabSetCode", "QualifierKey", "SlabNo", "LowerBound", "UpperBound", "IsTopSlab", "OutputValue", "TopBaseThreshold", "Label" },
            slabs.Select(s => new object?[]
            {
                setCodeById.GetValueOrDefault(s.SlabSetId), s.QualifierKey, s.SlabNo, s.LowerBound, s.UpperBound,
                s.IsTopSlab, s.OutputValue, s.TopBaseThreshold, s.Label
            }));

        // ---- Rules ----
        WriteTable(wb, ShRules,
            new[] { "ComponentCode", "RuleType", "RuleScope", "MetricCode", "Operator", "ThresholdNumeric", "ThresholdText", "Effect", "SequenceNo", "Description", "ParamsJson" },
            rules.Select(r => new object?[]
            {
                C(compCode, r.ComponentId), r.RuleType, r.RuleScope, r.MetricCode, r.Operator,
                r.ThresholdNumeric, r.ThresholdText, r.Effect, r.SequenceNo, r.Description, r.ParamsJson
            }));

        // ---- AchievementScales ----
        WriteTable(wb, ShScales,
            new[] { "Code", "Name", "CapBonusPct" },
            scales.Select(s => new object?[] { s.Code, s.Name, s.CapBonusPct }));

        // ---- AchievementPoints ----
        WriteTable(wb, ShPoints,
            new[] { "ScaleCode", "AchievementPct", "BonusPct" },
            points.Select(p => new object?[] { scCode.GetValueOrDefault(p.ScaleId), p.AchievementPct, p.BonusPct }));

        // ---- Multipliers ----
        WriteTable(wb, ShMult,
            new[] { "Code", "Name", "AppliesToRoleGroupCode", "Condition", "Factor", "DivideByReportingCount", "ComponentTypeFilter" },
            mults.Select(m => new object?[]
            {
                m.Code, m.Name, C(rgCode, m.AppliesToRoleGroupId), m.Condition, m.Factor, m.DivideByReportingCount, m.ComponentTypeFilter
            }));

        // ---- FocusedBrandQualifiers ----
        WriteTable(wb, ShFbq,
            new[] { "ComponentCode", "BrandFamilyCode", "ThresholdMetric", "ThresholdValue" },
            fbqs.Select(f => new object?[]
            {
                compCode.GetValueOrDefault(f.ComponentId), C(bfCode, f.BrandFamilyId), f.ThresholdMetric, f.ThresholdValue
            }));

        using var ms = new MemoryStream();
        wb.SaveAs(ms);
        var safe = $"{company.Code}_{policy.Code}_v{pv.VersionNo}".Replace(' ', '_');
        foreach (var ch in Path.GetInvalidFileNameChars()) safe = safe.Replace(ch, '_');
        return new ReportFile(ms.ToArray(), $"Policy_{safe}.xlsx",
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
    }

    private static void WriteKvHeader(IXLWorksheet ws)
    {
        ws.Cell(1, 1).Value = "Field"; ws.Cell(1, 2).Value = "Value";
        var h = ws.Range(1, 1, 1, 2);
        h.Style.Font.SetBold(); h.Style.Fill.BackgroundColor = XLColor.FromHtml("#334155");
        h.Style.Font.FontColor = XLColor.White;
    }

    private static void WriteTable(XLWorkbook wb, string sheet, string[] headers, IEnumerable<object?[]> rows)
    {
        var ws = wb.AddWorksheet(sheet);
        for (int i = 0; i < headers.Length; i++) ws.Cell(1, i + 1).Value = headers[i];
        var hr = ws.Range(1, 1, 1, headers.Length);
        hr.Style.Font.SetBold();
        hr.Style.Fill.BackgroundColor = XLColor.FromHtml("#1d4ed8");
        hr.Style.Font.FontColor = XLColor.White;
        int r = 2;
        foreach (var row in rows)
        {
            for (int i = 0; i < row.Length; i++) SetVal(ws.Cell(r, i + 1), row[i]);
            r++;
        }
        ws.SheetView.FreezeRows(1);
        ws.Columns(1, headers.Length).AdjustToContents(1, Math.Max(r, 2), 8, 40);
    }

    private static void SetVal(IXLCell cell, object? v)
    {
        switch (v)
        {
            case null: cell.Value = ""; break;
            case bool b: cell.Value = b; break;
            case int i: cell.Value = i; break;
            case decimal d: cell.Value = d; break;
            default: cell.Value = v.ToString(); break;
        }
    }

    // ==========================================================================  IMPORT
    public async Task<PolicyImportResultDto> ImportAsync(Stream workbook, CancellationToken ct = default)
    {
        var warnings = new List<string>();
        XLWorkbook wb;
        try { wb = new XLWorkbook(workbook); }
        catch (Exception ex) { return Fail($"The file is not a valid .xlsx workbook: {ex.Message}"); }

        using (wb)
        {
            if (!wb.TryGetWorksheet(ShPolicy, out var pws))
                return Fail($"Missing required '{ShPolicy}' sheet.");

            // ---- header (key/value) ----
            var kv = new Dictionary<string, IXLCell>(OIC);
            foreach (var r in pws.RowsUsed().Skip(1))
            {
                var k = r.Cell(1).GetString().Trim();
                if (k.Length > 0 && !kv.ContainsKey(k)) kv[k] = r.Cell(2);
            }
            IXLCell? P(string f) => kv.TryGetValue(f, out var c) ? c : null;

            var companyCode = CStr(P("CompanyCode"));
            var policyCode = CStr(P("PolicyCode"));
            var versionNo = CInt(P("VersionNo"));
            if (companyCode.Length == 0 || policyCode.Length == 0 || versionNo is null)
                return Fail("Policy sheet must supply CompanyCode, PolicyCode and VersionNo.");

            var company = await db.Companies.FirstOrDefaultAsync(c => c.Code == companyCode, ct);
            if (company is null) return Fail($"Unknown CompanyCode '{companyCode}'. Company master data must exist first.");

            int? buId = null;
            var buCode = CStr(P("BusinessUnitCode"));
            if (buCode.Length > 0)
            {
                var bu = await db.BusinessUnits.FirstOrDefaultAsync(b => b.CompanyId == company.CompanyId && b.Code == buCode, ct);
                if (bu is null) warnings.Add($"BusinessUnitCode '{buCode}' not found — policy BU left unset.");
                else buId = bu.BusinessUnitId;
            }

            await using var tx = await db.Database.BeginTransactionAsync(ct);

            // ---- resolve / create Policy ----
            var policy = await db.Policies.FirstOrDefaultAsync(p => p.CompanyId == company.CompanyId && p.Code == policyCode, ct);
            var policyType = CStr(P("PolicyType"));
            var frequency = CStr(P("Frequency"));
            if (policy is null)
            {
                if (policyType.Length == 0 || frequency.Length == 0)
                    return Fail("New policy requires PolicyType and Frequency in the Policy sheet.");
                policy = new Policy
                {
                    CompanyId = company.CompanyId, BusinessUnitId = buId, Code = policyCode,
                    Name = CStr(P("PolicyName")), PolicyType = policyType, Frequency = frequency, IsActive = true
                };
                db.Policies.Add(policy);
                await db.SaveChangesAsync(ct);
            }
            else
            {
                policy.Name = CStr(P("PolicyName")) is { Length: > 0 } nm ? nm : policy.Name;
                if (policyType.Length > 0) policy.PolicyType = policyType;
                if (frequency.Length > 0) policy.Frequency = frequency;
                if (buId is not null) policy.BusinessUnitId = buId;
            }

            // ---- resolve / create PolicyVersion ----
            var pv = await db.PolicyVersions.FirstOrDefaultAsync(v => v.PolicyId == policy.PolicyId && v.VersionNo == versionNo, ct);
            string mode;
            if (pv is null)
            {
                mode = "Created";
                pv = new PolicyVersion
                {
                    PolicyId = policy.PolicyId, VersionNo = versionNo.Value,
                    EffectiveFrom = CDate(P("EffectiveFrom")) ?? DateOnly.FromDateTime(DateTime.UtcNow),
                    EffectiveTo = CDate(P("EffectiveTo")),
                    Status = CStr(P("Status")) is { Length: > 0 } st ? st : "Draft",
                    ApprovedBy = CStr(P("ApprovedBy")) is { Length: > 0 } ab ? ab : null,
                    Notes = CStr(P("Notes")) is { Length: > 0 } no ? no : null,
                    CreatedAt = DateTime.UtcNow
                };
                db.PolicyVersions.Add(pv);
                await db.SaveChangesAsync(ct);
            }
            else
            {
                mode = "Overwritten";
                // Pre-flight: a version whose components are still referenced by past run
                // results (FK_Det_Comp) cannot be overwritten without breaking those runs.
                var blockedRefs = await (from det in db.ResultDetails
                                         join c in db.Components on det.ComponentId equals c.ComponentId
                                         where c.PolicyVersionId == pv.PolicyVersionId
                                         select det.DetailId).CountAsync(ct);
                if (blockedRefs > 0)
                    return Fail($"Cannot overwrite {companyCode} · {policyCode} v{versionNo}: {blockedRefs} calculation-result line(s) " +
                                "from past runs still reference this version's components. Bump VersionNo in the Policy sheet to " +
                                "import it as a new version, or clear those runs first.");

                pv.EffectiveFrom = CDate(P("EffectiveFrom")) ?? pv.EffectiveFrom;
                pv.EffectiveTo = CDate(P("EffectiveTo"));
                if (CStr(P("Status")) is { Length: > 0 } st) pv.Status = st;
                pv.ApprovedBy = CStr(P("ApprovedBy")) is { Length: > 0 } ab ? ab : null;
                pv.Notes = CStr(P("Notes")) is { Length: > 0 } no ? no : null;
                await db.SaveChangesAsync(ct);
                await DeleteChildrenAsync(pv.PolicyVersionId, ct);
            }
            int pvId = pv.PolicyVersionId;

            // ---- master-data lookups (resolve by code) ----
            var rgByCode = await db.RoleGroups.AsNoTracking().Where(r => r.CompanyId == company.CompanyId)
                .ToDictionaryAsync(r => r.Code, r => r.RoleGroupId, OIC, ct);
            var buIds = await db.BusinessUnits.AsNoTracking().Where(b => b.CompanyId == company.CompanyId)
                .Select(b => b.BusinessUnitId).ToListAsync(ct);
            var buSet = buIds.ToHashSet();
            var prodByCode = new Dictionary<string, int>(OIC);
            foreach (var p in (await db.Products.AsNoTracking().Where(p => buSet.Contains(p.BusinessUnitId)).ToListAsync(ct))
                         .OrderBy(p => p.BusinessUnitId == buId ? 0 : 1))
                prodByCode.TryAdd(p.Code, p.ProductId);
            var bfByCode = new Dictionary<string, int>(OIC);
            foreach (var f in (await db.BrandFamilies.AsNoTracking().Where(f => buSet.Contains(f.BusinessUnitId)).ToListAsync(ct))
                         .OrderBy(f => f.BusinessUnitId == buId ? 0 : 1))
                bfByCode.TryAdd(f.Code, f.BrandFamilyId);

            int? Resolve(Dictionary<string, int> map, string code, string what)
            {
                if (code.Length == 0) return null;
                if (map.TryGetValue(code, out var id)) return id;
                warnings.Add($"{what} '{code}' not found — left unset.");
                return null;
            }

            int nComp = 0, nSet = 0, nSlab = 0, nRule = 0, nScale = 0, nPoint = 0, nMult = 0, nFbq = 0;

            // ---- Stage 1: AchievementScales -> code map ----
            var scaleMap = new Dictionary<string, int>(OIC);
            foreach (var (cols, row) in Rows(wb, ShScales))
            {
                var code = CStr(Col(row, cols, "Code"));
                if (code.Length == 0) continue;
                var sc = new AchievementBonusScale
                {
                    PolicyVersionId = pvId, Code = code, Name = CStr(Col(row, cols, "Name")),
                    CapBonusPct = CDec(Col(row, cols, "CapBonusPct"))
                };
                db.AchievementScales.Add(sc); nScale++;
            }
            if (nScale > 0) await db.SaveChangesAsync(ct);
            foreach (var s in db.AchievementScales.Local.Where(s => s.PolicyVersionId == pvId)) scaleMap[s.Code] = s.ScaleId;

            // ---- Stage 2: AchievementPoints ----
            foreach (var (cols, row) in Rows(wb, ShPoints))
            {
                var sc = CStr(Col(row, cols, "ScaleCode"));
                var ach = CDec(Col(row, cols, "AchievementPct"));
                var bon = CDec(Col(row, cols, "BonusPct"));
                if (sc.Length == 0 || ach is null || bon is null) continue;
                if (!scaleMap.TryGetValue(sc, out var sid)) { warnings.Add($"AchievementPoint references unknown ScaleCode '{sc}' — skipped."); continue; }
                db.AchievementPoints.Add(new AchievementBonusPoint { ScaleId = sid, AchievementPct = ach.Value, BonusPct = bon.Value });
                nPoint++;
            }

            // ---- Stage 3: Components -> code map ----
            foreach (var (cols, row) in Rows(wb, ShComp))
            {
                var code = CStr(Col(row, cols, "Code"));
                if (code.Length == 0) continue;
                var scCode = CStr(Col(row, cols, "AchievementScaleCode"));
                int? scaleId = scCode.Length == 0 ? null
                    : scaleMap.TryGetValue(scCode, out var sid) ? sid
                    : AddWarn($"Component '{code}' AchievementScaleCode '{scCode}' not found — left unset.");
                db.Components.Add(new PolicyComponent
                {
                    PolicyVersionId = pvId, Code = code, Name = CStr(Col(row, cols, "Name")),
                    ComponentType = CStr(Col(row, cols, "ComponentType")),
                    RoleGroupId = Resolve(rgByCode, CStr(Col(row, cols, "RoleGroupCode")), $"Component '{code}' RoleGroupCode"),
                    ProductId = Resolve(prodByCode, CStr(Col(row, cols, "ProductCode")), $"Component '{code}' ProductCode"),
                    BrandFamilyId = Resolve(bfByCode, CStr(Col(row, cols, "BrandFamilyCode")), $"Component '{code}' BrandFamilyCode"),
                    AchievementScaleId = scaleId,
                    SequenceNo = CInt(Col(row, cols, "SequenceNo")) ?? 1,
                    IsActive = Col(row, cols, "IsActive") is { } ia ? CBool(ia) : true,
                    ParamsJson = CStr(Col(row, cols, "ParamsJson")) is { Length: > 0 } pj ? pj : null
                });
                nComp++;
            }
            if (nComp > 0) await db.SaveChangesAsync(ct);
            var compMap = new Dictionary<string, int>(OIC);
            foreach (var c in db.Components.Local.Where(c => c.PolicyVersionId == pvId)) compMap[c.Code] = c.ComponentId;

            // ---- Stage 4: SlabSets -> code map ----
            foreach (var (cols, row) in Rows(wb, ShSets))
            {
                var code = CStr(Col(row, cols, "Code"));
                if (code.Length == 0) continue;
                var cc = CStr(Col(row, cols, "ComponentCode"));
                int? compId = cc.Length == 0 ? null
                    : compMap.TryGetValue(cc, out var cid) ? cid
                    : AddWarn($"SlabSet '{code}' ComponentCode '{cc}' not found — left unset.");
                db.SlabSets.Add(new SlabSet
                {
                    PolicyVersionId = pvId, ComponentId = compId, Code = code, Name = CStr(Col(row, cols, "Name")),
                    SlabKind = CStr(Col(row, cols, "SlabKind")), CalcMethod = CStr(Col(row, cols, "CalcMethod")),
                    MetricType = CStr(Col(row, cols, "MetricType")), OutputType = CStr(Col(row, cols, "OutputType")),
                    Notes = CStr(Col(row, cols, "Notes")) is { Length: > 0 } nt ? nt : null
                });
                nSet++;
            }
            if (nSet > 0) await db.SaveChangesAsync(ct);
            var setMap = new Dictionary<string, int>(OIC);
            foreach (var s in db.SlabSets.Local.Where(s => s.PolicyVersionId == pvId)) setMap[s.Code] = s.SlabSetId;

            // ---- Stage 5: Slabs ----
            foreach (var (cols, row) in Rows(wb, ShSlabs))
            {
                var sc = CStr(Col(row, cols, "SlabSetCode"));
                var lower = CDec(Col(row, cols, "LowerBound"));
                var outv = CDec(Col(row, cols, "OutputValue"));
                var sno = CInt(Col(row, cols, "SlabNo"));
                if (sc.Length == 0 || sno is null) continue;
                if (!setMap.TryGetValue(sc, out var ssid)) { warnings.Add($"Slab references unknown SlabSetCode '{sc}' — skipped."); continue; }
                db.Slabs.Add(new Slab
                {
                    SlabSetId = ssid, QualifierKey = CStr(Col(row, cols, "QualifierKey")) is { Length: > 0 } qk ? qk : null,
                    SlabNo = sno.Value, LowerBound = lower ?? 0m, UpperBound = CDec(Col(row, cols, "UpperBound")),
                    IsTopSlab = CBool(Col(row, cols, "IsTopSlab")), OutputValue = outv ?? 0m,
                    TopBaseThreshold = CDec(Col(row, cols, "TopBaseThreshold")),
                    Label = CStr(Col(row, cols, "Label")) is { Length: > 0 } lb ? lb : null
                });
                nSlab++;
            }

            // ---- Stage 6: Rules ----
            foreach (var (cols, row) in Rows(wb, ShRules))
            {
                var rt = CStr(Col(row, cols, "RuleType"));
                if (rt.Length == 0) continue;
                var cc = CStr(Col(row, cols, "ComponentCode"));
                int? compId = cc.Length == 0 ? null
                    : compMap.TryGetValue(cc, out var cid) ? cid
                    : AddWarn($"Rule '{rt}' ComponentCode '{cc}' not found — left unset.");
                db.Rules.Add(new RuleDef
                {
                    PolicyVersionId = pvId, ComponentId = compId, RuleType = rt,
                    RuleScope = CStr(Col(row, cols, "RuleScope")), MetricCode = CStr(Col(row, cols, "MetricCode")),
                    Operator = CStr(Col(row, cols, "Operator")), ThresholdNumeric = CDec(Col(row, cols, "ThresholdNumeric")),
                    ThresholdText = CStr(Col(row, cols, "ThresholdText")) is { Length: > 0 } tt ? tt : null,
                    Effect = CStr(Col(row, cols, "Effect")), SequenceNo = CInt(Col(row, cols, "SequenceNo")) ?? 1,
                    Description = CStr(Col(row, cols, "Description")) is { Length: > 0 } ds ? ds : null,
                    ParamsJson = CStr(Col(row, cols, "ParamsJson")) is { Length: > 0 } pj ? pj : null
                });
                nRule++;
            }

            // ---- Stage 7: Multipliers ----
            foreach (var (cols, row) in Rows(wb, ShMult))
            {
                var code = CStr(Col(row, cols, "Code"));
                if (code.Length == 0) continue;
                db.Multipliers.Add(new Multiplier
                {
                    PolicyVersionId = pvId, Code = code, Name = CStr(Col(row, cols, "Name")),
                    AppliesToRoleGroupId = Resolve(rgByCode, CStr(Col(row, cols, "AppliesToRoleGroupCode")), $"Multiplier '{code}' AppliesToRoleGroupCode"),
                    Condition = CStr(Col(row, cols, "Condition")), Factor = CDec(Col(row, cols, "Factor")) ?? 1m,
                    DivideByReportingCount = CBool(Col(row, cols, "DivideByReportingCount")),
                    ComponentTypeFilter = CStr(Col(row, cols, "ComponentTypeFilter")) is { Length: > 0 } cf ? cf : null
                });
                nMult++;
            }

            // ---- Stage 8: FocusedBrandQualifiers ----
            foreach (var (cols, row) in Rows(wb, ShFbq))
            {
                var cc = CStr(Col(row, cols, "ComponentCode"));
                var bf = CStr(Col(row, cols, "BrandFamilyCode"));
                if (cc.Length == 0 || bf.Length == 0) continue;
                if (!compMap.TryGetValue(cc, out var cid)) { warnings.Add($"FocusedBrandQualifier references unknown ComponentCode '{cc}' — skipped."); continue; }
                if (!bfByCode.TryGetValue(bf, out var bid)) { warnings.Add($"FocusedBrandQualifier references unknown BrandFamilyCode '{bf}' — skipped."); continue; }
                db.FocusedBrandQualifiers.Add(new FocusedBrandQualifier
                {
                    ComponentId = cid, BrandFamilyId = bid,
                    ThresholdMetric = CStr(Col(row, cols, "ThresholdMetric")), ThresholdValue = CDec(Col(row, cols, "ThresholdValue")) ?? 0m
                });
                nFbq++;
            }

            await db.SaveChangesAsync(ct);

            db.ConfigHistory.Add(new ConfigHistory
            {
                EntityType = "PolicyVersion", EntityId = pvId, Action = mode,
                NewValueJson = $"{{\"companyCode\":\"{companyCode}\",\"policyCode\":\"{policyCode}\",\"versionNo\":{versionNo}}}"
            });
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);

            var msg = $"{mode} {companyCode} · {policyCode} v{versionNo}: " +
                      $"{nComp} components, {nSet} slab sets, {nSlab} slabs, {nRule} rules, " +
                      $"{nScale} scales ({nPoint} points), {nMult} multipliers, {nFbq} FB qualifiers.";
            return new PolicyImportResultDto(true, mode, pvId, companyCode, policyCode, versionNo.Value,
                nComp, nSet, nSlab, nRule, nScale, nPoint, nMult, nFbq, msg, warnings);

            int? AddWarn(string w) { warnings.Add(w); return null; }
        }

        PolicyImportResultDto Fail(string message) =>
            new(false, "None", null, "", "", 0, 0, 0, 0, 0, 0, 0, 0, 0, message, warnings);
    }

    // Deletes all child config of a version, children-first (FKs).
    private async Task DeleteChildrenAsync(int pvId, CancellationToken ct)
    {
        var compIds = db.Components.Where(c => c.PolicyVersionId == pvId).Select(c => c.ComponentId);
        var setIds = db.SlabSets.Where(s => s.PolicyVersionId == pvId).Select(s => s.SlabSetId);
        var scaleIds = db.AchievementScales.Where(s => s.PolicyVersionId == pvId).Select(s => s.ScaleId);

        await db.FocusedBrandQualifiers.Where(f => compIds.Contains(f.ComponentId)).ExecuteDeleteAsync(ct);
        await db.Slabs.Where(s => setIds.Contains(s.SlabSetId)).ExecuteDeleteAsync(ct);
        await db.SlabSets.Where(s => s.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);
        await db.Rules.Where(r => r.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);
        await db.Multipliers.Where(m => m.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);
        await db.Components.Where(c => c.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);   // before scales (FK_Comp_AchScale)
        await db.AchievementPoints.Where(p => scaleIds.Contains(p.ScaleId)).ExecuteDeleteAsync(ct);
        await db.AchievementScales.Where(s => s.PolicyVersionId == pvId).ExecuteDeleteAsync(ct);
    }

    // ---- workbook reading helpers ----
    private static IEnumerable<(Dictionary<string, int> cols, IXLRow row)> Rows(XLWorkbook wb, string sheet)
    {
        if (!wb.TryGetWorksheet(sheet, out var ws)) yield break;
        var used = ws.RowsUsed().ToList();
        if (used.Count == 0) yield break;
        var cols = new Dictionary<string, int>(OIC);
        foreach (var c in used[0].CellsUsed())
        {
            var t = c.GetString().Trim();
            if (t.Length > 0) cols[t] = c.Address.ColumnNumber;
        }
        foreach (var r in used.Skip(1)) yield return (cols, r);
    }

    private static IXLCell? Col(IXLRow row, Dictionary<string, int> cols, string name) =>
        cols.TryGetValue(name, out var i) ? row.Cell(i) : null;

    private static string CStr(IXLCell? c) => c is null || c.IsEmpty() ? "" : c.GetString().Trim();
    private static decimal? CDec(IXLCell? c)
    {
        if (c is null || c.IsEmpty()) return null;
        if (c.DataType == XLDataType.Number) return (decimal)c.GetDouble();
        return decimal.TryParse(c.GetString().Trim(), NumberStyles.Any, CultureInfo.InvariantCulture, out var d) ? d : null;
    }
    private static int? CInt(IXLCell? c) => CDec(c) is { } d ? (int)Math.Round(d) : null;
    private static bool CBool(IXLCell? c)
    {
        if (c is null || c.IsEmpty()) return false;
        if (c.DataType == XLDataType.Boolean) return c.GetBoolean();
        var s = c.GetString().Trim().ToLowerInvariant();
        return s is "1" or "true" or "yes" or "y";
    }
    private static DateOnly? CDate(IXLCell? c)
    {
        if (c is null || c.IsEmpty()) return null;
        if (c.DataType == XLDataType.DateTime) return DateOnly.FromDateTime(c.GetDateTime());
        return DateOnly.TryParse(c.GetString().Trim(), CultureInfo.InvariantCulture, DateTimeStyles.None, out var d) ? d : null;
    }
}
