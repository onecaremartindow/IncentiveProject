# Dynamic Incentive Policy Engine

A configurable incentive-policy engine for two pharma businesses — **MDL** (Martin Dow
Ltd, quarterly value-based) and **MDM** (BU D&C, per-pack performance bonus). Policies are
**data**, not code: slabs, bands, eligibility rules, multipliers and amounts all live in
SQL Server and can be changed without redeploying the app. All calculation logic runs in
SQL Server stored procedures; the .NET layers orchestrate and present.

## Architecture

```
Blazor Web App (.NET 10, Interactive Server)        src/IncentiveEngine.Web
        │  Cookie auth + role/company RBAC (enforced in the UI)
        │  typed HttpClient  →  ApiBaseUrl
        ▼
ASP.NET Core Web API (.NET 10, minimal APIs)        src/IncentiveEngine.Api
        │  IConfigService / IRunService / IAuthService / IDashboardService
        ▼
Infrastructure (EF Core 10, SQL Server)             src/IncentiveEngine.Infrastructure
        │  EF for cfg.* config reads + the slab edit;  ADO for calc.usp_RunPolicy
        ▼
SQL Server  —  database IncentiveEngine             database/   (00–17 scripts)
   cfg.*   configuration (the policy builder)
   calc.*  engine + results (usp_RunPolicy dispatches MDL/MDM/Knights/AG2 engines)
   audit.* config history + execution log
   auth.*  application login accounts (AppUser) + role-based company access
```

`IncentiveEngine.Domain` holds the DTOs shared by the API and the Blazor client.
EF Core is **database-first** here — it never creates or migrates the schema; the SQL
scripts in [`database/`](database/) own it (see [database/README.md](database/README.md)).

## Prerequisites

- .NET 10 SDK
- SQL Server with the `IncentiveEngine` database built from `database/` (00–17).
  Script `15_auth_users.sql` creates `auth.AppUser` and seeds the demo logins;
  `16_ag2_engine.sql` + `17_seed_ag2.sql` add the generic AG2 product-wise monthly policy
  (8 products + the Musidin Brand team unit-ladder earning), its engine, and 101 employees
  with 808 May'26 product-sales rows plus their Sales Unit / manager hierarchy.
- Connection string in [`src/IncentiveEngine.Api/appsettings.json`](src/IncentiveEngine.Api/appsettings.json)
  (`ConnectionStrings:IncentiveDb`). Currently points at the dev server used during build.

## Run it

```powershell
# from the repo root
./run-dev.ps1
# then open http://localhost:5090  (you'll land on the sign-in page)
```

### Sign in (demo accounts)

| Username | Password | Role | Sees |
|---|---|---|---|
| `admin` | `Admin@123` | Admin | **both** MDL & MDM |
| `mdl_user` | `Mdl@123` | Company User | MDL only |
| `mdm_user` | `Mdm@123` | Company User | MDM only |

Passwords are PBKDF2-SHA256 (100k iterations) hashed in `auth.AppUser`. **Change them
after first login** for anything beyond local demo. Access control is enforced in the
Blazor UI: a company user only ever sees their own company's policies, runs and analytics;
an admin gets a company filter on the dashboard.

Or manually, in two terminals:

```powershell
dotnet run --project src/IncentiveEngine.Api --urls http://localhost:5080
dotnet run --project src/IncentiveEngine.Web --urls http://localhost:5090
```

## What the UI does

- **Login** (`/login`) — cookie-authenticated sign-in. Unauthenticated requests to any
  page redirect here.
- **Dashboard** (`/`) — interactive analytical dashboard (Chart.js): KPI tiles (total
  payout, employees scored, eligibility rate, avg achievement), payout growth trend,
  incentive composition, company-wise performance, target vs. achievement, and top
  earners. Admins can filter by company; company users see only their own.
- **Policy Builder** (`/policies`, `/policies/new`, `/policies/{id}`) — **self-service** policy
  configuration designed for non-technical users. Every field carries an inline help bubble
  (the `i` badge) with a plain-language definition and a worked example.
  - **Create** a policy with a guided wizard (`/policies/new`): pick the company, choose an
    engine type from plain-language cards (each with a summary + example), name it, set the
    effective dates. It's saved as an editable **Draft**.
  - **Clone** — “Save as new version” deep-copies a working version's components, slabs, rules
    and multipliers into a new Draft. The safe way to revise a live policy: clone → tweak numbers
    → approve → activate.
  - **Lifecycle** — a **Draft → Approved → Active → Archived** workflow. Activating a version
    automatically archives any other active version of the same policy, so only one is ever live.
  - **Build from scratch** — on a Draft version you can add / edit / delete **components**,
    **slab tables** (with guided dropdowns for slab kind, calc method, metric and output, each
    with a live description), their **rows**, and **rules** (type, scope, metric, operator,
    threshold, effect, and which component they apply to). Role-group / product / brand pickers are
    scoped to the policy's company.
  - **Edit** — slab amounts are editable on any status; component thresholds and the
    observation-month rule are editable too. Structural add/delete is gated to Draft versions.
    Every change is logged to `audit.ConfigHistory`. Re-run to see the effect — no code change needed.
- **Reference Data** (`/setup`) — self-service setup for the building blocks policies refer to:
  add **business units** (per company), **brand families** (groups of SKUs, per business unit)
  and **products** (individual SKUs, optionally under a brand family). Every field has an inline
  help bubble; company users are scoped to their own company. Writes go through EF Core +
  `audit.ConfigHistory`, with duplicate-code and cross-unit validation.
- **Run Console** (`/run`) — pick a policy version + period, execute (`calc.usp_RunPolicy`),
  and see per-employee results, the line-by-line breakdown, and the execution log.

## Verified results (end-to-end, live DB)

| Company | Employee | Total (PKR) |
|---|---|---|
| MDL | Ayesha Khan (FM, BH-1) | 200,000 |
| MDL | Sana Malik (SM, 2 teams → ÷2) | 125,000 |
| MDL | Bilal Ahmed (TM, BH-2) | 32,500 |
| MDM | Hamza Raza (MIE) | 335,700 |
| MDM | Nadia Iqbal (RM, 2 teams, 4 MIEs) | 158,119.38 |

**AG2 Product-Wise Monthly Incentive May'26** — a generic, multi-product `AG2Monthly` policy:
one `AchievementBandPerPack` component per product (8 products — DOWMOXI, NAPROSYN, ESOMAX
Caps 20/40, ORZIT Tabs 250/500, ORZIT Suspension 15/30 ml), each with its own per-pack rate
grid (by value-achievement band × designation TM/FM/SM-HOS; ORZIT suspensions floor at 96%).
For each product: `ROUND(packs × rate)` where the rate is chosen by the value achievement %
**rounded to the nearest whole percent**. The engine reproduces the workbook's "Incentive
Amount" for **all 808 employee×product lines** exactly, across **101 employees**; per-product
and grand totals match to the rupee — product-wise total **PKR 1,635,234**.

A 9th component, **`TeamUnitLadderEarning` (Musidin Brand)**, adds the sheet's J/K/L "TM
Earning" block: each employee's Sales Unit is laddered to PKR (401–800 @16, 801–1500 @26,
1501+ @32) and paid by designation — a TM keeps 70% of their own, an FM earns 20% of their
TMs, an SM/HOS earns 10% of all TMs beneath them (fed by `calc.Ag2TeamUnit`: Sales Unit +
manager per employee). This reproduces the workbook's "TM to HOS Earning" column exactly
(**PKR 1,426,228**). Added on top of the product-wise incentive, every employee's engine
total equals the sheet's **"Total Incentive"** line-for-line — grand total **PKR 3,061,462**.
(The SFE clause remains a documented rule, applied in SFE review, not in this total.)

## API surface

| Method | Route | Purpose |
|---|---|---|
| POST | `/api/auth/login` | validate credentials → user + role + company |
| GET | `/api/dashboard?companyId=` | aggregated analytics for the dashboard |
| GET | `/api/companies` | list companies |
| GET · POST | `/api/setup/business-units` | list / create business units |
| GET · POST | `/api/setup/brand-families` | list / create brand families (per business unit) |
| GET · POST | `/api/setup/products` | list / create products (per business unit) |
| GET | `/api/periods?companyId=` | periods |
| GET | `/api/policy-versions?companyId=` | policy versions |
| GET | `/api/policy-versions/{id}` | full config (components/slabs/rules) |
| PUT | `/api/slabs/{id}` | change a slab amount (dynamic config) |
| POST | `/api/runs` | execute a policy → returns results |
| GET | `/api/runs` · `/api/runs/{id}` | run history / one run's results |

## Known issues / notes

- **Security:** the dev connection string uses `sa`. For anything beyond local dev, move it
  to user-secrets / environment variables and use a least-privilege SQL login scoped to
  `IncentiveEngine` (needs EXECUTE on `calc.*` procs + SELECT/UPDATE on the tables the app reads/edits).
- **Auth enforcement is UI-level.** RBAC (admin vs. company user, company scoping) is enforced
  in the Blazor app via cookie auth. The **Web API itself is still unauthenticated** (CORS is
  open) — it is an internal service. Next step for production: add auth to the API (bearer token
  the Web app forwards) and scope its queries server-side. Also change the seeded demo passwords.
- **DB resiliency / tooling:** EF Core uses `EnableRetryOnFailure` to ride out transient SQL
  connectivity drops. When running the `database/*.sql` scripts from a .NET tool, use
  `Microsoft.Data.SqlClient` **6.1.x+** — 6.0.x has a TLS handshake bug that times out against
  servers requiring encryption.
- **NuGet advisories (build warnings):** transitive `System.Security.Cryptography.Pkcs` (via
  `Microsoft.Data.SqlClient`) and `Microsoft.OpenApi` show CVE warnings. They don't affect the
  build; pin patched versions before production.
- **Team-C bottom-line reward** (MDM) is computed for everyone in the demo and flagged in the
  notes — add a team flag on `calc.Employee` and gate it before real payout.

## Roadmap

- ~~Full CRUD in the builder (create versions, components, rules, not just slab edits)~~ —
  **done**: guided create wizard, clone-as-new-version, Draft→Approved→Active→Archived lifecycle,
  and full component / slab-table / slab-row / rule add/edit/delete on Draft versions, all with
  inline field help. A blank policy can now be built to a runnable state entirely in the UI.
- `audit.ConfigHistory` triggers on all `cfg.*` changes.
- Remaining MDM product ladders + the MDL Knights monthly per-pack policy.
- ~~AuthN/AuthZ (admin vs viewer)~~ — **done** (cookie auth + role/company RBAC in the UI);
  remaining: secure the API too, user management (CRUD) in the UI, and an approval workflow
  for `PolicyVersion.Status`.
