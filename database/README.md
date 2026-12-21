# Dynamic Incentive Policy Engine — SQL Server Layer

This folder is the **database layer** of the Dynamic Incentive Policy Builder for the
pharmaceutical business units of **MDL** (Martin Dow Limited) and **MDM** (Martin Dow
Marker / BU D&C). All incentive logic — slabs, bands, eligibility, disqualification,
multipliers, qualitative gates and the final calculations — lives in **tables and
stored procedures** so a policy can be changed by editing data, not code.

> Status: this is the first deliverable (the SQL engine). The chosen UI
> (**Blazor Web App, .NET 10**) and the Web API/EF Core layer come next and sit *on top*
> of these objects — see **Roadmap** at the end.

---

## 1. Why two engines behind one model

The two companies do not just use different numbers — they use **different calculation
mechanisms**. The schema abstracts both:

| | **MDL — Quarterly** | **MDM — Performance Bonus (D&C)** |
|---|---|---|
| Driver | % of **portfolio value** target | **units sold** per product |
| Output | a **fixed PKR amount** from a slab table | **PKR per pack**, laddered by unit band |
| Keyed by | role group × (focused brands clearing 95%) × achievement band | the unit band the total lands in |
| Modifier | supervisor split (÷2 for two teams) | achievement% → bonus% scale; RM ×1.5 / ×0.825 ÷ #MIEs |
| Extra tracks | qualitative **UCC 15% GOLQ** | brand incentives (Azolam, Triphage), Team-C bottom-line |
| Gates | 95% portfolio, observation month, left-in-quarter | 90% portfolio & brand, positive growth, left-in-quarter |

Both are expressed with the **same** `cfg.SlabSet` / `cfg.Slab` / `cfg.RuleDef` tables.
`cfg.Policy.PolicyType` selects which engine procedure runs:

- `QuarterlyValue`   → `calc.usp_EvaluateMDL_Employee`
- `PerformanceBonus` → `calc.usp_EvaluateMDM_Employee`

Adding a third company = inserting rows + (only if its maths is genuinely new) one more
evaluation procedure. No existing object changes.

---

## 2. Schemas

| Schema | Purpose |
|--------|---------|
| `cfg`   | **Configuration** — the "policy builder": companies, business units, roles, products, policies, versions, slab sets/slabs, achievement scales, rules, multipliers. |
| `calc`  | **Execution** — employees, sales facts (engine input), runs, results, result lines, and the engine functions/procedures. |
| `audit` | **Traceability** — configuration change history and a step-by-step execution log. |

### Key tables
- `cfg.Policy` / `cfg.PolicyVersion` — versioned policies (Draft/Approved/Active/Archived, approver, dates).
- `cfg.PolicyComponent` — one block of a policy (quantitative, qualitative, a per-pack product, a brand incentive…).
- `cfg.SlabSet` + `cfg.Slab` — the heart. `SlabKind` + `CalcMethod` + `MetricType` describe *how* to read a slab; `cfg.Slab` holds the rows (bounds, amount or per-pack rate, the open "top" slab).
- `cfg.AchievementBonusScale` + `cfg.AchievementBonusPoint` — MDM's achievement% → bonus% ladder.
- `cfg.RuleDef` — declarative eligibility / disqualification / observation / growth / UCC gates.
- `cfg.Multiplier` — supervisor/RM factors (split, 1.5×, 0.825×, ÷ reporting MIEs).
- `cfg.FocusedBrandQualifier` — which brands count toward the MDL ALL_THREE/TWO/ONE tier.
- `calc.SalesActual` — the only *fact* input; the engine is a pure function of config + these rows.
- `calc.CalculationResult` / `…Detail` — per-employee totals and the line-by-line breakdown.

---

## 3. How to run

Run **00 → 07 in order** (SSMS or `sqlcmd`), or use `run_all.sql` in **SQLCMD mode**:

```
sqlcmd -S .\SQLEXPRESS -d master -E -i run_all.sql
```

Scripts 01–03 drop & recreate their tables, so the build is repeatable. `07_demo_examples.sql`
clears its own demo sales first and is safe to re-run on its own.

To calculate for your own data:

```sql
DECLARE @run INT;
EXEC calc.usp_RunPolicy
     @PolicyVersionId = <version>,   -- cfg.PolicyVersion
     @PeriodId        = <period>,    -- cfg.Period
     @RunId           = @run OUTPUT;
-- then read calc.CalculationResult / calc.CalculationResultDetail / audit.ExecutionLog for @run
```

---

## 4. Worked demo results (what `07` should print)

**MDL — Quarterly Q1-2026**

| Employee | Portfolio | Tier | Quant | Qual | **Total** |
|---|---|---|---|---|---|
| MDL-FM-001 (FM, BH-1, 1 team) | 102% | ALL_THREE | 125,000 | 75,000 | **200,000** |
| MDL-SM-002 (SM, BH-1, **2 teams** → ÷2) | 102% | ALL_THREE | 75,000 | 50,000 | **125,000** |
| MDL-TM-001 (TM, BH-2, 1 team) | 97.2% | TWO | 25,000 | 7,500 | **32,500** |

**MDM — Performance Bonus Q2-2026**

| Employee | Per-pack | Brand | Bottom-line | **Total** |
|---|---|---|---|---|
| MDM-MIE-001 (MIE, 1 team) | 274,700 | 21,000 | 40,000 | **335,700** |
| MDM-RM-001 (RM, **2 teams, 4 MIEs** → ×0.825 ÷4) | 118,119.38 | 0 | 40,000 | **158,119.38** |

Per-pack detail for MIE-001: GXR750 6,000u→62,400 · GXR500 4,000u→36,400 ·
GXR1000 2,500u→62,500 · Sitaphage 3,000u→113,400.

---

## 5. Calculation assumptions (where the PDFs were ambiguous)

These are encoded in the engine and the data; change them in config, not code.

1. **MDL bands** are read as `100% = [100.00,100.99]`, `101–105% = [101.00,105.99]`, `106%+ = [106.00,∞)`.
2. **MDL eligibility** (clause 6): portfolio value achievement **≥ 95%** gates *both* quantitative and qualitative.
3. **MDL observation month** (clause 8): each focused brand's follow-up month value must be **≥ 90%** of the preceding quarter's average monthly sales, else quant & qual = 0.
4. **MDL two-team supervisor** (clause 5): value incentive **split equally (×0.5)**.
5. **MDM per-pack** (`WholeQtyAtAchievedSlab`): within a band, `amount = units × rate`; at the open **Top** slab, `amount = TopBaseThreshold × (rate of the band just below top) + (units − TopBaseThreshold) × top rate` — matching the printed *"PKR r × units on top of N"*.
6. **MDM per-pack** is then scaled by the product's **achievement% → bonus%** (`cfg.AchievementBonusPoint`).
7. **MDM RM**: per-pack × (1.5 single team | 0.825 two teams) ÷ number of MIEs reporting; brand incentives are **not** multiplied.
8. **MDM Team-C bottom-line reward** is computed and clearly flagged, but team membership is not yet modelled — gate it by a team flag on `calc.Employee` before paying in production.

A representative **subset** of MDM products is seeded (Glucophage XR 500/750/1000,
Sitaphage 50/500, plus Azolam & Triphage brand incentives). The remaining ~25 ladders are
pure data entry into `cfg.Slab` — no code change.

---

## 6. Audit & versioning

- Every policy is a `cfg.PolicyVersion` with status + approver + effective dates; configuration changes are logged to `audit.ConfigHistory`.
- Every calculation is a `calc.ExecutionRun`; each employee's steps/gates/skips are logged to `audit.ExecutionLog`, so any paid figure can be reconstructed.

---

## 7. Roadmap (next deliverables)

1. **Web API (.NET 10, clean layered)** — thin layer over these procedures; EF Core maps only the `cfg.*` metadata for the builder screens; calculations always call the stored procedures.
2. **Blazor Web App (.NET 10)** — policy-builder UI (companies, versions, slab editor, rule editor), run console, results & audit viewer.
3. **Config history triggers** — populate `audit.ConfigHistory` automatically on `cfg.*` changes.
4. **Remaining MDM products** and the **MDL Knights monthly per-pack** policy (same `PerPackUnitSlab` model, `MonthlyPerPack` type).

### File index
| File | Contents |
|---|---|
| `00_create_database.sql` | Database + `cfg` / `calc` / `audit` schemas |
| `01_schema_core.sql` | Company, BU, roles, brands/products, policy, version, period |
| `02_schema_rules.sql` | Components, slab sets/slabs, achievement scale, rules, multipliers |
| `03_schema_execution_audit.sql` | Employee, sales facts, runs, results, audit/log |
| `04_seed_mdl.sql` | MDL quarterly policy (full BH-1 & BH-2) |
| `05_seed_mdm.sql` | MDM D&C performance bonus (representative subset) |
| `06_engine_functions_procs.sql` | Functions + MDL/MDM engines + orchestrator |
| `07_demo_examples.sql` | Sales facts, runs, and result read-outs |
| `08_mdl_engine_v2.sql` | Config-driven MDL engine: per-brand Observation Month + thresholds from config |
| `09_seed_mdl_bh1_real.sql` | **Real BH-1 Q1'26 load** (91 employees, PolicyVersion v2, period `Q1-2026-BH1`) |
| `10_ucc_schema_and_data.sql` | **Raw UCC counts** — `calc.UccMonthly` + `calc.UccPriorQuarter` + BH-1 Q1'26 data |
| `11_mdl_engine_v3.sql` | MDL engine with **dynamic UCC**: GOLM/GOLQ derived from the raw counts |
| `12_seed_mdl_knights.sql` | **Knights monthly policy** (`MonthlyPerPack`): 11 per-pack product components + 6 value-wise FM/SM/HOS brand-slot components (one per brand aggregate; Dowvent and Dowvent-S kept distinct) + cut-off/discount rules — all as `cfg.*` rows |
| `13_seed_knights_data.sql` | **Knights May'26 data**: 112 employees (TM/FM/SM/HOS) + per-product sales facts + 6 brand-aggregate rows/employee (brand value ach + Orpase/Cal One discount %) read from the Summary sheet (1,903 sales rows) |
| `14_knights_engine.sql` | **MonthlyPerPack evaluator** `usp_EvaluateMDL_Knights` — two role-exclusive paths: **(1) TM per-pack** = units × rate by value-ach band, per-brand discount cut-off + flat cap gated on **brand value achievement**; **(2) FM/SM/HOS value-wise** = fixed amount by brand value-ach band × designation, with an Orpase/Cal One discount-contribution deduction (full / 5% / 0). All config-driven via `ParamsJson`/slabs + dispatch wiring. Reconciles **TM 84/85 exact** (−0.14%) and **FM/SM/HOS 27/27 staffed exact** (the only gaps: 1 TM ~1,067 edge case; a vacant FM the sheet still credits 25,000) |
| `run_all.sql` | SQLCMD-mode runner for 00–14 |

### BH-1 Q1'26 (real data, validated)

`09` loads the 91-employee BH-1 Q1'26 dataset (from the source Excel) as **PolicyVersion v2**
and the engine reproduces the workbook **exactly — 91/91 on quantitative, qualitative and
total; total payout PKR 2,798,500.** The corrected business rules, all **configurable** (no
code), are:

- **Total Portfolio** = SUM(sales)/SUM(target) over **all non-new products** (focus + others) —
  loaded as the 3 focus families plus one residual `OTHER-BH1` non-focus product.
- **Observation Month is per focus brand**: a brand counts toward the quantitative tier only if
  `value-ach ≥ 94.5%` **AND** `April(follow-up)-ach ≥ 89.5%`. Driven by the component params
  `requireObservation` + `obThreshold` (editable in the builder; wired into both quant & qual).
- **Qualitative tier**: brand counts if `GOLM > 0` every month **AND** `GOLQ ≥ 14.5%`. These are
  now **derived dynamically** by the engine from the *raw* Unique Chemist Counts in
  `calc.UccMonthly` (monthly counts: Dec lead-in + Jan/Feb/Mar) and `calc.UccPriorQuarter`
  (the Q4'25 total). `GOLM(m) = UCC(m)/UCC(m-1) − 1`; `GOLQ% = 100·(ΣQ1 − PrevQtr)/PrevQtr`.
  Deriving these from the counts reproduces the workbook's own GOLM/GOLQ cells for all 91×3
  brand-rows (0 differences); payout stays **2,798,500** with the UCC data in the database
  instead of pre-computed flags. (Legacy `calc.SalesActual` UCC flags remain as a fallback for
  policies with no `UccMonthly` rows — e.g. the PV1 demo — so `07` is unaffected.)
- **Bands** use rounding boundaries (94.5 / 99.5 / 100.5 / 105.5%), stored on `cfg.Slab`.
- Thresholds live in `cfg.PolicyComponent.ParamsJson`, eligibility in `cfg.RuleDef`, amounts/bands
  in `cfg.Slab` — change them via the Policy Builder, not code.

> Note: on the target server `calc.Employee.EmployeeId` had lost its identity property (schema
> drift); `09` inserts explicit ids (guarded by `IDENTITY_INSERT`) so it works either way.
