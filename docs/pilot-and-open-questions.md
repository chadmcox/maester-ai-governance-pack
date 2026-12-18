# Pilot (Gap, Graph-only) + remaining open questions

> `MP.AIGOV.1001` was removed on Dec 4, 2026: the usage report it read has no agent activity column. What follows
> about it is the original plan.

The pilot and build-order sections are historical decisions, not the current pack scope. The pack now contains
many more Preview checks, including billing, MCP and non-Graph checks; the README lists them. Use the [README](../README.md) and
[check details](how-checks-work.md) for current behavior; the [open-items table](#open-items-dec-4-2026)
records remaining live questions. Offline unit tests do not close those questions.

## Original plan (historical, Nov 2026)

Revision 2 — approved for Phase 2 with the fixes below applied. Renumbered to
`MP.AIGOV.1001`–`1007` (contiguous; nothing has shipped, so no gap-numbering is
preserved from the prior draft).

## Recommended pilot (historical): 7 Gap findings, Graph-only (no Dataverse/Defender/billing)

Five of these (`.1001`, `.1002`, `.1003`, `.1006`, `.1007`) read the Package
Management API (`GET /copilot/admin/catalog/packages`), which is Graph v1.0 and
needs no Dataverse or Power Platform connection. **Corrected 2026-11-05 with a
live validation run**: reading this endpoint may require a Microsoft Agent 365
license depending on tenant, but against the (F7-licensed) test tenant the
earlier `403 Forbidden` turned out to be a consent gap, not a license gate —
once `CopilotPackages.Read.All` was properly consented, all five calls
succeeded with no separate license observed. **A 403 alone still does not
prove a license gap** — it is equally consistent with
`CopilotPackages.Read.All` never having been consented. All five
must Skip cleanly (not Fail) on a 403, using `SkippedBecause NotAuthorized` with a
message that names **both** possible causes explicitly, e.g.:

> "Couldn't read the Copilot package catalog (403). This may require a Microsoft
> Agent 365 license depending on tenant, and the CopilotPackages.Read.All
> permission — confirm both before re-running this check."

| Draft test ID | Title | Severity | Surface | Data source | Skip condition |
|---|---|---|---|---|---|
| `MP.AIGOV.1001` | Agent catalog adoption below a configurable threshold (default 5%) over the fixed D90 report period | Low | Agents | Graph beta `copilot/reports/getMicrosoft365CopilotUsageUserDetail(period='D90')`, `Reports.Read.All`. Report period is **fixed at D90** (not configurable); only the **5% threshold** is configurable. Carried over from `chadmcox/Copilot`: (1) run only when the package catalog reports ≥1 agent (so this also depends on the Package API, which may require an Agent 365 license depending on tenant), (2) skip when the report has fewer than 20 users, (3) the agent-activity column is undocumented — find it by name-matching columns containing both `Agent` and `Activity`, don't hard-code a column name | No Copilot usage license/report access; fewer than 1 agent in the catalog (also depends on the Package API); fewer than 20 reported users; no column matches the `*Agent*Activity*` name pattern |
| `MP.AIGOV.1002` | Blocked package has an open pending install/consent request | Low | Agents | Graph v1.0 `copilot/admin/catalog/packages` (`isBlocked` + `requestStatus`/`requestType` filters), `CopilotPackages.Read.All` | `NotAuthorized` (403 — may be no Agent 365 license depending on tenant, or `CopilotPackages.Read.All` not consented; message names both) |
| `MP.AIGOV.1003` | Agent assigned directly to users instead of via a group | Low | Agents | **Per-package only** — `GET /copilot/admin/catalog/packages/{id}` returns `allowedUsersAndGroups` and `acquireUsersAndGroups`; filter each to entries where `resourceType eq 'user'`. The list endpoint (`GET /copilot/admin/catalog/packages`) does **not** return these audience collections, so this must be a per-package detail call, not derivable from the list response | `NotAuthorized` (403 — license or consent, message names both) |
| `MP.AIGOV.1004` | Agent identity, blueprint, or blueprint principal has exactly one sponsor and zero owners (single point of failure) | Low | Agent identities / Blueprints / Blueprint Principals | **Extended to agent identities**, not just Blueprints/Blueprint Principals: agent identities also expose a `sponsors` relationship via `$expand=sponsors` (confirmed working — `chadmcox/Copilot` already uses this call shape). Rule applies uniformly across all three object types: sponsor count == 1 **AND** owner count == 0 | None identified (same base permission as MT.1205) |
| `MP.AIGOV.1005` | Classic Copilot Studio service principal has no corresponding Agent ID registration | Info | Agents without Agent ID | Graph v1.0 `servicePrincipals` filtered by Copilot Studio tags — `AgentCreatedBy:CopilotStudio`, `AgenticApp`, `AIAgentBuilder`, `AgenticInstance`, `power-virtual-agents-*` — cross-referenced against `microsoft.graph.agentIdentity` objects; tag-based, not a bot-list cross-reference | None identified |
| `MP.AIGOV.1006` | Agent display name or description is empty or a placeholder value | Info | Agents | Graph v1.0 `copilot/admin/catalog/packages` (`displayName`/`description`), `CopilotPackages.Read.All` | `NotAuthorized` (403 — license or consent, message names both) |
| `MP.AIGOV.1007` | Custom or external (non-Microsoft-published) package is available or deployed tenant-wide (`availableTo=allowedForAll` / `deployedTo=acquiredForAll`) | **High** | Agents | Graph v1.0 `copilot/admin/catalog/packages` (`availableTo`: `packageAllowStatus`, `deployedTo`: `packageAcquireStatus`, `type`, `elementTypes`), `CopilotPackages.Read.All`. **Corrected 2026-11-05 with a live validation run.** "Microsoft-published" is decided from the package's `type` property: the live tenant returns `firstParty`/`thirdParty` (never the literal string `microsoft`), so `type == 'firstParty'` (case-insensitive) is Microsoft-published; any other `type`, including blank/null, counts as custom/external. If `type` is blank, falls back to a `publisher` allowlist (`Microsoft Corporation`, `Microsoft`, `Microsoft 365`, `Microsoft Copilot Studio`) as a secondary signal only. Packages that aren't an agent or tool by `elementTypes` (Office add-ins/tabs, the "App" kind) are excluded first, matching `chadmcox/Copilot`'s `Get-PackageKind`/`Get-AgentToolsHealth.ps1` logic. Live run found 212 flagged packages tenant-wide. | `NotAuthorized` (403 — license or consent, message names both) |

Dropped from this pilot (not added back): billing/spending-policy findings remain
out of the pilot per your decision — they stay in the matrix as Gaps, not here.

All items should ship as `Lifecycle = 'Preview'` (matching Maester's own convention
for every MT.12xx agent-identity test) and use `SkippedBecause Custom` with a
pack-local `Get-AIGovSkippedReason` helper, mirroring `Get-MtAIAgentSkippedReason`,
except where `NotAuthorized` is the more precise built-in skip reason (the five
package-API-dependent items above).

## Phase 2 build order (historical)

**Build and validate now** (Graph only, no Agent 365 dependency):
- `MP.AIGOV.1004` (sponsors/owners — agent identities, blueprints, blueprint principals)
- `MP.AIGOV.1005` (classic SP without Agent ID, via service principal tags)

**Build, but mark NOT VALIDATED** until an Agent-365-licensed test tenant is
available to confirm the live schema and skip behavior:
- `MP.AIGOV.1001`, `MP.AIGOV.1002`, `MP.AIGOV.1003`, `MP.AIGOV.1006`, `MP.AIGOV.1007`

> **Update 2026-11-05:** all five were subsequently live-validated against an
> F7-licensed test tenant (no separate Agent 365 license needed; the Package API
> was reachable with `CopilotPackages.Read.All` alone). `.1007`'s classification
> logic was also corrected after live validation surfaced that `type` returns
> `firstParty`/`thirdParty`, not the literal `microsoft`. See each test's
> entry in docs/how-checks-work.md for its validation notes.

Skills and MCP stay fully out of scope until a licensed tenant confirms the
`elementType`/package-API schema (see coverage-matrix.md's "Skills and MCP —
surface redefinition" section).

The MT.1205/MT.1208 granular split stays in the matrix exactly as currently
written (four Covered rows for MT.1208, zero-sponsor-only scope for MT.1205).

> **Update — MCP built, Topic hygiene held:** the `elementType`/package-API
> schema was live-confirmed against the F7-licensed test tenant (`AgentConnectors`/
> `MCPServers` elementTypes, per-package `elementDetails[].elements[].definition`
> JSON holding `toolSource.remoteMcpServer.mcpServerUrl`). This unblocked two
> findings, both built and live-validated this round:
> - `MP.AIGOV.1008` — G20, MCP server endpoint reachable over plain `http://`.
>   Graph-only (`CopilotPackages.Read.All`), not Defender-dependent as the
>   matrix originally assumed. 37/37 live MCP packages were `https://`.
> - `MP.AIGOV.1009` — G14a, blueprint client secret nearing expiration (a
>   configurable `WarningDays` warning window, default 30, explicitly excluding
>   already-expired secrets since that's MT.1208's job).
>
> G21 (MCP server on a non-Microsoft host) was investigated and **dropped**:
> live data showed 37/37 MCP connectors in the test tenant are on non-Microsoft
> SaaS hosts, which is inherent to using third-party tools, not an anomaly, and
> fully overlaps with `.1007`'s custom/external classification — no
> differentiating signal.
>
> G12–G14 (Topic hygiene via Dataverse) remain **held**: `botcomponent`'s
> schema was confirmed from Microsoft Learn docs alone (`componenttype=9` is
> "Topic (V2)", `createdon`/`modifiedon`/`data` are real fields), but live
> Dataverse access to this test tenant requires an interactive Azure sign-in
> that isn't available in this environment, and G13 (topic scope boundary)
> additionally depends on an undocumented JSON property inside the opaque
> per-topic `data` blob. All three are deferred until a live Dataverse
> connection can validate the design — not built this round.

> **Update — Skills/MCP batch two, three more built and live-validated:** after the
> PR #6 review fixes (`.1008`/`.1009` redaction, failure counting, keyCredentials,
> Control attribute), the schema was extended to cover tool annotations and agent
> skills, both confirmed live against the same F7-licensed test tenant:
> - `MP.AIGOV.1010` — G21b, MCP server host not on a configurable `-AllowedHosts`
>   allowlist (default Microsoft domains only). Replaces the earlier dropped G21
>   with a tunable design: 37/37 packages flag today against the unreviewed
>   default allowlist, but an admin can curate it as vendors are approved so only
>   genuinely new hosts surface going forward.
> - `MP.AIGOV.1011` — G23, MCP tool with `destructiveHint`/`openWorldHint` inside
>   a tenant-wide package (`availableTo`/`deployedTo`, same signal as `.1007`).
>   Live run found `openWorldHint: true` tools in "Moody's Credit MCP", a
>   tenant-wide package — true positive.
> - `MP.AIGOV.1012` — G24, agent skill with a weak/empty `frontmatter.description`
>   (configurable `-MinDescriptionLength`, default 40) or `expose_skill_to_copilot`
>   tenant-wide. First finding built against the `AgentSkills`/`SKILL.md` value
>   confirmed to exist in this tenant's catalog (32 packages).
>
> All three executed live via `Invoke-Maester` (not just manual Graph queries) and
> Failed as expected (true positives) against the test tenant.

> **Update — Billing batch built and live-validated:** G15/G16/G18 were picked up
> after confirming the beta `spendingPolicy` schema directly from the Graph
> `$metadata` (not just sample responses): exactly two concrete subtypes exist,
> `allUsersSpendingPolicy` and `selectedGroupsSpendingPolicy` (the latter's
> `assignedGroups` navigation property is only reachable via an explicit
> type-cast path segment, `.../{id}/microsoft.graph.selectedGroupsSpendingPolicy/
> assignedGroups` — a plain `$expand` and a bare sub-path both 400). This was a
> delegated-permission-only surface when noted (Fixed Dec 14, 2026, issue #84:
> Microsoft Learn now lists Application permission for both cost-management reads).
> - `MP.AIGOV.1013` — G15, enabled spending policy with an unbounded
>   `periodLimit`. Live run (via `Invoke-Maester`, not just a manual query)
>   **Failed**: all 8 currently-enabled policies in the test tenant were
>   unlimited — true positive.
> - `MP.AIGOV.1014` — G16, group backing a `selectedGroupsSpendingPolicy` with
>   fewer than 2 owners or a blank description. Live run **Failed**: all 8
>   distinct backing groups had zero owners, several also had no description —
>   true positive.
> - `MP.AIGOV.1015` — G18, same group assigned to more than one enabled policy
>   at once. Live run **Passed**: zero overlaps found in the test tenant — a
>   well-formed true negative, not evidence the condition can't occur.
>
> G17 (members assigned directly to a policy, bypassing group) was investigated
> and **dropped**: the full `$metadata` read found no per-user, non-group
> assignment subtype anywhere in the `spendingPolicy` hierarchy — same
> disposition as the earlier-dropped G21 (a design that turned out not to map to
> any real, buildable Graph-API condition, not a gap in effort).

**Optional, not required for Phase 2 to start:** draft an upstream issue against
`maester365/maester` for the declared-vs-shipped severity mismatch found in both
`Test.MT.1118.ps1` (declared `Medium`, emits `Severity 'High'`) and
`Test.MT.1208.ps1`'s first condition (same pattern).

## Decisions already made (carried over, not re-asked)

- Pack code: `AIGOV` — checked `packs.maester.cloud`'s public index; unclaimed.
- Repo created: `chadmcox/maester-ai-governance-pack`, public, MIT license.
- Billing excluded from the pilot (still in the matrix as Gaps).
- Revision 2 approved for Phase 2, with the fixes in this document applied.

## Open items (Dec 4, 2026)

| Item | What is unknown | How to close it |
|---|---|---|
| Power Platform inventory as a service principal (`MP.AIGOV.1057`–`1067`) | **Untested.** All live runs were signed in as a user. Microsoft documents Entra roles for viewing the inventory, but not what a service principal needs to query `PowerPlatformResources` through Azure Resource Graph | Sign in as the service principal and run `PowerPlatformResources \| where type =~ 'microsoft.powerplatform/environments' \| count`. Expect at least 1. Record the roles it held |
| `sharedWithViewers.entireTenant` (`MP.AIGOV.1058`) against MT.1113's access control policy | **Not checked.** The two tests read different fields from different sources, so they may disagree about the same agent | In the environment Maester's Dataverse connection reads, share one test agent with the whole tenant, publish it, then compare `entireTenant` with its access control policy. Repeat with the policy set to `Any` and no tenant-wide share |
| The package list returns only titles with an agent unless filtered ([List packages](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list)) | **Confirmed live Dec 4, 2026** (one test tenant, `v1.0`): unfiltered 502, tool filter 603, 481 only in the filtered result. 56 of those were reachable by users: 52 Microsoft-published and 4 published by the organization | Closed in pack 0.20.0: see [how the package catalog is listed](how-checks-work.md#catalog-listing) |
| Agent adoption (was `MP.AIGOV.1001`) | **Live Dec 4, 2026**: the Copilot user usage report has no agent activity column, so the test could never pass or fail. Removed in pack 0.21.0 | Build a check only if a documented agent usage API is found |
| Usage of tool packages (`MP.AIGOV.1020`) | **Seen live Dec 4, 2026**: 4 of 4 organization-published packages with tools or skills and no agent returned no `activeUsers` or `lastUsedDateTime` | Pack 0.21.0 doesn't judge them. Unknown whether Microsoft reports tool usage anywhere else |
| Tenant-wide skill exposure (`MP.AIGOV.1012`) | Live Dec 4, 2026: 70 flagged skills came from 10 packages | Closed in pack 0.21.0: one row per package |
| Package `version` (`MP.AIGOV.1073`) | Microsoft says it's "Not updatable after creation". Unknown whether a published update changes it | Publish an update to a test agent and compare `version` before and after |
| Package [`owners`](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/packageaccessentity) (departed-owner check, built later as `MP.AIGOV.1087`) | **Partly answered live Dec 4, 2026** (one test tenant): filled on 3 of 3 `shared` packages and empty on 5 of 5 `lob` packages, the same in `v1.0` and `beta` detail. Unknown whether it stays correct after ownership moves | A check is possible for `shared` packages only: fail when no listed owner is an enabled user. It couldn't judge `lob` packages. Built in pack 0.24.0 as [`MP.AIGOV.1087`](how-checks-work.md#mp-aigov-1087). Since Dec 18, 2026 an empty owners list fails only on `custom` and `shared` packages; `lob` packages with no owners listed are named, not judged. Not yet validated live |
