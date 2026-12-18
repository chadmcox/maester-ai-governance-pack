# How each check works

This page holds the details behind each check: what it reads, the exact pass and fail rules, its settings, and
the notes from live and seeded test runs. The test pages in the Maester report only say why each check matters
and how to fix it.

## Offline validation and Azure list completeness

Run the [repository validation commands](../README.md#validate-this-repository-locally) to exercise all check
functions with mocked data and validate documentation links. These tests do not rerun the historical live
results recorded below.

Azure Resource Manager list calls made through `Invoke-AIGovAzureList` follow every `nextLink`, with no
100-page cutoff. An authorization denial on any page makes that entire list unreadable; repeated links
throw rather than loop. Callers handle it as an unread account or scope, not as a complete list with no
findings. When a check finds nothing but some accounts or scopes couldn't be read, it skips as a partial check.
Findings from readable accounts are still reported, with a note. A partial result is not tenant-wide assurance.

**Fixed Dec 14, 2026 (issue #108):** `Invoke-MtAzureRequest` returns `$null` only for 401 and 403. For other errors it returns the error body, which the helper read as an empty list. A response without `value` now throws, so callers report the data as unread. An initiative definition read that returns an error body is treated as unread too.

## Permission metadata

Each check lists what it needs in its `Permission` metadata as `Service:Kind:Name`. Every element of the list is needed. `|` inside an element, with a space on each side, joins alternatives where one is enough ([Maester test attributes](https://maester.dev/docs/writing-tests/)). Graph permissions use the kind `Scope` (delegated or application), or `DelegatedScope` when Microsoft supports signed-in use only.

**Fixed Dec 14, 2026 (issue #133):** permissions that are all required were joined with `|`, which reads as "any one of these", and the kind was `Application`, which Maester doesn't define. No check asks for a different permission than before.

**Changed Dec 18, 2026:** the checks that read other services now declare the roles they need, using the kinds in Maester 3.0.0's service registry: `Azure:Role` (an Azure RBAC role), `SecurityCompliance:Role` (a Microsoft Purview role or role group) and `SharePointOnline:Role`. `Graph:Role` is a Microsoft Entra role by display name. The Power Platform API isn't in Maester's registry, so its permissions keep the pack's own `PowerPlatform:Delegated` form, which Maester records as written for a pack. The roles are the ones `catalog.csv` already listed (see the table below), now also in the metadata:

- `MP.AIGOV.1045`–`1048`, `1056`, `1080`, `1082`–`1084`: `Azure:Role:Reader`. `1103` and `1104` (added Dec 18, 2026) declare it too.
- `MP.AIGOV.1043`, `1044`, `1091`: the Purview roles in the table below.
- `MP.AIGOV.1049`–`1051`: `SharePointOnline:Role:SharePoint Administrator`.
- `MP.AIGOV.1054`: Security Reader or Global Reader (Entra), or Azure Reader on `/providers/Microsoft.aadiam` for a service principal.
- `MP.AIGOV.1089`: AI Reader or Global Reader for the inventory, as the other Power Platform inventory checks declare, and `Licensing.Allocations.Read` or the Power Platform Administrator role.
- `MP.AIGOV.1090`: `Licensing.BillingPolicies.Read` or the Power Platform Administrator role, and Cost Management Reader or Reader on the billing subscriptions.

Maester records `Permission` and doesn't enforce it, so no check reads anything new. Least privilege for these roles hasn't been tested in a live tenant.

## Shared rules used by several checks

**Fixed Dec 14, 2026 (issue #62):**

- Tenant text in result tables (names, publishers) is HTML-encoded and has backslashes, backticks, asterisks and square brackets escaped, so a display name can't show up as a link with different text. A bare URL in a name can still be clickable, and shows where it goes.
- A group, owner or identity counts as deleted only on a 404 or Graph's "Resource ... does not exist" message, not on a 400 such as "Property ... does not exist".
- The unclear-name rule (`MP.AIGOV.1023`) no longer matches Demographics, democracy, demolish or testimonial words, or a name ending in "Agent 365".
- Dates with no time zone are read as UTC, and the year-1 value some APIs send for "never" is read as no date.
- A Microsoft 365 Copilot license counts as working only when a Copilot service plan that the SKU contains is turned on.

**Fixed Dec 18, 2026 (issue #174):** in Maester 3.0.0 a result's severity comes from the run config first, then the
`Severity` in the check's `[MaesterTest]` attribute, and only then from the `-Severity` the check passes to
`Add-MtTestResultDetail`. Checks that rate each run by its worst finding were showing their fixed severity instead,
too high or too low (for example High for a Low-only 1016 result, or Medium for a High 1015 finding). These checks no longer declare a fixed severity,
so the result shows the highest finding the run reported: `MP.AIGOV.1005`, `1015`, `1016`, `1017`, `1019`, `1021`, `1022`, `1024`, `1025`, `1026`, `1027`, `1033`, `1034`, `1039`, `1040`, `1041`, `1043`, `1071`, `1079`, `1094`, `1098` and `1099`. A repository test keeps a check from
declaring one severity and reporting another.

- A passed or skipped result from these checks has no severity. Their `catalog.csv` severity is the usual rating, not a fixed one.
- A run that selects tests by severity uses the declared value, so it doesn't pick these checks. Select them by tag or ID instead.
- A `Severity` set for one of them in your run config still wins over the finding.

## Thresholds you can change

**Fixed Dec 14, 2026 (issue #100):** these values were plain parameters that `maester-config.json` couldn't reach. They are now `GlobalSettings` with the same defaults: `AIGOV.BlueprintCredentialWarningDays` (1009), `AIGOV.PlaceholderNamePatterns` (1006), `AIGOV.MicrosoftPublishers` (1007), `AIGOV.MinSkillDescriptionLength` (1012), `AIGOV.MinGroupOwners` (1014 and 1021, one value for both), `AIGOV.StaleAgentDays` (1020 and 1024, one value for both), `AIGOV.MinPerUserCredits` (1025), and `AIGOV.InactiveMemberDays`, `AIGOV.LicensedSpendingServices`, `AIGOV.CopilotServicePlanIds` (1032). Defaults and meanings are in the [README settings table](../README.md#tests).

Learn gives `cowork` and `workIQ` as examples of a spending policy `serviceId` ([spendingPolicyServiceSetting](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicyservicesetting)). It says Code needs a Microsoft 365 Copilot license, but doesn't publish its `serviceId`, so the `code` default of `AIGOV.LicensedSpendingServices` isn't confirmed. Check the `serviceId` values your policies return.

## Copilot package catalog license

**Fixed Dec 14, 2026 (issue #67):** the skip message said a Microsoft Agent 365 license may be needed "depending on tenant". Microsoft Learn says access to the Package Management API [requires a Microsoft Agent 365 license](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list), and the message now says so. The live notes below record what was seen on one test tenant in November 2026 and aren't a licensing statement. A 403 can also mean `CopilotPackages.Read.All` wasn't consented.

## Catalog permissions and links

**Fixed Dec 14, 2026 (issue #98):** [`catalog.csv`](../catalog.csv) now lists a permission for every check and links the current package and risky agent API pages. The Purview, Azure and SharePoint entries are roles, not Graph scopes, and haven't been tested as least privilege in a live tenant:

| Checks | Listed | Basis |
|---|---|---|
| 1043 | View-Only DLP Compliance Management (Purview role) | [Purview role that views DLP policies](https://learn.microsoft.com/defender-office-365/scc-permissions#roles-in-microsoft-defender-for-office-365-and-microsoft-purview) |
| 1044 | Organization Configuration (Purview role) | [Learn names it for creating and changing retention policies](https://learn.microsoft.com/purview/audit-log-retention-policies#before-you-create-an-audit-log-retention-policy) and names no read-only role |
| 1091 | View-Only Retention Management (Purview role) | [Learn names it as the read-only role for retention policies](https://learn.microsoft.com/purview/get-started-with-data-lifecycle-management#permissions-for-retention-policies-and-retention-labels) |
| 1045–1048, 1056 | Reader on subscriptions | What the checks' skip messages ask for |
| 1049–1051 | SharePoint Administrator | [Get-SPOTenant](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/get-spotenant?view=sharepoint-ps) requires it |
| 1054 | Security Reader or Global Reader, or Reader (Azure role) | What the check's skip message asks for. A service principal needs Reader on `/providers/Microsoft.aadiam`, as in [Maester's setup](https://maester.dev/docs/sections/create-entra-app#optional-grant-permissions-to-azure) |

<a id="agent-id-permissions"></a>

## Permissions for Agent ID reads

**Fixed Dec 14, 2026 (issue #43):** the checks that list Agent ID objects now declare the permissions Microsoft Learn lists for those calls. `Application.Read.All` is still declared: some calls require it (blueprint and blueprint principal sponsors, owners, federated credentials), Learn lists it as a higher privileged permission for others, and no app-only live run has shown it can be dropped.

| Read | Application permission |
| --- | --- |
| [List agent identities](https://learn.microsoft.com/graph/api/agentidentity-list?view=graph-rest-1.0) | `AgentIdentity.Read.All` |
| [List blueprints](https://learn.microsoft.com/graph/api/agentidentityblueprint-list?view=graph-rest-1.0) | `AgentIdentityBlueprint.Read.All` |
| [List blueprint principals](https://learn.microsoft.com/graph/api/agentidentityblueprintprincipal-list?view=graph-rest-1.0) | `AgentIdentityBlueprintPrincipal.Read.All` |
| [List agent identity sponsors](https://learn.microsoft.com/graph/api/agentidentity-list-sponsors?view=graph-rest-1.0) | `AgentIdentity.ReadWrite.All` (a write permission) |
| [Custom security attributes on agent identities](https://learn.microsoft.com/graph/api/serviceprincipal-get?view=graph-rest-1.0#permissions-for-specific-scenarios) (`MP.AIGOV.1097`) | `CustomSecAttributeAssignment.Read.All`; a signed-in user also needs an attribute assignment role |

> [!IMPORTANT]
> Learn lists no read-only permission for agent identity sponsors, and lists delegated access as not supported. The pack doesn't request `AgentIdentity.ReadWrite.All`: it isn't in the manifest or `catalog.csv`. Grant it to the app only if you accept a write permission for `MP.AIGOV.1004` and `1036`. Without it, when the sponsor read is denied, `1004` still checks blueprints and blueprint principals and skips as partial if it finds nothing, and `1036` skips.

> [!NOTE]
> No app-only live run of these permissions has been recorded yet.

<a id="mp-aigov-1002"></a>

## MP.AIGOV.1002: Blocked package has an open pending install or consent request

> [!NOTE]
> **Validated** 2026-11-05 against a real Microsoft 365 test tenant (F7-licensed; the package
> catalog API was reachable with `CopilotPackages.Read.All` alone). The run correctly **Passed**:
> no blocked package had an open pending install or consent request. The `requestStatus`/
> `requestType` field names matched the live schema.

Checks whether a package the tenant has blocked (`isBlocked`) still has an open pending install or
consent request (`requestStatus`/`requestType`). A pending request against a blocked package means a
user can still be waiting on, or an admin can still approve, an install the tenant already decided to
block.

**Fixed Dec 10, 2026 (issue #77):** the check now reads the request queue with `$filter=requestStatus eq 'pending'` and counts only `pending` as open. It used to list the ordinary catalog and treat anything except `none`, `completed`, `cancelled` or `denied` as open, so `approved` and `rejected` requests would have been reported. Learn: only a `requestStatus` or `requestType` filter returns the requested packages, and the values are `pending`, `approved` and `rejected` ([List packages](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list), [copilotPackage](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage)). Not yet confirmed live: the tool variant below.

**Fixed Dec 14, 2026 (issue #118):** without an `elementTypes` filter that includes `AgentConnectors`, a request filter returns only titles that contain an agent ([List packages, filter by request properties](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list)). The check now also reads `requestStatus eq 'pending' and elementTypes/any(e:e eq 'AgentConnectors')`, counts each package once, and skips as a partial check when that second read fails and nothing was found.

**Fixed Dec 18, 2026 (issue #175):** a live run returned HTTP 400 ("The requested-agent request is invalid") on both request reads, so the check errored. Graph rejects `$select` on a request-filtered list; the same filters without it return 200. The check no longer sends `$select`. Not yet confirmed live: a blocked package with a pending request.

<a id="mp-aigov-1003"></a>

## MP.AIGOV.1003: Agent is assigned directly to users instead of via a group

**Fixed Dec 14, 2026 (issue #92):** `sharedWithUsersAndGroups` on [`copilotPackageDetail`](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackagedetail) is now read too, and a detail response with none of the three audience collections counts as not read (partial check or error, never a pass). Not yet confirmed on a live tenant.

**Fixed Dec 14, 2026 (issue #94):** packages that are blocked or allowed for no one are now skipped, as in the other package checks.

> [!NOTE]
> **Validated** 2026-11-05 against a real Microsoft 365 test tenant (F7-licensed; the package
> catalog API was reachable with `CopilotPackages.Read.All` alone). The run correctly **Failed**
> (true positive), finding 1 real package ("Copilot Code") with a directly assigned user. The
> per-package detail call's `allowedUsersAndGroups`/`acquireUsersAndGroups` field names and
> `resourceType` values matched the live schema. This test is slow (iterates every package's detail
> individually) — expect several minutes against a catalog with hundreds of packages.
>
> Nov 18, 2026: a throttled run passed even though some package reads had failed. Fixed: unread packages are now
> counted. If none can be read the test skips with an error; if the rest are clean it skips as a partial check;
> beside a finding it notes how many weren't read.

Checks whether an agent is assigned directly to individual users instead of through a group. The
audience collections (`allowedUsersAndGroups`, `acquireUsersAndGroups`, `sharedWithUsersAndGroups`) are only returned by the
per-package detail call (`GET /copilot/admin/catalog/packages/{id}`) — the list call does not return
them, so this test reads every package's detail individually. A direct user assignment has no group
to audit membership through and no single place to see who has access.

**Fixed Dec 14, 2026 (issue #69):** the check now also reads packages that hold only tools (MCP servers and skills), which the unfiltered catalog list leaves out.

<a id="mp-aigov-1004"></a>

## MP.AIGOV.1004: Agent identity, blueprint, or blueprint principal has exactly one sponsor and zero owners

**Changed Dec 18, 2026:** the title no longer ends in "(Preview)"; `Lifecycle = 'Preview'` already says so.

> [!NOTE]
> **Validated** 2026-11-05 against a real Microsoft 365 test tenant (Graph only, no Agent 365
> license). The run correctly found 10 real Agent Identity / Agent Identity Blueprint objects with
> exactly one sponsor and zero owners, with accurate object IDs, display names, and object types in
> the result table.

**Fixed Dec 14, 2026 (issue #44):** a single group sponsor is no longer flagged, because [all members of a sponsor group have sponsor rights](https://learn.microsoft.com/entra/agent-id/agent-owners-sponsors-managers#sponsors). The check overlaps `MP.AIGOV.1036` only in subject: this one warns before accountability is lost (one non-group sponsor, no owner), `1036` reports that it already is (no active sponsor).

Checks every Agent Identity, Agent Identity Blueprint, and Blueprint Principal for exactly one
assigned sponsor, not a group, and zero owners. A sponsor provides organizational accountability for why the agent
exists; an owner can administer the object itself. An object with one sponsor and no owners is a
single point of failure: if that one person leaves or is disabled, nobody with a formal relationship
to the object remains.

Graph only — this test does not need a Microsoft Agent 365 license.

<a id="mp-aigov-1005"></a>

## MP.AIGOV.1005: Classic Copilot Studio service principal has no corresponding Agent ID registration

**Changed Dec 18, 2026:** the title no longer ends in "(Preview)"; `Lifecycle = 'Preview'` already says so.

> [!NOTE]
> **Validated** 2026-11-05 against a real Microsoft 365 test tenant (Graph only, no Agent 365
> license). The run passed clean: no classic Copilot Studio service principal in the test tenant was
> missing an Agent Identity or Blueprint Principal registration.

Checks for classic Copilot Studio service principals — tagged `AgentCreatedBy:CopilotStudio`,
`AgenticApp`, `AIAgentBuilder`, `AgenticInstance`, or a `power-virtual-agents-*` tag — that have no
corresponding Agent Identity or Agent Identity Blueprint Principal registration.

**Fixed Dec 14, 2026 (issue #88):** the check used to say there is no in-place way to convert these. Microsoft now documents an [in-place migration](https://learn.microsoft.com/microsoft-copilot-studio/govern-migrate-api-entra-agent-identity) (preview) for Copilot Studio agents that use an app-registration identity, and says it is migrating them automatically. To migrate sooner, use the recommendation in the Power Platform admin center or the Power Platform API. The migration covers Copilot Studio agents, not every service principal this check can list (for example apps on `AIGOV.KnownAgentAppIds`). Whether a migrated agent's old service principal still carries these tags hasn't been checked live.

Graph only — this test does not need a Microsoft Agent 365 license.

**Added Dec 8, 2026 (not yet validated live):** `AIGOV.KnownAgentAppIds` reports listed apps that run as ordinary service principals (Medium).

**Fixed Dec 14, 2026 (issue #69):** the pass message now says what was checked: service principals with a Copilot Studio agent tag, plus the app IDs in `AIGOV.KnownAgentAppIds`. An agent with none of those tags isn't found.

<a id="mp-aigov-1006"></a>

## MP.AIGOV.1006: Agent display name or description is empty or a placeholder value

> [!NOTE]
> **Revalidated** Nov 18, 2026: correctly **Failed** (true positive), reporting three agents built
> in this tenant with missing or placeholder metadata under the revised ownership scope.

> [!NOTE]
> **Validated** 2026-11-05 against a real Microsoft 365 test tenant (F7-licensed; the package
> catalog API was reachable with `CopilotPackages.Read.All` alone). The initial run against the live
> schema **errored**: `description` is not a valid property on `microsoft.graph.copilotPackageDetail`
> (Graph returned HTTP 400). The real fields are `shortDescription` and `longDescription`. The test
> was fixed to select and check both fields (empty counts only if both are blank), then re-run and
> correctly **Failed** (true positive), finding 3 real packages with an empty description.

> **Revised** 2026-11-11: now checks only packages built in this tenant (`type` not firstParty,
> microsoft, thirdParty or external). A live run flagged vendor catalog entries such as "Box" and
> "Coachello", whose names and descriptions only the vendor can change. Re-validation pending.

Checks whether an agent built in this tenant has an unclear or placeholder display name (test, demo, copy, draft,
untitled, and similar), or a description that is under 20 characters or repeats the name. Without a clear name and
description, reviewers and users have nothing to judge the agent's purpose by.

**Fixed Dec 14, 2026 (issue #69):** the check now also reads tool-only packages, applies the shared unclear-name rule together with `AIGOV.PlaceholderNamePatterns`, and flags a description under 20 characters or one that repeats the name (it used to flag only empty ones). Expect more findings.

<a id="mp-aigov-1007"></a>

## MP.AIGOV.1007: Custom or external package is available or deployed tenant-wide

**Fixed Dec 14, 2026 (issue #40):** both `microsoft` (Learn's [`packageType`](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage) value) and `firstParty` (observed live) now count as Microsoft-published. `external`, `shared` and `custom` are reported. Before, a `microsoft` package would have been reported as custom.

> [!NOTE]
> **Validated** 2026-11-05 against a real Microsoft 365 test tenant (F7-licensed; the package
> catalog API was reachable with `CopilotPackages.Read.All` alone, so this endpoint may require a
> Microsoft Agent 365 license depending on tenant). The run correctly **Failed** (true positive),
> finding 212 real custom/external packages available or deployed tenant-wide (for example
> "Tavily", "SAP Joule", "Creately"). Sampled packages showed `type: thirdParty` with varied
> `elementTypes` (for example `AgentSkills;AgentConnectors;DeclarativeCopilots;ToolPlugins` for
> "Moody's Credit MCP", and `DeclarativeCopilots;AgentConnectors;MCPServers` for "Tavily"). Three
> Microsoft-published packages ("Sales", "Service", "Frontline Agent (Preview)") were observed with
> `type: firstParty`, not the literal string `microsoft` — the classification below uses the
> observed `firstParty` value instead of assuming a different literal.

Checks whether a custom or external (non-Microsoft-published) package is available or deployed
tenant-wide (`availableTo` indicating `allowedForAll`, or `deployedTo` indicating `acquiredForAll`).
A package is treated as Microsoft-published when its `type` property equals `firstParty`
(case-insensitive); any other value — including a blank or null one — counts as custom/external. If
`type` itself is missing, the check falls back to an explicit `publisher` allowlist (`Microsoft
Corporation`, `Microsoft`, `Microsoft 365`, `Microsoft Copilot Studio`) as a secondary signal.
Packages that aren't an agent or a tool by `elementTypes` (Office add-ins and tabs, i.e. the "App"
kind) are out of scope and excluded before the custom/external check runs. A custom or external
agent going out to the whole tenant by default skips the deliberate, scoped rollout that kind of
agent should get.

**Changed Dec 18, 2026 (issue #66):** [`MP.AIGOV.1100`](#mp-aigov-1100) fails the tenant-wide packages that Agent 365 classifies as `Unmanaged`, any publisher type. A tenant-wide unmanaged custom package shows up in both checks; start with those.

<a id="mp-aigov-1008"></a>

## MP.AIGOV.1008: MCP server endpoint should not be reachable over plain HTTP

**Fixed Dec 14, 2026 (issue #146):** results and skip reasons now count why packages couldn't be evaluated: detail read failed, an [`openApiConnector`](https://learn.microsoft.com/microsoft-365/extensibility/schema/root-agent-connectors-tool-source-open-api-connector) tool source (not read by this check), or a missing or unreadable definition. These packages still never produce a pass.

**Fixed Dec 14, 2026 (issue #112):** a package whose server definition is missing, empty or an unrecognized shape now counts as not evaluated, so the check doesn't pass on it.

> [!NOTE]
> **Validated** 2026-11-06 against a real Microsoft 365 test tenant (F7-licensed), and re-validated
> after adding scheme/host-only redaction and failure counting. The run correctly **Passed** (true
> negative): 37 packages had an MCP server element, and all 37 observed `mcpServerUrl` values were
> `https://` (sample hosts: `mcp.maestrolabs.com`, `mcp.tavily.com`, `mcp.asana.com`, `mcp.xero.com`,
> `mcp.factset.com`). This confirms the `elementDetails` `AgentConnectors` schema and the
> URL-scheme check both work; a zero-finding result here is the expected negative case for this
> tenant, not evidence the check is broken. The redaction and failure-counting logic ran without
> error, but no package in this tenant triggered a detail-call or parse failure, so that specific
> code path has not been exercised live.

Checks whether any MCP server endpoint referenced by an installed package is reachable over plain
`http://` instead of `https://`. The URL comes from the per-package detail call (`GET
/copilot/admin/catalog/packages/{id}`), specifically the `elementDetails` entry with `elementType`
`AgentConnectors`, whose `elements[].definition` (a JSON string) contains
`toolSource.remoteMcpServer.mcpServerUrl`. An agent calling an MCP server over plain HTTP sends tool
inputs and outputs — which may include sensitive data pulled into the conversation — without
transport encryption, exposing them to interception on the network path.

The result table never shows the full `mcpServerUrl`: only the scheme and host (e.g.
`http://example.com`) are reported, since the path, query, fragment, and any embedded userinfo may
carry tenant- or tool-specific identifiers. If a package's detail call or definition parse fails,
it is counted but does not fail the whole test; the result notes how many packages could not be
evaluated. If every package with an MCP server element fails to evaluate, the test skips with
`Error` rather than reporting a false pass.

**Fixed Dec 10, 2026 (issue #93):** the MCP server URL comes from the undocumented `definition` JSON. When packages list `MCPServers` but no URL can be read from any definition, the check now skips (the shape may have changed) instead of passing. A detail-read or parse failure with no finding now skips as a partial check. URLs are parsed with `[uri]::TryCreate` (absolute only), and `ws://` counts as unencrypted like `http://`.

<a id="mp-aigov-1009"></a>

## MP.AIGOV.1009: Agent Identity Blueprint credential should not be nearing expiration

> [!NOTE]
> **Revalidated** Nov 18, 2026: correctly **Failed** (true positive), with one credential inside the
> 30-day window. Independent reads found two active secrets and no certificates. One secret now
> has about 30 days remaining versus 42 days at the earlier validation date, consistent with elapsed
> time rather than changed test logic.

> [!NOTE]
> **Validated** 2026-11-06 against a real Microsoft 365 test tenant (F7-licensed), and re-validated
> after adding certificate (`keyCredentials`) support. The run correctly **Passed** (true
> negative): 6 Agent Identity Blueprints were found, 2 of which have an active client secret, and
> neither secret falls within the 30-day warning window. This confirms the
> `applications/microsoft.graph.agentIdentityBlueprint` read and the already-expired exclusion both
> work; a zero-finding result here is the expected negative case, not evidence the check doesn't
> run. No blueprint in this tenant had a `keyCredentials` entry, so the certificate code path ran
> without error but has not been exercised against an actual certificate credential.

Checks whether any Agent Identity Blueprint client secret or certificate credential is still active
but will expire within a configurable warning window (default 30 days). Both `passwordCredentials`
(secrets) and `keyCredentials` (certificates) are checked; the result table includes a `Type`
column distinguishing the two. Maester's own `MT.1208` flags credentials that are
already expired, valid for more than 730 days, exceed a maximum active-secret count, or are
retained alongside a federated identity credential — confirmed by reading its full source — but has
no forward-looking warning before a still-active credential actually expires. This test fills that
gap. An already-expired credential is `MT.1208`'s finding, not this one's; this test explicitly
excludes any `endDateTime` in the past.

<a id="mp-aigov-1010"></a>

## MP.AIGOV.1010: MCP server should be hosted on an allowlisted domain

**Fixed Dec 14, 2026 (issue #146):** results and skip reasons now count why packages couldn't be evaluated: detail read failed, an [`openApiConnector`](https://learn.microsoft.com/microsoft-365/extensibility/schema/root-agent-connectors-tool-source-open-api-connector) tool source (not read by this check), or a missing or unreadable definition. These packages still never produce a pass.

**Fixed Dec 14, 2026 (issue #74):** the default allowlist no longer trusts `azurewebsites.net`, `windows.net` or `azure.com`, where any customer can run a server (for example [`contoso.azurewebsites.net`](https://learn.microsoft.com/azure/architecture/best-practices/host-name-preservation) or a [VM DNS label](https://learn.microsoft.com/azure/virtual-network/ip-services/public-ip-addresses#domain-name-label) under `cloudapp.azure.com`). Only the Microsoft-run `mcp.ai.azure.com` and `mcp.dev.azure.com` are listed. The list is now the `AIGOV.AllowedMcpHosts` setting, shared with MP.AIGOV.1053; your list replaces the default. `sharepoint.com`, `dynamics.com`, `powerapps.com` and `powerplatform.com` stay in the default, but they also cover other organizations' tenant subdomains, so narrow the setting to your own hosts if that matters.

**Fixed Dec 14, 2026 (issue #112):** a package whose server definition is missing, empty or an unrecognized shape now counts as not evaluated, so the check doesn't pass on it.

Checks whether any MCP server endpoint referenced by an installed package is hosted on a domain
outside a configurable allowlist (the `AIGOV.AllowedMcpHosts` setting). The URL comes from the per-package detail call
(`GET /copilot/admin/catalog/packages/{id}`), specifically the `elementDetails` entry with
`elementType` `AgentConnectors`, whose `elements[].definition` (a JSON string) contains
`toolSource.remoteMcpServer.mcpServerUrl`. A host matches the allowlist if it equals an entry
exactly or is a subdomain of one.

The default allowlist covers common Microsoft domains only. Every third-party vendor your tenant
has approved should be added to the allowlist explicitly — until then, this check reports them as
unreviewed. The result table never shows the full `mcpServerUrl`: only the scheme and host are
reported, matching `MP.AIGOV.1008`'s redaction. Detail-call and definition-parse failures are
counted the same way as `MP.AIGOV.1008`: a partial failure is noted in the result, and a total
failure skips with `Error` instead of reporting a false pass.

> [!NOTE]
> **Validated** 2026-11-06 against a real Microsoft 365 test tenant (F7-licensed). With the default
> (Microsoft-only) allowlist, the run correctly **Failed** (true positive): all 37 packages with an
> MCP server element resolved to a non-Microsoft host (no Microsoft-hosted MCP server exists in this
> tenant today). This is expected for an unreviewed allowlist, not evidence of a broken check — add
> each reviewed vendor host to the `AIGOV.AllowedMcpHosts` setting as it's approved.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

<a id="mp-aigov-1011"></a>

## MP.AIGOV.1011: MCP tool with a destructive or open-world effect should not be in a tenant-wide package

**Fixed Dec 14, 2026 (issue #146):** results and skip reasons now count why packages couldn't be evaluated: detail read failed, [dynamic tool discovery](https://learn.microsoft.com/plugins/configure-plugin-mcp-servers#use-dynamic-tool-discovery) (no packaged tool list), an [`openApiConnector`](https://learn.microsoft.com/microsoft-365/extensibility/schema/root-agent-connectors-tool-source-open-api-connector) tool source (not read by this check), or a missing or unreadable definition. These packages still never produce a pass.

**Fixed Dec 14, 2026 (issue #49):** a tool with no annotations is no longer treated as safe. When `readOnlyHint` isn't `true`, a missing `destructiveHint` or `openWorldHint` counts as `true`, and only an explicit `false` clears it. Copilot Cowork also treats tools without annotations as destructive ([MCP annotation and confirmation management](https://learn.microsoft.com/copilot/cowork/cowork-plugin-development#mcp-annotation-and-confirmation-management)). The Annotation(s) column marks these `(not set)`. Expect new findings for packages with unannotated tools.

**Fixed Dec 14, 2026 (issue #112):** a package whose server definition is missing, empty or an unrecognized shape now counts as not evaluated, so the check doesn't pass on it.

Checks whether any MCP tool with a `destructiveHint` or `openWorldHint` annotation is reachable
through a package that's available or deployed tenant-wide (`availableTo` indicating
`allowedForAll`, or `deployedTo` indicating `acquiredForAll` — the same tenant-wide signal
`MP.AIGOV.1007` uses). The tool annotations come from the per-package detail call (`GET
/copilot/admin/catalog/packages/{id}`), specifically the `elementDetails` entry with `elementType`
`AgentConnectors`, whose `elements[].definition` (a JSON string) contains
`toolSource.remoteMcpServer.mcpToolDescription.tools[].annotations`.

A tool with `readOnlyHint: true` is reported only for a hint that is explicitly `true`. A `destructiveHint: true` tool can make an irreversible change; an `openWorldHint: true` tool can
interact with an open-ended, not-fully-enumerable set of external entities. Either one, combined
with the tool being reachable by everyone in the tenant by default, is materially riskier than the
same tool scoped to a reviewed pilot group. Detail-call and definition-parse failures are counted
the same way as `MP.AIGOV.1008`/`MP.AIGOV.1010`: a partial failure is noted in the result, and a
total failure skips with `Error` instead of reporting a false pass.

> [!NOTE]
> **Live rerun** Nov 18, 2026 **Passed** with zero tenant-wide MCP candidates. Both reachable MCP
> packages were group-scoped. This vacuous negative does not re-exercise the previously documented
> tenant-wide annotation finding; current catalog scope differs from the earlier banner.

> [!NOTE]
> **Validated** 2026-11-06 against a real Microsoft 365 test tenant (F7-licensed). The run
> correctly **Failed** (true positive): found MCP tools with `openWorldHint: true` inside a
> tenant-wide package ("Moody's Credit MCP", `type: thirdParty`, `availableTo: allowedForAll`),
> confirming both the tenant-wide filter and the tool-annotation schema work against real data.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

<a id="mp-aigov-1012"></a>

## MP.AIGOV.1012: Agent skill should have a clear description, and should not be exposed to Copilot tenant-wide without review

**Fixed Dec 14, 2026 (issue #94):** packages that are blocked or allowed for no one are now skipped, as in the other package checks.

**Fixed Dec 14, 2026 (issue #127):** a package that lists agent skills but returns no readable skill definition now counts as not evaluated, so the check skips instead of passing.

Checks whether an agent skill (the `SKILL.md`-style packaging described by Microsoft's Copilot
Cowork plugin guide, confirmed as a real `elementTypes` value: `AgentSkills`) has a weak frontmatter
description, or is exposed to Copilot inside a package that's available or deployed tenant-wide. The
skill definition comes from the per-package detail call (`GET
/copilot/admin/catalog/packages/{id}`), specifically the `elementDetails` entry with `elementType`
`AgentSkills`, whose `elements[].definition` (a JSON string) contains `expose_skill_to_copilot`
(boolean) and `frontmatter.{name,description}`.

A skill is flagged if either condition holds:

- Its `frontmatter.description` is empty or shorter than a configurable `-MinDescriptionLength`
  (default 40 characters). Copilot uses this text to decide when to invoke the skill, so a missing
  or vague one risks it firing on the wrong request, or never firing at all.
- `expose_skill_to_copilot` is `true` **and** the package is available or deployed tenant-wide (the
  same signal `MP.AIGOV.1007` and `MP.AIGOV.1011` use). A skill explicitly exposed to Copilot,
  reachable by everyone by default, should get the same deliberate, scoped rollout review as any
  other tenant-wide tool.

Since pack 0.21.0 the description rule applies only to packages Microsoft didn't publish
([`type`](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage)),
because only the publisher can rewrite a description. Short Microsoft descriptions are counted in the result. The
exposure rule applies to every package. Live Dec 4, 2026, this changed no rows: 70 of 71 findings were the exposure
rule (from 10 packages, 9 of them Microsoft-published) and 1 was a short description. The result has one row per
package, listing its flagged skills. Rerun the same day: 12 packages (87 skills). The difference from 71 is one
Microsoft-published package with 16 skills that was modified between the runs; an independent read agreed.

Detail-call and definition-parse failures are counted the same way as `MP.AIGOV.1008`/
`MP.AIGOV.1010`/`MP.AIGOV.1011`: a partial failure is noted in the result, and a total failure skips
with `Error` instead of reporting a false pass.

> [!NOTE]
> **Validated** 2026-11-06 against a real Microsoft 365 test tenant (F7-licensed). The run
> correctly **Failed** (true positive) against real data: 32 packages had an agent skill element,
> confirming the `AgentSkills` `elementDetails` schema (`folder`, `expose_skill_to_copilot`,
> `frontmatter.{name,description}`) against a real skill ("Moody's Credit MCP"'s "earnings-brief"
> skill).

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

<a id="mp-aigov-1013"></a>

## MP.AIGOV.1013: Enabled spending policy should have a credit ceiling

> [!NOTE]
> **Validated** 2026-11-06 against a real Microsoft 365 test tenant (F7-licensed), via an actual
> `Invoke-Maester` run (not just a manual query). The run correctly **Failed** (true positive): all 8
> currently-enabled Copilot spending policies had an unlimited `periodLimit`
> (`#microsoft.graph.unlimitedCostManagementQuantity`). This surface is reachable with
> `CopilotCostManagement-Policy.Read.All` alone. (Fixed Dec 14, 2026, issue #84: this note used to say
> Application permission wasn't supported. Learn now lists it for
> [List spendingPolicies](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/spendingpolicy-list).)

Checks whether an enabled Copilot spending policy has no overall credit ceiling. A policy's
`periodLimit` is an `@odata.type`-discriminated `costManagementQuantity`: either
`#microsoft.graph.limitedCostManagementQuantity` (a real numeric `value` cap) or
`#microsoft.graph.unlimitedCostManagementQuantity` (no cap at all). A `disabled` policy is not
currently in effect and is excluded. An unbounded policy has no ceiling to catch runaway
Copilot/agent consumption, regardless of how tightly its audience is scoped — the per-user limit
alone does not bound total tenant spend under that policy.

**Fixed Dec 14, 2026 (issue #69):** an enabled policy with a missing or unreadable `periodLimit` used to count as having a ceiling. It now makes the check skip as a partial check when nothing else is found.

**Changed Dec 18, 2026:** the rule applies to any policy type. A policy whose `@odata.type` isn't `allUsersSpendingPolicy` or `selectedGroupsSpendingPolicy` (possibly a Copilot Studio resource-based policy, which the Graph API doesn't document) is judged when it returns a readable `periodLimit`. Otherwise it's listed as not judged, and when such policies are the only enabled ones and nothing is found, the check skips as partial. See [Copilot Studio spending](how-spending-checks-work.md#copilot-studio-spending-resource-based-policies). Unit tested only.

<a id="mp-aigov-1014"></a>

## MP.AIGOV.1014: Group backing a spending policy should have owners and a description

> [!NOTE]
> **Validated** 2026-11-06 against a real Microsoft 365 test tenant (F7-licensed), via an actual
> `Invoke-Maester` run. The run correctly **Failed** (true positive): all 8 distinct groups backing
> an enabled, group-scoped spending policy had zero owners, and several also had no `description`.
> Reading `assignedGroups` needs `CopilotCostManagement-Assignment.Read.All`.

**Fixed Dec 14, 2026 (issue #84):** `MP.AIGOV.1014` and `1015` now declare all the permissions they use:
`CopilotCostManagement-Policy.Read.All` (list policies), `CopilotCostManagement-Assignment.Read.All` (assigned
groups) and [`GroupMember.Read.All`](https://learn.microsoft.com/graph/api/group-list-owners) (group owners and
members). Learn lists Application permission for both cost-management reads. A 403 on group owners now says
so. Learn says [List assignedGroups](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/selectedgroupsspendingpolicy-list-assignedgroups)
supports no OData parameters; the `$select` these checks send worked live with two or more fields, which is
undocumented behaviour.

Checks whether a group backing a `selectedGroupsSpendingPolicy` has fewer than a configurable
minimum number of owners (default 2) or a blank `description`. Only groups assigned to a currently
`enabled` policy are evaluated. A spending-policy audience with no one accountable for its
membership, or no recorded reason for its existence, is itself a governance gap, independent of
anything about the policy's own settings — this complements MP.AIGOV.1013 and MP.AIGOV.1015, which
check the policy configuration rather than the audience that configuration applies to.

**Changed Dec 18, 2026:** an enabled policy whose `@odata.type` the Graph API doesn't document (possibly a Copilot Studio resource-based policy) has no documented groups. It isn't judged and is listed; when such policies are the only enabled ones, the check skips as partial instead of passing. See [Copilot Studio spending](how-spending-checks-work.md#copilot-studio-spending-resource-based-policies). Unit tested only.

<a id="mp-aigov-1015"></a>

## MP.AIGOV.1015: Spending policy cap should not be overridden by a more permissive overlapping policy

**Fixed Dec 14, 2026 (issue #113):** when nothing is found but part of the data wasn't read or returned, the check now skips as a partial check instead of passing.

> [!NOTE]
> **Revalidated** Nov 18, 2026: **Passed** (true negative) with 21 enabled policies and 21
> audiences checked. No more-permissive overlapping cap was reported under the revised scope.

> [!NOTE]
> **Validated** 2026-11-09 against a real Microsoft 365 test tenant (F7-licensed), via an actual
> `Invoke-Maester` run of this revised (most-permissive-policy-wins) version. The run correctly
> **Passed** (true negative): across 8 enabled spending policies and 8 audiences checked, no
> audience's per-user cap was overridden by a more permissive overlapping policy. This is a
> well-formed negative, not evidence the overlap condition can't occur — a tenant that assigns a
> group to two policies with different per-user limits would be flagged.

**Fixed Dec 14, 2026 (issue #83):** the check follows Microsoft's
[identity-based policy precedence](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits#understand-how-user-or-identity-based-spending-policies-apply-to-users).
Before, an unlimited per-user limit always won and policies for different services were compared. It now reads each
policy's `serviceSettings`, compares policies only for a service they share, and picks the one that applies:
highest per-user limit, then largest overall policy limit, then newest. A policy with no per-user limit is compared
by its overall policy limit. Not yet validated live.

The other policies' settings aren't combined, so their lower caps do nothing for the people they overlap with.
This test reads every enabled spending policy. For each group in an enabled group-scoped policy, plus the
"All users" audience of any enabled all-users policy, it works out which policy applies for each service:

| Severity | Condition |
| --- | --- |
| High | A policy's cap is overridden by a policy with no per-user limit and no overall limit. |
| Medium | A policy's cap is overridden by a policy with a higher value. |
| Low | Redundant overlap (two or more group-scoped policies with the same value), or values that can't be compared (missing, unreadable, or in different units). |

A policy whose services or groups can't be read, or that returns no enabled service, leaves the check partial.

**Fixed Dec 14, 2026 (issue #131):** people who are in two policies through two **different** groups are now
compared. When two or more group-scoped policies govern the same service, the check reads the
[transitive user members](https://learn.microsoft.com/graph/api/group-list-transitivemembers) of their groups
(`GroupMember.Read.All`) and reports each combination of policies with the number of users in it. If a group's
members can't be read and nothing was found, the check skips as partial. Large groups make the run longer. Not yet
validated live.

A group-scoped policy that is **more** permissive than an all-users base policy is the normal tiering
pattern (for example, everyone gets 100 credits and a pilot group gets 1,000) and is not reported.

Resource-scoped spending policies (Specific resource / Resource collection) aren't exposed by Graph yet,
so overlaps between a resource policy and an identity policy aren't evaluated. Resource policies take
precedence over identity policies for the agents and environments they cover; review them manually in the
Microsoft 365 admin center.

**Changed Dec 18, 2026:** an enabled policy whose `@odata.type` the Graph API doesn't document (possibly a Copilot Studio resource-based policy) isn't compared and doesn't count as covering any user. It's listed, and when such policies are the only enabled ones, the check skips as partial instead of passing. See [Copilot Studio spending](how-spending-checks-work.md#copilot-studio-spending-resource-based-policies). Unit tested only.

<a id="mp-aigov-1016"></a>

## MP.AIGOV.1016: MCP server should not use weak or no authentication

**Fixed Dec 14, 2026 (issue #146):** results and skip reasons now count why packages couldn't be evaluated: detail read failed, an [`openApiConnector`](https://learn.microsoft.com/microsoft-365/extensibility/schema/root-agent-connectors-tool-source-open-api-connector) tool source (not read by this check), or a missing or unreadable definition. These packages still never produce a pass.

**Fixed Dec 14, 2026 (issue #112):** a package whose server definition is missing, empty or an unrecognized shape now counts as not evaluated, so the check doesn't pass on it.

Checks each MCP server's `toolSource.remoteMcpServer.authorization.type`, read from the same
per-package detail call (`GET /copilot/admin/catalog/packages/{id}`) and JSON path
`MP.AIGOV.1008`/`MP.AIGOV.1010`/`MP.AIGOV.1011` already use. The documented values (Learn:
["Configure remote MCP servers for Microsoft 365 Copilot plugins"](https://learn.microsoft.com/microsoft-365/copilot/extensibility/configure-plugin-mcp-servers))
are `None`, `OAuthPluginVault`, `ApiKeyPluginVault`, `DynamicClientRegistration`, `AzureKeyVault`,
and `ConnectionVault` (developer preview) — not literal strings like "anonymous" or
"shared-secret". This test reports every distinct value it actually sees in the tenant before
classifying anything, so an unexpected or newly introduced value is visible rather than silently
bucketed.

Classification: `None` is **High**, because the server declares no authentication at all. A missing or empty
`authorization` object is reported as **Unspecified**: **Low** on a package Microsoft didn't publish, and not a
finding on a Microsoft-published one. `ApiKeyPluginVault` and `AzureKeyVault` are **Medium**, because both use a
stored static secret rather than an identity-based token flow. `OAuthPluginVault` and `DynamicClientRegistration`
pass. Since pack 0.21.0, `ConnectionVault` (developer preview) is listed for information and isn't a finding:
Microsoft [describes it](https://learn.microsoft.com/plugins/configure-plugin-mcp-servers#configure-authentication)
as a connection configuration referenced by ID and doesn't call it weak. The ratings are this pack's choice, not a
Microsoft rating. Live Dec 4, 2026: findings went from 22 to 3 (all `None`), with 19 `ConnectionVault` servers
listed. The result marks findings whose package is available or deployed tenant-wide, using the same
`availableTo`/`deployedTo` signal as `MP.AIGOV.1007`/`MP.AIGOV.1011`; this doesn't change the rating (Fixed
Dec 14, 2026, issue #64: this page used to say it did). Only the MCP server's scheme
and host are ever reported, never the full `mcpServerUrl`, matching `MP.AIGOV.1008`. Detail-call and
definition-parse failures are counted the same way as those tests: a partial failure is noted in
the result, and a total failure skips with `Error` instead of reporting a false pass.

**Changed Dec 17, 2026 (issue #64):** a missing `authorization` object on a custom or external package is now **Low**,
not Medium. Microsoft documents that a Cowork connector can [omit the authorization configuration](https://learn.microsoft.com/copilot/cowork/cowork-plugin-development#dynamic-client-registration)
when its MCP server supports Dynamic Client Registration; Cowork then creates the OAuth client itself. A missing block
is therefore not evidence of an anonymous server, but it still needs a look: omitting it isn't supported in Copilot Chat.
The documented literal `None` stays High.

> [!NOTE]
> **Validated** 2026-11-10 against a real Microsoft 365 test tenant (F7-licensed), after fixing a
> false-negative bug: the candidate filter matched only the literal `elementTypes` string
> `MCPServers`, which missed real MCP-backed packages (LawQi, LegalZoom) whose `elementTypes` carry
> `AgentConnectors` instead. A unit test reproduces that exact shape and a package explicitly
> declaring `authorization.type: "None"`, asserting a High finding. The filter now matches either
> `MCPServers` or `AgentConnectors` (73 candidates vs. the old 40), with a separate confirmed-MCP
> count tracked from the actual per-element `toolSource.remoteMcpServer` payload.
>
> Live, the run correctly **Passed**: only 2 of the 73 candidates are reachable by users --
> `Sales` and `Service`, both Microsoft first-party packages whose MCP element has no
> `authorization` block at all (`Unspecified`), correctly suppressed as platform-authenticated per
> this test's own classification rule. 71 candidates were skipped as blocked or allowed-for-no-one,
> including LawQi and LegalZoom: both are genuine MCP-backed packages with
> `authorization.type: "None"` (confirmed via a direct detail-call read), but this tenant's catalog
> now has them set to `allowedForNone` (they were `allowedForAll` in an earlier run), so the
> High finding they would otherwise produce could not be re-exercised live this run. That reachable
> state is a tenant-data change, not a property of this fix; the unit test is what proves the fix
> itself against that exact package shape.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

<a id="mp-aigov-1017"></a>

## MP.AIGOV.1017: Conditional Access should cover agent identities

Checks whether any enabled Conditional Access policy targets agent identities. Reads `GET
/identity/conditionalAccess/policies` (`graph-rest-beta` — the properties below do not exist on the
v1.0 `conditionalAccessClientApplications` or `conditionalAccessConditionSet` resources, confirmed
by comparing the beta and v1.0 schema reference pages). A policy "targets agent identities" when its
`conditions.clientApplications.includeAgentIdServicePrincipals` lists at least one value, its
`conditions.clientApplications.agentIdServicePrincipalFilter.rule` is set, or its
`conditions.agentIdRiskLevels` names a risk level (a flags string such as `high` or `medium,high`;
`none` doesn't count). The check tests the values themselves. A missing or `null` property never counts
as agent targeting.

**Fixed Dec 14, 2026 (issue #109):** an exclude filter or a risk condition no longer counts as covering all agents.

Reports three independent outcomes:

- **Full pass**: at least one enabled policy includes `All` agent identities (the portal's **All agent
  identities** option, which Microsoft's own templates use in
  [Disable agent identities](https://learn.microsoft.com/entra/agent-id/disable-agent-identities)), with no
  include-mode `agentIdServicePrincipalFilter` and no `agentIdRiskLevels`, and its target resources are
  **All resources** with nothing excluded (issue #126, fixed Dec 14, 2026). Excluded agent identities (listed
  IDs or an exclude-mode filter) are shown so they can be reviewed.
- **Partial coverage (Medium)**: enabled policies target agent identities, but each covers only some of them:
  a static ID list, an include filter, a risk condition, or target resources other than all of them
  ([target resources](https://learn.microsoft.com/entra/identity/conditional-access/howto-target-agent-identities#target-resources)).
- **No coverage (High)**: either no policy targets agent identities at all, or agent-targeting
  policies exist but every one has `state` `disabled` or `enabledForReportingButNotEnforced`
  (report-only), so none is actually enforced.

**Limits:** a static list that names agent identity blueprint principals covers every agent created from
those blueprints, but the check can't tell a blueprint principal ID from an agent identity ID without
another read, so such a policy still reports Partial coverage. Agent users (`AllAgentIdUsers`) aren't checked here. **Changed Dec 18, 2026 (issue #66):** [`MP.AIGOV.1099`](#mp-aigov-1099) checks that agent user accounts are covered, as a separate check because Microsoft says a policy that targets agent identities doesn't apply to the agent's user account. Policies that target agent resources (`AllAgentIdResources`) aren't checked; see [manual controls](manual-controls.md).

**Fixed Dec 10, 2026 (issues #71 and #42):** the check wrapped the agent properties in `@()` before
counting them. In PowerShell `@($null).Count` is 1, so every enabled policy with no agent settings
counted as dynamic agent targeting and the check passed in almost any tenant. `All agent identities`
was also treated as a static list. Both are fixed, with unit tests for `null`, missing, `none` and `All`.

This intentionally does not duplicate `MT.1181` ("Conditional Access policy is present that blocks
high agent risk sign-ins"), confirmed by reading its source
(`Test-MtCaAgentRiskBlockPolicy.ps1`): `MT.1181` checks the narrow case of
`conditions.agentIdRiskLevels` containing `high` **and** `grantControls.builtInControls` containing
`block` on an enabled policy. This test is broader and upstream of that one — it flags a tenant with
no agent-identity Conditional Access coverage at all, regardless of control type. A tenant where
`MT.1181` passes will also pass this test's condition (a), since a block-on-high-risk policy also
targets agent identities via `agentIdRiskLevels`. But a tenant that targets agent identities only
with a non-block control, or only in report-only mode, is still flagged here even though it falls
outside `MT.1181`'s narrower scope.

> [!NOTE]
> **Validated** 2026-11-06 against a real Microsoft 365 test tenant (F7-licensed). The run
> **Passed**: of 57 total Conditional Access policies, 6 enabled policies were counted as targeting
> agent identities. That run used the code fixed on Dec 10 (issue #71), so the count may have
> included ordinary user policies. Re-run live before relying on it. This run also
> caught and fixed a wrong endpoint path (`identity/conditionalAccessPolicies` instead of the
> correct `identity/conditionalAccess/policies`), confirming the request is well-formed against
> real data, not just schema documentation.

<a id="mp-aigov-1018"></a>

## MP.AIGOV.1018: Agent identity currently at risk should be remediated or dismissed

Checks `GET /identityProtection/riskyAgents` (`graph-rest-beta` — confirmed via the
`Microsoft.Graph.Beta.Identity.SignIns` PowerShell module reference as the documented endpoint for
this resource; no v1.0 equivalent exists today). The `riskyAgent` resource carries `riskState`
(`none`, `confirmedSafe`, `dismissed`, `atRisk`, `confirmedCompromised`, `unknownFutureValue`),
`agentDisplayName`, `riskLevel`, `riskDetail`, `isEnabled`, and `isDeleted`.

"At risk and not yet remediated or dismissed" maps specifically to `riskState eq 'atRisk'`:
`confirmedSafe` and `dismissed` are both post-investigation resolved states. `confirmedCompromised`
agents are listed separately in the result (never silently dropped) but don't drive this finding's
title, since they represent an already-confirmed worse state rather than an unremediated pending
one.

Uses the least-privileged permission confirmed in the Microsoft Graph permissions reference,
`IdentityRiskyAgent.Read.All` — a distinct permission from `IdentityRiskyServicePrincipal.Read.All`,
which covers a different, non-agent resource. The Learn page for this feature currently states
Identity Protection for agents will require a Microsoft Agent 365 license "starting soon" (not
required at the time this test was written).

A 403 is reported as `NotAuthorized` with a message calling out the `IdentityRiskyAgent.Read.All`
permission and the possibility that this tenant has already started requiring a Microsoft Agent 365
license. A 404 is reported separately (also skipped, not a pass) with a message noting the beta
endpoint may not yet be rolled out in this tenant, or Identity Protection for agents may not be
enabled — distinct from an unrelated failure, which still skips with the generic `Error` path.

> [!NOTE]
> **Validated** 2026-11-06 against a real Microsoft 365 test tenant (F7-licensed), after the user
> pre-consented the `IdentityRiskyAgent.Read.All` scope. The run correctly **Passed** (true
> negative): `GET /identityProtection/riskyAgents` returned 0 records in this tenant, so neither
> the `atRisk` nor `confirmedCompromised` paths were exercised against real data this round.

<a id="mp-aigov-1019"></a>

## MP.AIGOV.1019: Agent identity should not have user-consented delegated permissions

Lists agent identities via `GET /servicePrincipals/microsoft.graph.agentIdentity` (v1.0), then for
each one calls `GET /oauth2PermissionGrants?$filter=clientId eq '{agent identity object ID}' and
consentType eq 'Principal'` (v1.0) — `clientId` is the service principal's object ID, not its
`appId`, and `$filter` on this endpoint only supports `eq`, confirmed against the
`oauth2PermissionGrant` resource and "List oauth2PermissionGrants" Learn reference pages.
`consentType` `Principal` means a single end user consented for themselves, as opposed to
`AllPrincipals` (an administrator consented tenant-wide) — this test only reports the
user-consented case, since an admin-consented grant is a deliberate, reviewed decision rather than
an individual user's choice to grant an autonomous agent delegated access to their own data. Uses
the least-privileged Graph permission confirmed on the "List oauth2PermissionGrants" reference page,
`Directory.Read.All` (application).

Findings are grouped per agent identity: the number of distinct consenting users and the
deduplicated set of granted scopes. An agent is **Medium** by default; **High** if any granted scope
appears on Maester's own `MT.1223` (`Test-MtEntraAgentHighRiskGraphPermissions`) high-risk
permission list. That list was read directly from `MT.1223`'s source
(`Get-MtEntraAgentHighRiskGraphPermissionFinding.ps1`, pinned commit
`616559854634e5150dbde69850c4224191635bb1` — the same commit this pack's `Test-MtPack` CI job builds
Maester from) rather than re-derived from memory, so it tracks Maester's actual classification
instead of a separate guess at what counts as high risk. That hashtable isn't exported from the
module, so it is reproduced here verbatim with this citation; keep it in sync if `MT.1223`'s source
changes.

A Pester unit test (`unit-tests/Test.MP.AIGOV.1019.Tests.ps1`) pins a SHA-256 hash of the
`$HighRiskScopes` array literal as a drift tripwire: if a future edit changes that array without a
matching update to the pinned hash and the commit SHA cited above, the unit test fails rather than
silently drifting from Maester's current classification.

An agent identity whose per-agent grant read fails (not a 403 on the initial list call, but a
failure reading grants for one specific agent) is counted and excluded from the result rather than
silently dropped or failing the whole test — the count is reported alongside a Pass or Fail outcome
so a partial-evaluation result is never mistaken for a clean Pass.

> [!NOTE]
> **Validated** 2026-11-06 against a real Microsoft 365 test tenant (F7-licensed). The run
> correctly **Passed** (true negative): 11 agent identities were checked and none had a
> user-consented (non-admin) delegated permission grant, so the High-severity path (a scope on
> MT.1223's high-risk list) was not exercised against real data this round.

**Fixed Dec 10, 2026 (issue #72):** when a grant read fails and nothing is found in the rest, the check now skips as a partial check instead of passing. A run where every grant read failed (for example, `Directory.Read.All` missing) used to pass.

<a id="mp-aigov-1020"></a>

## MP.AIGOV.1020: Custom agent or tool that nobody uses should be blocked or removed

> [!NOTE]
> **Revalidated** Nov 18, 2026: **Passed** (true negative) for three reachable custom agents/tools.
> This confirms the revised reachability scope below no longer reports the former unreachable
> finding; the change is not evidence that the earlier unused object became active.

> [!NOTE]
> **Validated** 2026-11-09 against a real Microsoft 365 test tenant, via an actual `Invoke-Maester` run.
> The run correctly **Failed** (true positive): one custom agent ("Vani") was never used and hadn't been
> modified in over 180 days. The package-detail `activeUsers` and `lastUsedDateTime` properties read and
> typed as expected.

> **Revised** 2026-11-11: now checks only packages people can reach (not blocked, and `availableTo` not
> allowedForNone). "Vani" from the validation run was available to no one, so there was nothing to block;
> it no longer fires. Re-validation pending.

Finds custom or external agents and tools in the Copilot catalog that nobody uses: people can reach them, no active
users in the last 30 days, last used more than `StaleDays` ago (or never), and not changed in `StaleDays`.
`StaleDays` defaults to 180, matching Maester's own dormancy tests; 90 is a stricter option.
Microsoft-published packages and App-kind packages (Office add-ins, tabs) aren't checked.

Unused agents and tools keep their permissions and data access. Blocking or removing them shrinks what a
compromise or a mistake can reach.

Since pack 0.21.0, a package that returns neither
[`activeUsers` nor `lastUsedDateTime`](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackagedetail)
isn't reported as unused. Microsoft documents both as agent usage, and on Dec 4, 2026 four organization-published
tool packages with no agent returned neither. If such a package is also unchanged for `StaleDays`, it's named in the
result, and the test skips as partial when nothing else is found. Rerun Dec 4, 2026: passed for 8 packages, all
used or changed within 180 days, so the unjudged path is covered by unit tests only.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

**Fixed Dec 14, 2026 (issue #69):** a package with no recent use and no `lastModifiedDateTime` used to count as recently changed. It now makes the check skip as a partial check when nothing else is found.

<a id="mp-aigov-1021"></a>

## MP.AIGOV.1021: Group an agent or tool is assigned to should exist, have two owners and a description

**Fixed Dec 14, 2026 (issue #92):** `sharedWithUsersAndGroups` on [`copilotPackageDetail`](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackagedetail) is now read too, and a detail response with none of the three audience collections counts as not read (partial check or error, never a pass). Not yet confirmed on a live tenant.

**Fixed Dec 14, 2026 (issue #94):** packages that are blocked or allowed for no one are now skipped, as in the other package checks.

> [!NOTE]
> **Live rerun** Nov 18, 2026 **Failed**, reporting seven assigned-group problems. Unlike the prior
> vacuous pass, current input includes assigned groups. This PR did not change this test's code;
> without historical raw snapshots, the tenant-change history cannot be independently established.

> [!NOTE]
> **Validated** 2026-11-09 against a real Microsoft 365 test tenant, via an actual `Invoke-Maester` run.
> The run correctly **Passed**: no agent or tool in this tenant is assigned to a group, so this is a
> vacuous true negative — the deleted-group, owner-count and description checks themselves weren't
> exercised against a real group assignment.

Checks the groups that agents and tools are assigned to (who can use or install them). Each group decides
who gets the agent, so someone has to own its membership.

| Severity | Condition |
| --- | --- |
| Medium | An assigned group no longer exists. |
| Medium | An assigned group has fewer than `MinOwnerCount` owners (default 2). |
| Low | An assigned group has no description. |

Agents assigned directly to users are `MP.AIGOV.1003`.

**Fixed Dec 10, 2026 (issue #75):** when a group or owners read fails and nothing is found in the rest, the check now skips as a partial check instead of passing. A 403 on every group read used to pass.

<a id="mp-aigov-1022"></a>

## MP.AIGOV.1022: Agent identity should not hold broad Microsoft Graph write permissions

**Fixed Dec 14, 2026 (issue #64):** delegated `User.ReadWrite` (the signed-in user's own profile) is no longer rated High. `full_access_as_app` was dropped from the list: it isn't a Microsoft Graph permission, so it never matched.

> [!NOTE]
> **Validated** 2026-11-09 against a real Microsoft 365 test tenant, via an actual `Invoke-Maester` run.
> The run correctly **Passed**: none of 19 agent identities or blueprint principals holds a broad Graph
> write permission outside MT.1223's list. `appRoleAssignments` and `oauth2PermissionGrants` read and
> typed as expected, including `consentType`. The beta `inheritedAppRoleAssignments` and
> `inheritedOauth2PermissionGrants` navigation properties also read without error for all 11 agent
> identities, but every one came back empty in this tenant — so whether an inherited grant itself carries
> `consentType` is still unconfirmed live; the code's fallback (treat a missing `consentType` as
> admin-consented) hasn't been exercised against a non-empty case.

Maester's MT.1223 reports agent identities holding the twelve Microsoft Graph permissions on its
privilege-escalation list. This test covers broad permissions outside that list, on agent identities and
agent identity blueprint principals:

| Severity | Condition |
| --- | --- |
| High | A high-privilege permission: Directory, RoleManagement, Application, AppRoleAssignment, Policy, User, Group, GroupMember, Domain or Organization ReadWrite permissions, or Mail.Send, Mail.ReadWrite, Sites.FullControl.All, Sites.ReadWrite.All, Files.ReadWrite.All, Directory.AccessAsUser.All. |
| Medium | Any other tenant-wide write permission (`*.ReadWrite.All`). |

Application permissions (including ones agent identities inherit from their blueprint) and admin-consented
delegated grants are both read. User-consented grants are `MP.AIGOV.1019`. The high-privilege list is
chadmcox/Copilot's, not Microsoft's: Microsoft's guidance is least privilege, with no fixed list.

**Fixed Dec 14, 2026 (issue #119):** delegated `User.ReadWrite` is no longer treated as high impact. It lets an app read and update only the [signed-in user's own profile](https://learn.microsoft.com/graph/permissions-reference#userreadwrite). `User.ReadWrite.All` still is.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

<a id="mp-aigov-1023"></a>

## MP.AIGOV.1023: Agent identity and blueprint should have a clear name and description

> [!NOTE]
> **Validated** 2026-11-09 against a real Microsoft 365 test tenant, via an actual `Invoke-Maester` run.
> The run correctly **Failed** (true positive): 5 agent identities and blueprints were flagged for unclear
> names, including a case where the ` (Microsoft Copilot Studio)` suffix was correctly ignored and the
> remaining name ("TestEntraID") still matched the placeholder rule. Confirms the shared naming helper
> (ported from `MP.AIGOV.1006`) works against live Entra Agent ID objects.

Checks names and descriptions on Entra Agent ID objects (`MP.AIGOV.1006` does the same for catalog packages).

**Fixed Dec 14, 2026 (issue #64):** agent identities created from another publisher's blueprint, including Microsoft's, are skipped and counted, because their names aren't yours to set. A blueprint counts as another publisher's when its blueprint principal is in the tenant and the blueprint itself isn't registered here. Not yet validated live.

- **Unclear name** (agent identities and blueprints): empty, fewer than 4 characters, a placeholder word
  (test, demo, sample, sandbox, temp, tmp, copy, draft, POC, untitled, dummy, delete me, do not use), "new
  agent" or "my bot" and similar, or a trailing number or copy marker such as "Agent 2" or "(1)". The
  " (Microsoft Copilot Studio)" suffix is ignored.
- **Poor description** (blueprints): empty, under 20 characters, or the same as the name.

The word list is chadmcox/Copilot's; Microsoft recommends a naming convention but publishes no list.

**Added Dec 8, 2026 (not yet validated live):** `AIGOV.RequireServiceManagementReference` also flags blueprints with no `serviceManagementReference`.

<a id="mp-aigov-1024"></a>

## MP.AIGOV.1024: Classic Copilot Studio service principal should have an owner and be in use

> [!NOTE]
> **Validated** 2026-11-09 against a real Microsoft 365 test tenant, via an actual `Invoke-Maester` run.
> The run correctly **Passed**: there are no classic Copilot Studio service principals in this tenant, so
> this is a vacuous true negative. The owner check and the `reports/servicePrincipalSignInActivities`
> sign-in check weren't exercised against real data; confirm the sign-in shape once a classic
> Copilot Studio service principal exists in a test tenant.

Older Copilot Studio agents run as ordinary service principals, without the sponsor and lifecycle controls
of Agent ID. `MP.AIGOV.1005` lists them; this test checks the ones that need attention first.

| Severity | Condition |
| --- | --- |
| Medium | No owner. |
| Low | Enabled, created more than `StaleDays` ago (default 180), and no sign-in in `StaleDays` or none recorded. |

The sign-in check needs AuditLog.Read.All. If sign-in activity can't be read, it's skipped and the result
says so.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note. It also skips when the sign-in report couldn't be read, instead of saying the service principals were used.

<a id="mp-aigov-1025"></a>

## MP.AIGOV.1025: Spending policy should be scoped to a group and fully configured

> [!NOTE]
> **Live rerun** Nov 18, 2026 **Passed** for 21 enabled, group-scoped, configured policies. This
> differs from the earlier three-policy findings below; the current result is consistent with the
> returned configuration, not proof of when or how those policies were changed.

> [!NOTE]
> **Validated** 2026-11-09 against a real Microsoft 365 test tenant, via an actual `Invoke-Maester` run.
> The run correctly **Failed** (true positive): 10 problems across 3 group-scoped "Test Cowork ..."
> policies (disabled status, no group linked, billing method not set, a per-user limit below the default
> 2,000-credit threshold). No `allUsersSpendingPolicy` exists in this tenant yet, so the "scope All users"
> High-severity path wasn't exercised against real data this run.

Checks that every Copilot spending policy is enabled, scoped and fully configured.

**Fixed Dec 14, 2026 (issue #64):** an all-users policy is reported only when it has no per-user limit. Before, every one was High, although Microsoft tells admins to [activate the default spending policy](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits#before-you-begin). A `provisioning` policy is no longer reported as not enabled; with nothing else found, the check skips as partial until provisioning ends.

| Severity | Condition |
| --- | --- |
| High | The policy covers all users and has no per-user limit. |
| High | The policy's status isn't `enabled` (`provisioning` excepted). |
| High | A group-scoped policy has no group linked. |
| High | A group linked to the policy no longer exists. |
| Medium | The billing method isn't set. |
| Medium | The per-user limit is a cap below `MinPerUserCredits` (default 2,000). |
| Medium | An enabled group-scoped policy has no per-user limit ([added Dec 16, 2026](how-spending-checks-work.md#mp-aigov-1025-per-user-cap)). |

The check has no fixed severity: a result takes its highest finding (see [Shared rules used by several checks](#shared-rules-used-by-several-checks)).

A policy with no overall ceiling is `MP.AIGOV.1013`; group owners and descriptions are `MP.AIGOV.1014`;
overlapping policies are `MP.AIGOV.1015`.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

**Changed Dec 18, 2026:** a policy whose `@odata.type` the Graph API doesn't document (possibly a Copilot Studio resource-based policy) is judged only by the status rule, when it returns a status. The group, per-user and billing-method rules don't apply to it: resource-based policies have no groups or per-user limit, and Learn lets them use the default billing method. It's listed; when such policies are the only ones and nothing is found, the check skips as partial. See [Copilot Studio spending](how-spending-checks-work.md#copilot-studio-spending-resource-based-policies). Unit tested only.

<a id="mp-aigov-1026"></a>

## MP.AIGOV.1026: Enabled spending policy should alert at least two active recipients

**Fixed Dec 14, 2026 (issue #113):** when nothing is found but part of the data wasn't read or returned, the check now skips as a partial check instead of passing.

> [!NOTE]
> **Validated** 2026-11-09 against a real Microsoft 365 test tenant, via an actual `Invoke-Maester` run.
> The run correctly **Failed** (true positive): all 8 enabled spending policies in this tenant have no
> email alert configured. Confirms `emailThresholdSettings` reads and types as expected (`isEnabled`,
> `threshold`). No enabled policy in this tenant has an alert turned on, so the recipient-disabled and
> single-recipient paths weren't exercised against real data this run.

Checks that every enabled Copilot spending policy sends a budget alert to at least two active people.
Without a working alert, nobody hears about a policy nearing its limit until users are blocked.

| Severity | Condition |
| --- | --- |
| Medium | The policy has no email alert. |
| Medium | The alert is on but its `thresholds` collection is empty, so it never fires. |
| Medium | An alert recipient is disabled or no longer exists. |
| Low | The alert has only one recipient. |
| Low | The thresholds miss a level in `AIGOV.SpendingAlertPercentages` (default 50, 80 and 100 percent of the period limit; [added Dec 16, 2026](how-spending-checks-work.md#mp-aigov-1026-alert-levels)). |

The check has no fixed severity: a result takes its highest finding (see [Shared rules used by several checks](#shared-rules-used-by-several-checks)).

**Fixed Dec 10, 2026 (issue #81):** an enabled alert whose `thresholds` collection is empty now fails Medium, because it never fires ([costManagementAlertSetting](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/costmanagementalertsetting)). A response without the `thresholds` property isn't judged. A run with no findings but an unread alert, recipient or user now skips as a partial check instead of passing.

**Changed Dec 18, 2026:** the alert rules apply to any policy type. For a policy whose `@odata.type` the Graph API doesn't document (possibly a Copilot Studio resource-based policy), a 404 on `emailThresholdSettings` no longer counts as "no email alert": the policy is listed as not judged. When such policies are the only enabled ones and nothing is found, the check skips as partial. See [Copilot Studio spending](how-spending-checks-work.md#copilot-studio-spending-resource-based-policies). Unit tested only.

<a id="mp-aigov-1027"></a>

## MP.AIGOV.1027: Group behind a spending policy should be a populated security group without nesting

**Fixed Dec 14, 2026 (issue #125):** the members read uses `-DisablePaging`, which returns the response body, so an empty group was counted as having a member and never reported. The check now reads `value` from that body. A response without `value` is a partial check, not a pass. Unit tested only; needs a live run with an empty group.

> [!NOTE]
> **Live rerun** Nov 18, 2026 **Passed** with five informational dynamic-group notices and no
> failing group finding. The earlier nested-group finding was not reproduced in the current
> input; no test code was changed to obtain this outcome.

> [!NOTE]
> **Validated** 2026-11-09 against a real Microsoft 365 test tenant, via an actual `Invoke-Maester` run.
> The run correctly **Failed** (true positive): the group behind the "Cowork Limited" policy has a nested
> group. First live run surfaced a real bug: the beta `assignedGroups` navigation property under
> `selectedGroupsSpendingPolicy` returns HTTP 404 when `-Select` asks for a single field (`id` alone), even
> though the resource exists; asking for two or more fields (`id`, `displayName`) works. Fixed by widening
> `-Select`, with a regression unit test and the same fix applied to `MP.AIGOV.1032`.

Checks the groups linked to enabled Copilot spending policies. Microsoft documents security groups as the way
to put specific users in a spending policy.

| Severity | Condition |
| --- | --- |
| Medium | Microsoft 365 group, or not security-enabled. |
| Medium | Has nested groups. Microsoft doesn't document whether spending policies count nested members. |
| Low | Has no members. |
| Info | Dynamic group. Fine for broad audiences; for spend tiers, access packages give requested, reviewed membership. Info-only results pass. |

Owners and descriptions are `MP.AIGOV.1014`. A linked group that no longer exists is `MP.AIGOV.1025`.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

**Changed Dec 18, 2026:** an enabled policy whose `@odata.type` the Graph API doesn't document (possibly a Copilot Studio resource-based policy) has no documented groups. It isn't judged and is listed; when such policies are the only enabled ones, the check skips as partial instead of passing. See [Copilot Studio spending](how-spending-checks-work.md#copilot-studio-spending-resource-based-policies). Unit tested only.

<a id="mp-aigov-1032"></a>

## MP.AIGOV.1032: Spending policy groups should contain only enabled, active, licensed members

**Fixed Dec 14, 2026 (issue #113):** when nothing is found but part of the data wasn't read or returned, the check now skips as a partial check instead of passing.

> [!NOTE]
> **Validated** Nov 18, 2026 against a real Microsoft 365 test tenant. The corrected run **Failed**
> (true positive): 30 of 5,000 evaluated members were flagged, comprising 23 stale successful sign-ins
> and seven older accounts with no recorded history. Independent reads confirmed all 30 findings.
> Of 4,976 null-history records, 4,969 were new accounts, too early to judge; none had unknown age.
> Five direct new-account reads retained null history. A tenant-wide stale-history query returned 49
> users, with no overlap among the null-history IDs. All seven older null-history accounts also retained
> null history on direct reads and were created after April 2020. Seeded origin was not established.
> The report identified 6,459 memberships beyond `MaxMembers` as unchecked; this is capped coverage,
> not proof of all tenant members. That count was memberships, not people; it now counts unique members
> and leads the result with the coverage percentage. No last-attempt fallback case was present live; unit tests cover it.
> Earlier per-user sign-in reads throttled or skipped; filtered collections now return all 5,000 records,
> including `createdDateTime`. The old null-object omission and premature empty-history findings were
> corrected with account-age checks, explicit summary counts and a last-attempt fallback.
>
> **Uncapped rerun** Nov 18, 2026 (commit `783b36e`, `AIGOV.MaxSpendingPolicyMembers` = 0): **Failed**
> (true positive). 11,445 unique members checked in about 7 minutes; the result did not start with
> "Partial coverage". 64 findings: 49 stale successful sign-ins and 15 older accounts with no recorded
> history; 11,379 accounts were too new to judge; none unknown; no last-attempt fallback. An independent
> membership recount agreed, and five direct user reads confirmed their findings.

> [!NOTE]
> **Validated** 2026-11-09 against a real Microsoft 365 test tenant, via an actual `Invoke-Maester` run.
> The run correctly **Failed** (true positive): 4 of 5 spending-policy group members were flagged
> (disabled account, guest account, missing Copilot license, stale sign-in). Confirms `serviceSettings`,
> `transitiveMembers/microsoft.graph.user` (with `assignedLicenses` and `licenseAssignmentStates`), and
> batched `users -UniqueId -Select @('id','signInActivity')` all read and type as expected; no 404 occurred
> inside that batch for the 5 real member IDs checked. First live run surfaced a real bug: the beta
> `assignedGroups` navigation property under `selectedGroupsSpendingPolicy` 404s when `-Select` asks for a
> single field (`id` alone); asking for two or more fields works. Fixed by widening `-Select`, with a
> regression unit test (same fix applied to `MP.AIGOV.1027`).

Checks the people in groups linked to enabled Copilot spending policies (including members of nested groups).
Each one reported is Medium:

**Fixed Dec 14, 2026 (issue #64):** Teams resource accounts are excluded, because they [must stay disabled for sign-in](https://learn.microsoft.com/microsoftteams/aa-cq-manage-resource-accounts). They're recognized as disabled accounts holding a [Teams Phone Resource Account service plan](https://learn.microsoft.com/entra/identity/users/licensing-service-plan-reference). A resource account without that license is still reported. Not yet validated live.

- The account is disabled.
- The account is a guest.
- No successful sign-in for `InactiveDays` (default 90). When successful history is absent, use the later
  interactive or non-interactive attempt. Attempt timestamps include unsuccessful attempts and are not
  proof of successful use; successful history was not backfilled before December 1, 2023.
  If all history is blank, flag `No sign-in recorded` only when `createdDateTime` is older than the window.
  New accounts are counted as `new accounts, too early to judge`; missing age or unreadable history is
  counted as unknown, not silently treated as active. The summary includes these counts, fallback usage
  and stale activity. This needs `signInActivity` (AuditLog.Read.All and Microsoft Entra ID P1).
  If it can't be read, the check is skipped and the result says so.
- No working Microsoft 365 Copilot license, when the policy turns on a service that needs one
  (`LicensedServices`, default `cowork` and `code`). Working means the license's SKU includes a Copilot service
  plan, that plan isn't disabled, and the assignment isn't in an error state.

All-users policies aren't checked here; `MP.AIGOV.1025` reports them. At most `AIGOV.MaxSpendingPolicyMembers`
(default 5,000; `0` means no cap) unique members are checked per run, and the table shows the first 100. When
members go past the cap, the result starts with the coverage, for example "Partial coverage: checked 5000 of
11459 unique member(s) (43%)". A user in several groups counts once. A run with no findings but partial coverage
skips instead of passing, because the unchecked members could have problems. Raise the setting or set it to `0`
to check everyone; expect about one sign-in read per 15 members.
Sign-in reads use filtered collections of at most 15 IDs, with paging handled by Maester, rather than a
separate sign-in request for every member.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note. Turning the sign-in check off with `InactiveDays` 0 is a setting, so it still passes.

**Changed Dec 18, 2026:** an enabled policy whose `@odata.type` the Graph API doesn't document (possibly a Copilot Studio resource-based policy) has no documented groups. It isn't judged and is listed; when such policies are the only enabled ones, the check skips as partial instead of passing. See [Copilot Studio spending](how-spending-checks-work.md#copilot-studio-spending-resource-based-policies). Unit tested only.

<a id="mp-aigov-1033"></a>

## MP.AIGOV.1033: Copilot connectors users can search should only take content from apps you govern

> [!NOTE]
> **Validated** 2026-11-10 against a real Microsoft 365 test tenant. Confirmed `GET
> /external/connections` with `-Select configuration` returns `configuration.authorizedAppIds` as
> documented. The tenant has exactly one synced connection (`state: draft`), which the run correctly
> excluded from scope and counted ("1 draft or obsolete connection(s) skipped") -- the run correctly
> **Passed** (true negative: zero searchable connectors, inventory table empty). The Medium/Low
> findings paths (missing or foreign-owned service principal, `limitExceeded`, no description)
> were not exercised against real data this run; re-validate those once a `ready` or
> `limitExceeded` connection exists in the tenant.

Checks the synced (indexed) Copilot connectors that users can search, read from
`GET /external/connections`. A connection is in scope when its `state` is `ready`, or `limitExceeded`
(the index is full, but what's already indexed is still searchable). Draft and obsolete connections
are skipped and counted.

| Severity | Check |
| --- | --- |
| Medium | `configuration.authorizedAppIds` lists an app with no service principal in this tenant |
| Medium | `configuration.authorizedAppIds` lists an app owned by another organization (not this tenant, not Microsoft). That app can write content users then get back from Copilot. |
| Low | `state` is `limitExceeded`, so answers draw on only part of the source |
| Low | The connection has no description |

The result always includes a table of every connector users can search, so it doubles as the
inventory.

**Not covered (Graph doesn't expose it):** the staged-rollout audience and per-item access rules,
such as a gallery connector set so every user sees all content. Check those in the Microsoft 365
admin center under **Copilot > Connectors > Your connections**. Federated (live, MCP-based)
connectors aren't external connections; MP.AIGOV.1007, 1008, 1010, 1011 and 1016 cover them through
the agent catalog.

**Fixed Dec 10, 2026 (issue #82):** the check reads `organization` for the tenant ID, so it now declares `Organization.Read.All`. When the tenant ID or an authorized app lookup can't be read and nothing is found, it skips as a partial check instead of passing with the outside-app rule turned off.

<a id="mp-aigov-1034"></a>

## MP.AIGOV.1034: AI administration roles should be eligible through PIM and held by a small number of internal users

Checks the three Microsoft Entra roles that control Copilot and agents: **AI Administrator**, **Agent ID
Administrator** and **Agent Registry Administrator**. All three are labeled privileged in the Entra roles reference.
AI Administrator can change every Copilot setting, approve and publish agents, manage admin consent request
policies, and manage the full lifecycle of agent identities and blueprints.

Reads `GET /roleManagement/directory/roleAssignmentScheduleInstances` (active) and
`roleEligibilityScheduleInstances` (PIM eligible) for each role with the principal expanded. A group that holds a
role is replaced by its [transitive members](https://learn.microsoft.com/graph/api/group-list-transitivemembers?view=graph-rest-1.0).
Expanded users can omit `userType`; a nested-selection attempt failed during live validation.
The test reads `users/{id}?$select=id,userType` once per affected user, using `User.Read.All`,
and skips if user type still cannot be established. It reports:

- **Permanent active assignment** (`assignmentType` `Assigned`, no `endDateTime`). Microsoft's agent prerequisites
  guidance recommends PIM just-in-time activation for AI Administrator. (High)
- **Guest holder**, active or eligible, direct or through a group. (High)
- **Service principal holder.** `MT.1209` covers agent identities with privileged roles; this catches other apps. (High)
- **More distinct holders than `MaxHoldersPerRole`** (default 3, setting `AIGOV.MaxAiAdminRoleHolders`). (Medium)
- **No holder:** a role with no active or eligible principal. A group counts only if it has at least one member. (Low)

The reported severity is the highest finding.

**Changed Dec 17, 2026 (issue #122):** a role that no one holds used to pass. It now fails (Low) and is listed with
the reason: no active or eligible assignment, or only groups with no members. Microsoft's
[Zero Trust assessment](https://learn.microsoft.com/security/zero-trust/assessment/ai-pillar) checks that every AI
admin role has at least one assigned principal, because a role no one holds has no accountable operator. The check
uses the same reads and permissions as before; `RoleManagement.Read.Directory` is listed by Learn for the eligibility
read. If eligible assignments can't be read and a role has no active holder, an eligible holder may exist, so the role
isn't reported; with no other finding the check skips as partial and names the role. A group whose members can't be
read still counts as a holder; the run is partial as before. Other outcomes are unchanged. Only Microsoft Entra
directory role assignments are read: workload-native administrators (Microsoft Purview role groups, Microsoft Defender
custom roles, Power Platform admins) are outside the check, as the Zero Trust assessment also notes. Unit-tested only;
not run live since this change.

**Fixed Dec 14, 2026 (issue #117):** eligible holders and members of role-holding groups used to be left out. Both are now checked and counted. If [eligible assignments](https://learn.microsoft.com/graph/api/rbacapplication-list-roleeligibilityscheduleinstances?view=graph-rest-1.0) (needs Entra ID P2) or a group's members can't be read and nothing else is found, the check skips as partial. Permissions: `RoleManagement.Read.Directory` (accepted by Learn for both schedule reads), `User.Read.All`, `GroupMember.Read.All`. Users who are only eligible for a group through PIM for Groups still aren't read. Unit-tested only; not run live since this change.

If the PIM schedule API isn't available (no Entra ID P2), the test falls back to `roleAssignments` and says it
can't tell permanent from activated assignments. AI Reader isn't checked: it can't change settings.

Framework: CISA draft SCuBA agent baseline MS.SI.6.4 (AI admin roles by least privilege); NIST 800-53 AC-6(5), AC-2(7).

> [!NOTE]
> **Validated** Nov 18, 2026 against a live test tenant. Correctly **Failed** (true positive):
> 104 active assignments across the three roles were `Assigned` with no `endDateTime`; each role
> exceeded three holders. Independent eligibility reads returned zero entries. Expanded principals
> omitted `userType`; explicit reads confirmed all 58 distinct users were members. Added explicit
> user-property reads with regression coverage; no actual guest or app assignment was present.
>
> **Seeded rerun** Nov 18, 2026: an agent identity given AI Administrator as a permanent active assignment (a test object created for this run and removed afterwards)
> was reported as a non-human holder, as expected. The guest branch is still unproven: the test tenant blocks guest invites.

**Fixed Dec 10, 2026 (issue #73):** without PIM schedule data the check can't tell permanent assignments from activated ones. It used to pass and say *none is permanent*. It now skips as a partial check when there are active assignments and no other finding. Guest, non-human and crowded-role findings still fail in fallback mode.

<a id="mp-aigov-1035"></a>

## MP.AIGOV.1035: Agent identity blueprints should not authenticate with client secrets

Checks agent identity blueprints for client secrets. Reads `GET /applications/microsoft.graph.agentIdentityBlueprint`
with `passwordCredentials` and `keyCredentials`, then each flagged blueprint's `federatedIdentityCredentials`.

A blueprint fails when it has at least one client secret that hasn't expired, whether or not it also has a
certificate or a federated credential. Already-expired secrets are left to `MT.1208`.

This is broader than `MT.1208`, which flags a secret only when it sits beside a federated credential, is expired,
is too long-lived, or is one of too many. It is your coverage matrix row **P2**.

Framework: CISA draft SCuBA agent baseline MS.SI.2.1 (SHALL use federated credentials or certificates, not client
secrets); CISA/NSA *Careful Adoption of Agentic AI Services* (replace static, long-lived secrets); NIST 800-53 IA-5.

> [!NOTE]
> **Validated** Nov 18, 2026 against a live test tenant. Correctly **Failed** (true positive):
> 2 of 6 blueprints had an active password credential. Independent reads confirmed that
> `applications/{id}/federatedIdentityCredentials` works for this derived type; two blueprints
> returned one federated credential each. No certificate credentials were present.

<a id="mp-aigov-1036"></a>

## MP.AIGOV.1036: Enabled agent identities should have at least one active sponsor

**Fixed Dec 14, 2026 (issue #110):** if any sponsor read fails and nothing is found, the check now skips as a partial check instead of passing.

Checks that every enabled agent identity still has an active sponsor. Reads
`GET /servicePrincipals/microsoft.graph.agentIdentity`, then each enabled agent identity's
`/microsoft.graph.agentIdentity/sponsors`. A sponsor is active when it is a group, or its `accountEnabled` is true.

**Fixed Dec 14, 2026 (issue #44):** a sponsor returned without `accountEnabled` used to count as active. Graph returns [limited properties](https://learn.microsoft.com/graph/permissions-overview#limited-information-returned-for-inaccessible-member-objects) for objects the app can't read, so it is now unknown: if an agent has no sponsor known to be active and one that is unknown, and nothing else is found, the check skips as partial. Needs `User.Read.All`.

An enabled agent identity fails when it has no sponsors left or every sponsor is disabled. Entra requires a
sponsor when an agent identity is created, so this usually means a sponsor left without a Lifecycle Workflows
sponsor transfer.

`MT.1205` covers sponsors on blueprints and blueprint principals only; `MP.AIGOV.1004` flags exactly one sponsor with
zero owners.

Framework: CISA draft SCuBA agent baseline MS.SI.3.1 (every agent SHALL have a sponsor and an owner); NIST 800-53 AC-2.

> [!NOTE]
> **Validated** Nov 18, 2026 against a live test tenant. Correctly **Passed** (true negative):
> all 11 enabled agent identities had one sponsor. Independent reads of the derived-type sponsor
> navigation returned `@odata.type` `#microsoft.graph.user` and `accountEnabled=true` for all 11.
>
> **Seeded rerun** Nov 18, 2026: an agent identity whose only sponsor was a disabled user (a test object created for this run and removed afterwards) was
> reported with "every sponsor is disabled", as expected. Both branches are now proven live.

<a id="mp-aigov-1037"></a>

## MP.AIGOV.1037: Agents discovered by Microsoft Defender should have a Microsoft Entra identity

**Fixed Dec 14, 2026 (issue #129):** an `AgentsInfo` table with no cloud agent record in 30 days now skips instead of passing. Cloud agent discovery needs [security for AI agents, including the Microsoft 365 connector](https://learn.microsoft.com/defender-xdr/security-for-ai/ai-agent-inventory), and a tenant without it must not look compliant. A tenant that truly has no cloud agents also skips.

Reconciles Microsoft Defender's agent inventory with Microsoft Entra. Runs an advanced hunting query through Graph
(`POST /security/runHuntingQuery`, via Maester's `Invoke-MtGraphSecurityQuery`) against the `AgentsInfo` table,
latest record per agent. Agents whose `LifecycleStatus` is `Deleted`, `Uninstalled` or `Blocked` are dropped, and
`Draft` agents are counted for information until they're published.

Column names differ between the `AgentsInfo` documentation (`AgentName`, `EntraAgentId`, `EntraBlueprintId`) and
some live tenants (`Name`, `EntraAgentID`, `EntraBlueprintID`). The query reads whichever exists with
`column_ifexists`. A missing `AgentsInfo` table skips with the Agent 365 prerequisite message; other query or
schema errors are reported as errors, not mistaken for a missing license.

A cloud agent fails when both `EntraAgentId` and `EntraBlueprintId` are empty: Defender sees it, but it has no Entra
identity to govern with Conditional Access, sponsors or ID Protection. Agents on the `LocalAgents` platform (tools
Defender for Endpoint found on devices) are reported for information only.

Agents on platform `Other` with no owners and no source agent ID are vendor agents from the Microsoft 365 agent
catalog (store apps). They run inside Copilot, are governed through the catalog (see `MP.AIGOV.1007`), and don't
get an Entra agent identity, so they're counted for information only. Vendor agents that act on their own, such as
Frontier agents, do have an Entra agent identity and are still checked.

Every result ends with a count by `Platform`: agents, agents with no Entra identity, and whether the platform is
counted. Some platforms run every agent as the signed-in user and never create an Entra agent identity. After you
review the counts, list those platforms in the `AIGOV.ExcludedAgentPlatforms` setting; their agents are then
reported for information only. The finding table lists at most 100 agents.

`AgentsInfo` replaced `AIAgentsInfo` in June 2026. The table needs Microsoft Defender XDR with Microsoft Agent 365;
without it the test skips. This is your coverage matrix row **G19**, now reachable through Graph.

Framework: CISA/NSA *Careful Adoption of Agentic AI Services* (trusted registry reconciled against live agents, deny
unregistered agents); NIST 800-53 CM-8; AI RMF GOVERN 1.6.

> [!NOTE]
> **Validated** Nov 18, 2026 against a live test tenant after correcting the source-column names.
> Correctly **Failed** (true positive): independent hunting returned 434 latest nondeleted agents,
> including 3 `LocalAgents`, 3 `Copilot Studio` and 428 `Other` rows. Of 431 cloud rows, 421 had
> neither Entra identifier. The corrected Maester run reports the same finding; local rows remain
> informational. The original query's scalar-column error had incorrectly triggered the table-unavailable skip.
> 428 of the flagged rows were on the `Other` platform. The platform breakdown, lifecycle and draft filters, and
> `AIGOV.ExcludedAgentPlatforms` were added afterwards so you can tell unregistered agents from a platform that
> never uses Entra identities.
>
> **Rerun** Nov 18, 2026 (commit `783b36e`): **Failed**, 421 of 429 counted agents. An independent hunting
> query agreed: 434 agents not removed, minus 3 local agents and 2 Copilot Studio drafts. All 421 were on
> platform `Other`, published to Copilot, Teams, Outlook or Office, with `ToolsAuthenticationType`,
> `Availability` and `Model` blank. The table doesn't show whether those agents run as the signed-in user, so
> no platform is excluded. `Other` is a catch-all, so excluding it would also hide real unregistered agents.
> The live schema uses `Name`, `EntraAgentID`, `EntraBlueprintID` and `Description`, not the documented names;
> `column_ifexists` handles both.
>
> **Portal check** Nov 18, 2026: the 421 were vendor agents from the Microsoft 365 agent catalog (for example
> Workday, Figma, Adobe and TeamViewer apps). Five opened in Defender's AI agents page had no owners, source agent
> ID, Entra agent ID or blueprint. A hunting query showed all 421 had no owners and no source agent ID; the 7
> `Other` agents with an Entra identity were autonomous agents such as Frontier agents and Azure SRE Agent. The
> test now counts owner-less, source-less `Other` agents as vendor catalog agents, for information. Run live with
> that rule (as a hunting query): 428 catalog agents, 3 local, 2 drafts, 1 counted Copilot Studio agent with an
> Entra identity, so the test would pass. No tenant-built Agent Builder agents were present, so it's not proven
> that those carry owners; if one has no owners, it would be treated as a catalog agent.
>
> **Maester run** Nov 18, 2026 (commit `269d53e`): **Passed** in about 10 seconds. One counted Copilot Studio agent,
> with an Entra identity; 428 `Other` agents reported as vendor catalog agents, 3 local agents and 2 drafts not
> counted. The pass comes from the classification: the 421 catalog agents still have no Entra identity.

<a id="mp-aigov-1038"></a>

## MP.AIGOV.1038: MCP tools should match the definitions you approved

**Fixed Dec 14, 2026 (issue #95):** the fingerprint now includes the MCP server's scheme and host and its `authorization.type`, so moving a tool to another server or changing its authentication is drift. Fingerprints made before this date no longer match: every tool in an older baseline shows as **Changed** once. Review the tools and save the new fingerprints.

**Fixed Dec 14, 2026 (issue #112):** a package whose server definition is missing, empty or an unrecognized shape now counts as not evaluated, so the check doesn't pass on it.

Detects MCP tools that changed after you approved them (a "rug pull"). Reads every MCP tool in Copilot catalog
packages users can reach, fingerprints each tool's name, description, input schema, annotations, server scheme and host,
and authorization type with SHA-256, and compares them with the baseline in the `AIGOV.McpToolBaseline` setting.

- **Changed:** a baseline tool whose fingerprint differs. (Medium)
- **New:** a reachable tool that isn't in the baseline. (Medium)
- Removed tools are listed for information only.

With no baseline set, the test skips and prints the current fingerprints as JSON. Review those tools, then add the
approved entries to `maester-config.json`:

```json
{
  "GlobalSettings": {
    "AIGOV.McpToolBaseline": [
      { "PackageId": "<package id>", "ToolName": "search", "Fingerprint": "<sha256>" }
    ]
  }
}
```

Framework: CISA/NSA *Careful Adoption of Agentic AI Services* (allow-list tools and versions, verify origin and
currency); CIS Controls v8.1 MCP Companion Guide; NIST 800-53 CM-2, CM-3.

> [!NOTE]
> Drift comparison remains unit-tested only. The live attempts below exercised metadata availability
> and baseline output, not changed fingerprints.
>
> Live attempt Nov 18, 2026: both reachable MCP packages exposed only `mcpServerUrl`, not tool
> definitions. The test now skips explicitly rather than printing an empty baseline as usable
> evidence. Baseline approval, changed fingerprints and repeated-run stability remain unvalidated.
>
> Seeded rerun Nov 19, 2026: the seeded app's tool definitions were readable. The test skipped (no baseline) and
> printed fingerprints for 2 tools, as designed. The drift branch still needs a run with a baseline set.

Packages that omit `mcpToolDescription.tools` are listed in the result and left out of the comparison; their
baseline entries aren't reported as removed. Tools from the other packages are still checked. Any drift fails
the test. With no drift but some packages missing definitions, the test skips as a partial check instead of
passing. If no package lists tools, it skips. It does not contact the remote MCP server to obtain missing
definitions.

Rerun Nov 18, 2026 (commit `783b36e`): still **Skipped**. Two reachable packages, zero tool definitions; an
independent read of the raw package definitions agreed. The skip reason now names those packages.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

**Fixed Dec 14, 2026 (issue #69):** when two servers in one package offer a tool with the same name, each can have its own baseline entry. A tool matches if any approved fingerprint for that package and tool name matches.

<a id="mp-aigov-1039"></a>

## MP.AIGOV.1039: MCP tool descriptions should describe the tool, not instruct the model

**Fixed Dec 14, 2026 (issue #112):** a package whose server definition is missing, empty or an unrecognized shape now counts as not evaluated, so the check doesn't pass on it.

Checks MCP tool descriptions for text aimed at the model rather than the reader (tool poisoning), and for tools with
no behavior annotations. Reads every MCP tool in Copilot catalog packages users can reach.

- **Steering text** (Medium): the description or any text in the input schema matches a pattern such as "ignore
  previous instructions", "always call this tool", "do not tell the user", or a request to send credentials. Tune
  the patterns with the `AIGOV.McpSteeringPatterns` setting.
- **No annotations** (Low): none of `readOnlyHint`, `destructiveHint`, `idempotentHint` or `openWorldHint` is set, so
  `MP.AIGOV.1011` and reviewers can't tell what the tool does. Since pack 0.21.0 this is reported only for packages
  Microsoft didn't publish ([`type`](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage));
  Microsoft-published tools without annotations are counted in the result. Steering text is checked on every package.
  Live Dec 4, 2026: rows went from 187 to 1 (the seeded steering tool), with 186 Microsoft-published tools counted. The
  result also named 33 reachable packages that list an MCP server but no tool definitions.

Matches are a prompt for review, not proof of an attack.

Framework: CISA/NSA *Careful Adoption of Agentic AI Services* (standardize tool descriptions, avoid persuasive
language, validate tool selection); NIST 800-53 SI-10.

> [!NOTE]
> The steering branch was validated in the seeded Nov 19, 2026 run below. Earlier attempts and the
> remaining branch limitations are retained as validation history.
>
> Live attempt Nov 18, 2026: two reachable packages supplied no tool definitions, descriptions or
> annotations. Corrected an unsupported pass over zero parsed tools to an explicit skip.
> There were no available tool descriptions to review; steering-pattern accuracy remains unvalidated.
>
> Seeded attempt Nov 18, 2026: a custom app declaring two MCP tools was uploaded in the Teams admin center, but it
> did not appear in the Copilot package catalog within an hour, so it couldn't be evaluated. A source review found
> that a tool with both steering text and no annotations was reported for steering text only; it now lists both.
>
> **Seeded rerun** Nov 19, 2026: the custom app (a test object created for this run) reached the catalog. The test
> **Failed** (Medium) as expected: 1 tool with steering text, 0 tools without annotations. The steering branch is
> validated live; the no-annotations branch is still unit-tested only.

Packages that omit `mcpToolDescription.tools` are listed in the result; tools from the other packages are
still checked, and any steering text or missing annotation fails the test. With no findings but some packages
missing definitions, the test skips as a partial check instead of passing, because missing metadata isn't a
clean description. It does not contact remote MCP servers.

Rerun Nov 18, 2026 (commit `783b36e`): still **Skipped**. Two reachable packages, zero tool definitions; an
independent read of the raw package definitions agreed. The skip reason now names those packages.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

<a id="mp-aigov-1040"></a>

## MP.AIGOV.1040: Sensitivity labels should include a sites and groups label and use unique names

Checks the sensitivity label taxonomy that Copilot DLP, Restricted Content Discovery and agent knowledge controls rely
on. Reads `GET /security/dataSecurityAndGovernance/sensitivityLabels` (v1.0) and flattens sublabels.

- **No label scoped to sites or groups** (`applicableTo` without `site` or `unifiedGroup`). (Medium)
- **Two enabled labels with the same full name** (parent/child). (Low)
- **No enabled labels at all.** (Medium)

Whether a default label is set is reported for information only: `isDefault` reflects a label policy, which this API
may not resolve at tenant level. `MT.1173` checks that labels are published.

Framework: CISA draft SCuBA agent baseline MS.SI.6.1, 6.3, 7.2, 7.4; NIST 800-53 AC-16.

> [!NOTE]
> **Validated** Nov 18, 2026 against a live test tenant. Correctly **Passed** (true negative):
> 8 root labels included 7 inline sublabels; 4 of the 15 enabled labels applied to sites or groups,
> with no duplicate full names. Root `applicableTo` values were strings; all root `isDefault`
> properties were present and false.

<a id="mp-aigov-1041"></a>

## MP.AIGOV.1041: Agent identity blueprints from other organizations should come from a verified publisher

Checks who published the agent identity blueprints that other organizations own. Reads the tenant ID and
`GET /servicePrincipals/microsoft.graph.agentIdentityBlueprintPrincipal` with `appOwnerOrganizationId` and
`verifiedPublisher`. A blueprint principal owned by another tenant (not yours, not Microsoft's) fails when
`verifiedPublisher.verifiedPublisherId` is empty.

`MT.1207` checks whether foreign blueprint principals hold privileged roles; this test checks the publisher.

**Fixed Dec 14, 2026 (issue #87):** publisher data used to be judged over every blueprint principal, including your own and Microsoft's, so a tenant with no other-organization blueprints skipped forever. Now:

- No blueprint principal from another organization passes.
- A foreign principal whose `verifiedPublisher` has an empty ID is unverified and fails.
- A foreign principal returned without the `verifiedPublisher` property wasn't judged. With no other finding, the check skips as partial.
- The check still skips if the endpoint rejects `verifiedPublisher`.

The empty-ID reading follows the [verifiedPublisher](https://learn.microsoft.com/graph/api/resources/verifiedpublisher?view=graph-rest-1.0) property of the [blueprint principal](https://learn.microsoft.com/graph/api/resources/agentidentityblueprintprincipal?view=graph-rest-1.0). No live tenant has shown a populated ID on this derived type yet, so confirm a verified vendor doesn't appear as unverified.

Framework: CISA/NSA *Careful Adoption of Agentic AI Services* (trusted registry of third-party components, verify
origin); NIST 800-53 SR-3, SA-9; AI RMF GOVERN 6.1.

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). Run it against your
> tenant and check the result before relying on it.
>
> Live attempt Nov 18, 2026: selecting `verifiedPublisher` succeeded for all 8 principals, but all
> returned empty publisher IDs. All owner-organization fields were populated; no foreign principal
> was present. The test then skipped (since Dec 14, 2026 such a tenant passes, see above). Foreign-publisher
> classification is not established by this tenant.

**Added Dec 8, 2026 (run live by calling the test directly: a non-matching list failed High, a wildcard list fell back to the publisher result):** `AIGOV.ApprovedForeignBlueprints` fails (High) any other-organization blueprint that is not listed, even when publisher data is missing.

The check has no fixed severity. A result is High when a blueprint isn't on `AIGOV.ApprovedForeignBlueprints`, and Medium when the only findings are unverified publishers (see [Shared rules used by several checks](#shared-rules-used-by-several-checks)).

<a id="mp-aigov-1042"></a>

## MP.AIGOV.1042: Web search in Copilot should be off, or limited to Web mode

Reads the *Allow web search in Copilot* policy through `GET /copilot/admin/policySettings/microsoft.copilot.allowwebsearch`
(beta).

| Value | Meaning | Result |
| --- | --- | --- |
| `1` | Web search off for Microsoft 365 Copilot and Copilot Chat | Pass |
| `2` | Off in Work mode, on in Web mode and Copilot Chat | Pass, with a note |
| `0` | On | Fail (Low) |
| Not set | On for everyone in commercial tenants; off by default in GCC and DoD | Fail (Low); Pass in GCC and DoD |

Web search data is handled under Bing consumer terms. The API supports **delegated permissions only**, so the test
skips in an app-only run. It returns 502 when a tenant has too many group-level Copilot policies; the test skips then.

Framework: CISA draft SCuBA agent baseline MS.SI.10.3; NIST 800-53 AC-4.

> [!NOTE]
> **Validated** Nov 18, 2026 against a live test tenant for the unconfigured-policy case. Correctly
> **Failed** (true positive): raw `value=null` and `policyId=null` matched the user's confirmation
> that Apps admin center shows Not configured. The singleton request now disables paging as well
> as caching; otherwise Maester unwraps scalar `value` and loses the complete policy object.
> Configured values remain covered by unit tests, not live observations.

**Fixed Dec 14, 2026 (issue #69):** a setting scoped only to group-level policies returns 422 ([copilotPolicySetting](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/resources/copilotpolicysetting)); the check now skips with that reason. In GCC and DoD web search is [off by default](https://learn.microsoft.com/copilot/plan/manage-public-web-access), so an unset policy passes there when `Environment.Cloud` in the Maester config says so.

<a id="mp-aigov-1043"></a>

## MP.AIGOV.1043: Copilot DLP policies should block sensitive prompts, labeled content, and web search for sensitive prompts

Checks what your enforced Copilot DLP policies protect. Reads DLP policies and rules with Security & Compliance
PowerShell (`Get-MtExo -Request DlpCompliancePolicy` and `DlpComplianceRule`). Only policies that target the Microsoft 365
Copilot location, are enabled, in `Mode` `Enable` and not in simulation count, and only their rules that aren't
disabled.

| Protection | How a rule is recognized | Severity if missing |
| --- | --- | --- |
| Block prompts with sensitive info types | SIT condition + `RestrictAccess` `UploadText` or `ExcludeContentProcessing` = `Block` | Medium |
| Block labeled files and email | Sensitivity label condition + `RestrictAccess` `ExcludeContentProcessing` = `Block` | Medium |
| Block web search for sensitive prompts | `RestrictWebGrounding` = `true` | Low |
| Exclude external email from grounding (preview) | `FromScope` `NotInOrganization` + the processing block | Low |

A protection counts as on only when a policy that applies to the whole tenant turns it on. The scope is read from the
Copilot location's `Inclusions` and `Exclusions` in the policy's `Locations`, `MicrosoftCopilotLocation`,
`LocationInclusions` when Copilot is the only location, and `PolicyRBACScopes`, the same properties Maester core's
CIS M365 3.2.3 reads. A protection turned on only for some users, groups or administrative units fails at **Low**, with
the scope shown. Exclusions from a tenant-wide policy are listed and don't fail. When the only policies turning a
protection on have no readable scope, the test skips as a partial check.

**Fixed Dec 14, 2026 (issue #57):** a pilot-only policy used to pass. The scope shape of `Get-DlpCompliancePolicy`
output isn't yet confirmed live; Learn documents the input shape
([New-DlpCompliancePolicy](https://learn.microsoft.com/powershell/module/exchangepowershell/new-dlpcompliancepolicy)).

When no enforced Copilot DLP policy exists the test skips: `MT.1175` and CIS M365 3.2.3 report that. Rule conditions
are matched from the rule's text, so confirm a *Missing* row in the Purview portal. Blocking labeled content needs
Microsoft 365 E5-level Purview; blocking prompts is available to all Copilot users.

Framework: CISA draft SCuBA agent baseline MS.SI.10.2, 10.3, 10.5, 10.6; NIST 800-53 AC-4.

> [!NOTE]
> Enforced-rule matching was validated in the Nov 19, 2026 rerun below. The earlier attempts explain
> why the original rule parsing changed.
>
> Live attempt Nov 18, 2026 read 5 policies and 9 rules. The only Copilot policy was in
> `TestWithNotifications` with `IsSimulationPolicy=true`; the skip for no enforced policy was
> correct, not proof of rule coverage. Its `Locations` was a JSON string containing `Copilot.M365`,
> and `EnforcementPlanes` included `CopilotExperiences`. Its rule used a `RestrictAccess` array
> with `setting=UploadText`, `value=Block`, and a sensitive-information array of named conditions.
> Synthetic fixtures now use these shapes. Matching recognizes the prompt-upload action and
> requires the block value on the same action, without treating it as labeled-content grounding.
> The user confirmed the simulation state and sensitive-prompt block in Purview. Enforced-rule
> classification remains unvalidated because there was no enforced Copilot policy.
>
> **Seeded rerun** Nov 18, 2026: an enforced Copilot policy made in the Purview portal (a test object created for this run and removed afterwards) blocked
> prompts with Credit Card Number. The test failed (Medium) as expected, but reported 4 of 4 protections off: it
> missed the prompt block. Portal-made rules store `RestrictAccess` as `value=Block` with no `setting`, and put
> the activity in `AdvancedRule` as `HasActivity = UploadText`. Fixed: a block with no setting counts as a prompt
> block when the rule's activity is `UploadText`, and as a content-processing block otherwise. Unit-tested with
> the live shape; rerun to confirm it now reports 3 of 4.
>
> **Rerun** Nov 19, 2026: reported **3 of 4** protections off, as expected after the fix. Validated live.

<a id="mp-aigov-1044"></a>

## MP.AIGOV.1044: Copilot interaction audit records should be retained for at least your required period

Checks how long Copilot and agent interaction audit records are kept. Reads `Get-UnifiedAuditLogRetentionPolicy`
(Security & Compliance PowerShell). A policy covers Copilot when its `RecordTypes` include `CopilotInteraction`
(Microsoft 365 Copilot, Copilot Chat, Cowork, Security Copilot and Copilot Studio agents) or are empty (all record
types), and it isn't narrowed by `Operations` or `UserIds`. When several apply, the lowest `Priority` number wins.
The test skips when the winner can't be told or its duration isn't recognized.

**Fixed Dec 14, 2026 (issue #58):** the check used the longest matching policy and ignored catch-all policies
([Manage audit log retention policies](https://learn.microsoft.com/purview/audit-log-retention-policies)). Learn lists
7 day, 30 day and 3 year options but not the values the cmdlet returns for them, so those names are unconfirmed.

Fails (Medium) when no policy covers `CopilotInteraction`, or the winning one is shorter than `MinimumRetention`
(default `TwelveMonths`, setting `AIGOV.MinimumAiAuditRetention`). Without a policy, Audit (Standard) keeps these
records for 180 days (which passes a `SixMonths` minimum). Coverage of `ConnectedAIAppInteraction` is reported for information.

Needs Microsoft Purview Audit (Premium); ten-year retention needs the add-on license. `MT.1172` checks that the
unified audit log is on.

Framework: CISA draft SCuBA agent baseline MS.SI.5.1, 11.4; NIST 800-53 AU-11.

> [!NOTE]
> **Validated** Nov 18, 2026 against a live test tenant for the missing-policy case. Correctly
> **Failed** (true positive): an independent `Get-UnifiedAuditLogRetentionPolicy` returned zero
> policies. With no objects, `RecordTypes`, presence of `Enabled`, and `RetentionDuration` value
> shapes could not be established; explicit-policy classification remains unvalidated.

**Fixed Dec 14, 2026 (issue #69):** with `AIGOV.MinimumAiAuditRetention` set to `SixMonths` and no covering policy, the 180-day default now passes. It skips as a partial check if a policy limited to some users or operations could keep records for less.

<a id="mp-aigov-1045"></a>

## MP.AIGOV.1045: Azure OpenAI and AI Services accounts should require Entra auth, restrict network access and be covered by Defender for AI

Checks the Azure resources behind Azure OpenAI and Microsoft Foundry. Reads Azure Resource Graph for
`Microsoft.CognitiveServices/accounts` of kind `OpenAI` or `AIServices`, and each of those subscriptions' Defender for
Cloud AI plan (`Microsoft.Security/pricings/AI`). An account fails (Medium) when:

- `disableLocalAuth` isn't `true` (API keys work, with no Entra identity or Conditional Access);
- `publicNetworkAccess` is `Enabled` and `networkAcls.defaultAction` isn't `Deny`;
- the subscription's Defender for AI Services plan isn't `Standard`.

**Fixed Dec 14, 2026 (issue #54):** a plan that can't be read (401, 403 or an error) used to be reported as Defender off.
It's now noted as unread, and when nothing else is found the check skips as a partial check. Only the subscription plan is
read: Microsoft's [Pricings - Get](https://learn.microsoft.com/rest/api/defenderforcloud/pricings/get) reference supports resource-level
reads only for virtual machines, scale sets and Arc machines.

Skips when no account is visible. Azure Policy may already enforce these settings; the pack's other Azure checks cover
deployments, logs, hosted-agent egress and agent role assignments.

**Fixed Dec 14, 2026 (issue #114):** when no account is visible, the check now skips instead of passing. Azure returns the same empty list when there are no accounts and when Maester has no role on the subscriptions.

Framework: NIST 800-53 IA-2, SC-7, SI-4.

> [!NOTE]
> Network and Defender findings were validated in the seeded run below. The key-auth failure branch
> remains unit-tested only.
>
> Live attempt Nov 18, 2026 returned no matching AI accounts, and an independent subscription
> enumeration returned zero accessible subscriptions. The empty-inventory pass is not proof of
> account hardening or Defender coverage. No subscription was available for a pricing GET;
> `disableLocalAuth`, `publicNetworkAccess`, and `pricingTier` remain unvalidated.
>
> **Seeded rerun** Nov 18, 2026: an Azure OpenAI account created in the portal with default settings (a test object created for this run and removed afterwards)
> correctly **Failed**: public network access with default action `Allow`, and Defender for AI Services on the
> `Free` tier. Key auth was not reported, correctly: the portal created the account with `disableLocalAuth=true`.
> Resource Graph and a direct ARM read agreed. The key-auth branch is still unproven live.
>
> Rerun Nov 19, 2026 (Maester 3.0.0-rc83): same result, Failed for public network access and Defender `Free`.

<a id="mp-aigov-1046"></a>

## MP.AIGOV.1046: Azure AI model deployments should use a content filter that blocks prompt attacks

**Fixed Dec 14, 2026 (issue #113):** when nothing is found but part of the data wasn't read or returned, the check now skips as a partial check instead of passing.

Checks the content filters on Azure OpenAI and Microsoft Foundry model deployments. Reads the accounts from
Azure Resource Graph (`Microsoft.CognitiveServices/accounts` of kind `OpenAI` or `AIServices`), then each
account's deployments (`{account}/deployments`) and content filters (`{account}/raiPolicies`) from Azure
Resource Manager. A text model deployment fails (Medium) when:

- it has no content filter (`raiPolicyName` is empty);
- its content filter doesn't turn on **and block** Prompt Shields for user prompts (the `Jailbreak` filter).
  Annotate-only still lets the attack reach the model;
- with `AIGOV.RequireIndirectAttackFilter` set to `true`, its content filter doesn't turn on and block Prompt
  Shields for indirect attacks (instructions hidden in documents, email or web pages the model reads).

Embedding, speech and image models are left out. A deployment on `Microsoft.DefaultV2` that the account
doesn't list is counted as passing, because Microsoft documents Prompt Shields for user prompts as on by
default. The filter's `Mode` is shown for information: `Asynchronous_filter` lets streamed completions
return before filtering finishes. No deployments is a pass. Skips when no account is visible.

**Fixed Dec 14, 2026 (issue #114):** when no account is visible, the check now skips instead of passing. Azure returns the same empty list when there are no accounts and when Maester has no role on the subscriptions.

Frameworks: MCSB v2 AI-2 (multi-layered content filtering); OWASP LLM01 (prompt injection) and ASI01 (agent
goal hijack); NIST 800-53 SI-10.

> [!NOTE]
> The control names
> (`Jailbreak` or "user prompt attack"; "indirect" or "document attack") are matched by pattern, and a
> control counts as blocking when `blocking` is true or `action` is `BLOCKING`.
>
> **Seeded runs** Nov 19, 2026 (a gpt-5.4-mini deployment created for these runs in the test resource group):
> with `Microsoft.DefaultV2` the test **Passed**; the account's `raiPolicies` list returned DefaultV2 with a
> `Jailbreak` filter (`enabled`, `blocking`, source `Prompt`), so the name match, not the fallback, made the pass.
> Switched to the older built-in `Microsoft.Default`, which has no Jailbreak filter, it **Failed** (Medium) with
> "Prompt Shields for user prompts off or annotate-only". Both branches are validated live. The account also lists
> `Microsoft.MAIDefault`, whose Jailbreak filter is on but not blocking. The indirect-attack filter name is still
> unconfirmed: none of the built-in filters returned it.

<a id="mp-aigov-1047"></a>

## MP.AIGOV.1047: Azure OpenAI and AI Services accounts should export their audit and request logs

**Fixed Dec 14, 2026 (issue #113):** when nothing is found but part of the data wasn't read or returned, the check now skips as a partial check instead of passing.

Checks that Azure OpenAI and Microsoft Foundry accounts keep their resource logs. Reads the accounts from
Azure Resource Graph (`Microsoft.CognitiveServices/accounts` of kind `OpenAI` or `AIServices`), then each
account's diagnostic settings (`{account}/providers/Microsoft.Insights/diagnosticSettings`) from Azure
Resource Manager. Resource logs aren't stored anywhere until a diagnostic setting sends them to Log
Analytics, a storage account, an event hub or a partner solution.

An account fails (Medium) when no diagnostic setting with a destination turns on every category in
`AIGOV.RequiredAiLogCategories` (default `Audit` and `RequestResponse`). The `allLogs` category group counts
for every category, and the `audit` group counts for `Audit`. Settings without a destination are ignored.
Skips when no account is visible.

**Fixed Dec 14, 2026 (issue #114):** when no account is visible, the check now skips instead of passing. Azure returns the same empty list when there are no accounts and when Maester has no role on the subscriptions.

The account supports the `Audit`, `RequestResponse`, `Trace`, `AzureOpenAIRequestUsage` and
`ManagedNetworkEvent` categories. Add `Trace` or `AzureOpenAIRequestUsage` to the setting if you need them.

Frameworks: MCSB v2 AI-6 (monitoring and detection); Five Eyes Careful Adoption of Agentic AI (logging);
NIST 800-53 AU-2, AU-12.

> [!NOTE]
> Live run Nov 19, 2026: **Passed** on the one AI account in the test tenant. A direct ARM read confirmed it: a
> diagnostic setting deployed by Azure Policy sends the `allLogs` category group to Log Analytics (its separate
> `Audit` group entry was disabled and correctly ignored). The failure branch is still unproven live.

<a id="mp-aigov-1048"></a>

## MP.AIGOV.1048: Azure AI model deployments should only use approved models

**Fixed Dec 14, 2026 (issue #113):** when nothing is found but part of the data wasn't read or returned, the check now skips as a partial check instead of passing.

Checks that Azure OpenAI and Microsoft Foundry deployments only use models you approved. Reads the accounts
from Azure Resource Graph (`Microsoft.CognitiveServices/accounts` of kind `OpenAI` or `AIServices`), then each
account's deployments (`{account}/deployments`) from Azure Resource Manager, and compares each deployment's
model (`properties.model.name` and `version`) to `AIGOV.ApprovedModels`.

Each entry is a model name (`gpt-4.1`) or a name and version (`gpt-4o:2024-11-20`). Wildcards work
(`gpt-5*`, `text-embedding-3-*`), and matching ignores case. A deployment fails (Medium) when no entry
matches it.

No deployments is a pass. Skips when no account is visible.

**Fixed Dec 14, 2026 (issue #114):** when no account is visible, the check now skips instead of passing. Azure returns the same empty list when there are no accounts and when Maester has no role on the subscriptions.

The test **skips until you set** `AIGOV.ApprovedModels`, because only you know which models you approved:

```json
{
  "GlobalSettings": {
    "AIGOV.ApprovedModels": [ "gpt-4.1", "gpt-4o:2024-11-20", "text-embedding-3-*" ]
  }
}
```

Frameworks: MCSB v2 AI-1 (ensure use of approved models); OWASP ASI04 (agentic supply chain); NIST 800-53
CM-7.

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). Run it against your
> tenant and check the result before relying on it.

<a id="mp-aigov-1049"></a>

## MP.AIGOV.1049: Agentic users should not be able to share SharePoint content with external users

Checks that agentic users (agents with their own user identity) can't share SharePoint and OneDrive content with people outside your organization. Reads the
SharePoint tenant settings through Maester's SharePoint connection (`Get-MtSpo`, which uses `Get-PnPTenant`).

- **Pass:** `RestrictExternalSharingForAgents` is `True`, or external sharing is off for the whole tenant
  (`SharingCapability` is `Disabled`).
- **Fail (Medium):** `RestrictExternalSharingForAgents` is `False` and external sharing is on.
- **Skip:** the setting isn't returned. Microsoft lists it as preview, and older PnP.PowerShell versions don't
  read new tenant settings.

An agent that can share externally can move data out of the tenant with one action. That's the exfiltration
path the OWASP agentic list calls tool misuse.

Frameworks: OWASP ASI02 (tool misuse) and ASI03 (identity and privilege abuse); MCSB v2 AI-4 (least privilege
for agent functions); NIST 800-53 AC-21.

> [!NOTE]
> **Setting confirmed Nov 19, 2026:** `Get-PnPTenant` returned `RestrictExternalSharingForAgents = False` with
> `SharingCapability = ExternalUserAndGuestSharing` on a test tenant.
> **Live run** Nov 19, 2026 (Maester 3.0.0-rc83, PnP.PowerShell 3.5.0): **Failed** (Medium) as expected on the same
> tenant. Validated live. The setting is in preview.

**Fixed Dec 14, 2026 (issue #69):** the setting covers agentic users, not sharing an agent does as a signed-in person, so the title and messages say that ([restrict external sharing for agentic users](https://learn.microsoft.com/sharepoint/agentic-users-governance-restrict-share-external-agentic-users), which lists a Microsoft Agent 365 or Microsoft 365 E7 license). Blueprints blocked one by one (`RestrictExternalSharing`) are now listed; they don't change the result.

<a id="mp-aigov-1050"></a>

## MP.AIGOV.1050: Only SharePoint admins should manage Restricted Content Discovery and Restricted Access Control

**Fixed Dec 14, 2026 (issue #113):** when nothing is found but part of the data wasn't read or returned, the check now skips as a partial check instead of passing.

Checks that only SharePoint admins can change Restricted Content Discovery and Restricted Access Control on sites.
Reads the SharePoint tenant settings through Maester's SharePoint connection (`Get-MtSpo`, which uses
`Get-PnPTenant`).

- **Restricted Content Discovery** keeps a site's content out of organization-wide search and Microsoft 365
  Copilot answers.
- **Restricted Access Control** limits a site to the groups you name.

Both are controls you set while you fix oversharing for Copilot. When
`DelegateRestrictedContentDiscoverabilityManagement` or `DelegateRestrictedAccessControlManagement` is `True`,
site admins and owners can turn them off on their own sites. Both default to `False`. PnP.PowerShell returns
them as `DelegateRestrictedContentDiscoveryConfiguration` and `DelegateRestrictedAccessControlConfiguration`;
the check reads either name.

- **Fail (Low):** either setting is `True`.
- **Not returned:** a setting your PnP.PowerShell version doesn't read is listed and doesn't fail.
- **Skip:** neither setting is returned.

This check doesn't look at which sites have the restrictions on. Microsoft's tenant-wide report for that is
`Start-SPORestrictedContentDiscoverabilityReport` in SharePoint Online PowerShell.

Frameworks: Microsoft Zero Trust for Copilot (oversharing controls); OWASP LLM02 (sensitive information
disclosure); NIST 800-53 AC-6.

> [!NOTE]
> **Settings confirmed Nov 19, 2026:** `Get-PnPTenant` returned both settings (`...Configuration` names, both
> `False`) on a test tenant. **Live run** Nov 19, 2026 (Maester 3.0.0-rc83, PnP.PowerShell 3.5.0): **Passed** with
> both settings read under their PnP names. The pass branch is validated live; the fail branch is unit-tested only.

<a id="mp-aigov-1051"></a>

## MP.AIGOV.1051: Users should see a disclaimer before they share SharePoint content with an agent

Checks that people see a warning before they share a SharePoint site or its content with an agent. Reads the
SharePoint tenant settings through Maester's SharePoint connection (`Get-MtSpo`, which uses `Get-PnPTenant`).

- **Pass:** `EnableAgentWorkerSharingDisclaimer` is `True`.
- **Fail (Low):** it's `False`. Users can share with an agent worker or AI teammate without a prompt to think
  about what the agent will be able to read and act on.
- **Skip:** the setting isn't returned. Microsoft lists it as preview, and older PnP.PowerShell versions don't
  read new tenant settings.

Frameworks: OWASP ASI09 (human-agent trust exploitation); Microsoft Zero Trust for Copilot (oversharing);
NIST 800-53 AT-2.

> [!NOTE]
> **Setting confirmed Nov 19, 2026:** `Get-PnPTenant` returned `EnableAgentWorkerSharingDisclaimer = False` on a
> test tenant, so this check should fail there. The Maester run of this check is still pending. On Maester 3.0 RC,
> sign in with `Connect-PnPOnline` before any Maester command (see the README).

**Live run** Nov 19, 2026: **Failed** (Low) as expected, `EnableAgentWorkerSharingDisclaimer` = False. Validated live.

<a id="mp-aigov-1052"></a>

## MP.AIGOV.1052: Agents should not have active risk indicators in Microsoft Defender

Surfaces the risk indicators Microsoft Defender assigns to agents. Runs an advanced hunting query on the
`AgentsInfo` table (latest record per agent) and expands its `RiskIndicators` column. Each indicator is Defender's
own posture assessment, with a `title`, a `severity`, and `isActive`, `isExposure` and `isBlastRadius` flags.
Examples seen live: "Running on a Device with Vulnerabilities" (High), "Dormant agent" (Medium), "Published
Agent" (Low), and "Connection count" (a blast-radius indicator with no severity).

- **Fail (Medium):** an agent that isn't deleted, uninstalled or blocked has an active exposure indicator at or
  above `AIGOV.MinAgentRiskSeverity` (default `Medium`).
- **Not counted:** blast-radius indicators, indicators below the minimum (counted in a note), vendor agents
  from the Microsoft 365 agent catalog, and platforms in `AIGOV.ExcludedAgentPlatforms` (as in MP.AIGOV.1037).
- **Included:** local AI agents found on devices, since their indicators describe the device they run on.
- **Skip:** the `AgentsInfo` table isn't available, it has no active agent, or no agent has risk data.

Risk indicators need Microsoft 365 E7, or Microsoft Agent 365 (with Defender for Endpoint Plan 2 for local
agents). Without them the column is empty and the test skips.

Frameworks: OWASP ASI10 (rogue agents); MCSB v2 AI-6 (monitoring and detection); Five Eyes Careful Adoption of
Agentic AI (continuous monitoring); NIST 800-53 RA-5.

> [!NOTE]
> **Data shape confirmed Nov 19, 2026** from a live `AgentsInfo` sample: `RiskIndicators` is a property bag
> keyed by indicator ID. The subsequent Maester run is recorded below.

**Live run** Nov 19, 2026 (Maester 3.0.0-rc83): the first version errored because `title` is a KQL keyword
(`Indicator.title` must be written `Indicator['title']`). After the fix it **Failed** (Medium) as expected: 5 agents,
three local agents "Running on a Device with Vulnerabilities" (High) and two Copilot Studio agents "Dormant agent"
(Medium); one Low "Published Agent" indicator was counted in the note only. Validated live.

**Fixed Dec 10, 2026 (issue #79):** when the query returns no indicator, the check runs a second query that counts agents with any `RiskIndicators` value. It skips when no agent has risk data (column missing, or no Microsoft 365 E7 or Agent 365) instead of saying *Well done*, because no data isn't the same as no risk ([AI agent risk indicators](https://learn.microsoft.com/defender-xdr/security-for-ai/ai-agent-risk-indicators-recommendations)). It passes when Defender lists no agents at all.

**Fixed Dec 14, 2026 (issue #129):** listing no active agent now skips instead of passing.

<a id="mp-aigov-1053"></a>

## MP.AIGOV.1053: MCP servers on agents found by Microsoft Defender should use HTTPS, trusted hosts and approval

**Fixed Dec 14, 2026 (issue #129):** when no MCP server is returned, a second query checks that there is something to judge. The check skips when `AgentsInfo` has no agent record in 30 days or no `McpServers` column, and otherwise passes, reporting how many agents (and how many local) the table holds.

**Fixed Dec 14, 2026 (issue #74):** the allowlist is the `AIGOV.AllowedMcpHosts` setting and no longer trusts shared Azure hosting suffixes (see MP.AIGOV.1010). A server on a published agent (other than a local agent) with no `approvalModeKind` is counted; with no other finding the check skips as a partial check instead of passing.

Applies the pack's MCP rules to MCP servers that the Copilot agent catalog doesn't show. Runs an advanced hunting
query on the `AgentsInfo` table (latest record per agent) and expands its `McpServers` column. That covers MCP
servers added to Copilot Studio agents, and MCP servers configured in local agents such as GitHub Copilot CLI or
Claude Code that Microsoft Defender for Endpoint found on devices. MP.AIGOV.1008 and 1010 cover catalog packages.

An MCP server on an agent that isn't deleted, uninstalled or blocked fails (Medium) when:

- its endpoint uses plain HTTP;
- its endpoint host isn't on the allowlist (the `AIGOV.AllowedMcpHosts` setting, shared with MP.AIGOV.1010); or
- it's on a **published** agent and its `approvalModeKind` is `always_allow`, so the agent runs the server's
  tools without asking the user.

MCP servers with no endpoint, such as Copilot Studio servers reached through a Power Platform connector, are
only checked for approval. The report shows the scheme and host only, never the full URL.

Frameworks: OWASP ASI02 (tool misuse) and ASI04 (agentic supply chain); MCSB v2 AI-4 and AI-5 (least privilege
and human-in-the-loop); NIST 800-53 SC-8.

> [!NOTE]
> **Data shape confirmed Nov 19, 2026** from a live `AgentsInfo` sample: `McpServers` holds JSON strings with
> `name`, `type`, `endpoint`, and for Copilot Studio `approvalModeKind` and `authenticationUsed`. Only the value
> `always_allow` has been seen; what other values mean is unconfirmed. The subsequent Maester run is recorded below.

**Live run** Nov 19, 2026: **Passed**, 1 MCP server on an agent in use (a Copilot Studio draft with `always_allow`,
correctly not flagged because the agent isn't published). The fail branches are unit-tested only.

**Fixed Dec 14, 2026 (issue #69):** an endpoint without a URL scheme (other than stdio) used to show as `(none)` and pass. It now shows as `(no scheme)` and makes the check skip as a partial check when nothing else is found.

**Changed Dec 18, 2026 (issue #66):** the query now also expands the local MCP servers in `RawAgentInfo.localAgentMetadata.localMcps`, which [Discover local AI agents](https://learn.microsoft.com/defender-endpoint/discover-local-ai-agents) says are reported only in `AgentsInfo`. A local MCP server runs as a program on the device, started by a local agent, so it has a name, a transport type and a command but no endpoint. **Medium:** a local MCP server whose name or command matches no entry in the new `AIGOV.ApprovedLocalMcpServers` setting (default empty, wildcards allowed), so every local MCP server is listed until you approve it. The HTTPS, host and approval rules don't apply to local servers, and they don't count as endpoints without a scheme. The result shows only the program name of the command (for example `(local) npx`), never its arguments, which can hold paths or keys. The server name comes from the user's own configuration, so an approval by name isn't proof of what runs; approving by command (for example `*@modelcontextprotocol/server-filesystem*`) is stricter. Learn notes that on Linux, MCP server configuration discovery needs the Insiders-Slow update channel. Unit tested only; a live run should confirm the shape of `localMcps` (`name`, `transportType`, `commandName`, as in Learn's sample query).

<a id="mp-aigov-1054"></a>

## MP.AIGOV.1054: Microsoft Entra diagnostic settings should export the agent risk logs

Checks that Microsoft Entra keeps the agent risk logs. Reads the log categories Entra offers and the tenant's
Entra diagnostic settings from Azure Resource Manager (`/providers/microsoft.aadiam/diagnosticSettingsCategories`
and `/providers/microsoft.aadiam/diagnosticSettings`).

Microsoft Entra ID Protection writes agent risk to the `RiskyAgents` and `AgentRiskEvents` categories (the
`AADRiskyAgents` and `AADAgentRiskEvents` tables in Log Analytics). Entra keeps reports for a limited time
unless a diagnostic setting sends them to Log Analytics, a storage account, an event hub or a partner solution.
Maester core's CISA MS.AAD.4.1 check covers the categories CISA names, and these two aren't among them.

- **Fail (Medium):** a category in `AIGOV.RequiredAgentLogCategories` (default `RiskyAgents`, `AgentRiskEvents`)
  that the tenant offers isn't turned on in a diagnostic setting with a destination.
- **Not offered:** a category the tenant doesn't list is shown and doesn't fail.
- **Skip:** the settings can't be read (needs an Entra role such as Security Reader or Global Reader, through
  Maester's Azure connection), or the tenant offers none of the required categories.

**Fixed Dec 14, 2026 (issue #114):** when every required category is *Not offered*, the check now skips instead of passing.

Frameworks: MCSB v2 AI-6 (monitoring and detection); Five Eyes Careful Adoption of Agentic AI (logging); NIST
800-53 AU-6.

> [!NOTE]
> **Categories confirmed Nov 19, 2026:** a test tenant's `diagnosticSettingsCategories` listed `RiskyAgents` and
> `AgentRiskEvents`. There is no separate agent sign-in category. The subsequent Maester run is recorded below.

**Live run** Nov 19, 2026: **Failed** (Medium) on the test tenant: neither `RiskyAgents` nor `AgentRiskEvents` is
exported. The fail branch is validated live.

**Fixed Dec 14, 2026 (issue #69):** the diagnostic settings are now read with API version `2017-04-01`. The categories call still uses `2017-04-01-preview`. Neither call has been re-run against a live tenant.

<a id="mp-aigov-1055"></a>

## MP.AIGOV.1055: Local AI agents should ask before acting and run in a trusted process

**Fixed Dec 14, 2026 (issue #129):** with no local agent record in 30 days the check now skips instead of passing, because [local agent discovery](https://learn.microsoft.com/defender-endpoint/discover-local-ai-agents#prerequisites) that isn't set up looks the same. A tenant whose devices truly run no local AI agent also skips. It still passes when every recorded local agent is `Deleted` or `Uninstalled`.

**Fixed Dec 14, 2026 (issue #113):** when nothing is found but part of the data wasn't read or returned, the check now skips as a partial check instead of passing.

**Fixed Dec 14, 2026 (issue #80):** the query read the display name from `Name` only. The [table reference](https://learn.microsoft.com/defender-xdr/advanced-hunting-agentsinfo-table) calls it `AgentName`, while the [local agents article](https://learn.microsoft.com/defender-endpoint/discover-local-ai-agents) uses `Name`, so the query now reads whichever exists, as MP.AIGOV.1052 and 1053 do.

Finds local AI agents on devices that act on their own. Runs Microsoft's documented advanced hunting query on the
`AgentsInfo` table for `Platform == "LocalAgents"` (latest record per agent) and reads
`RawAgentInfo.localAgentMetadata`:

- `autoApprove` = `"true"`: the agent runs tools and reaches resources without a person confirming each step, so
  the account and device it runs on define what it can do unsupervised.
- `trustedProcess` = `"false"`: the process hosting the agent isn't trusted.

- **Fail (Medium):** an agent that isn't deleted or uninstalled has either value.
- **Not judged:** agents that report neither value (counted in a note).
- **Pass:** every recorded local agent removed, or none with either value.
- **Skip:** the `AgentsInfo` table isn't available, or it has no local agent record.

Local AI agent discovery needs Microsoft Defender for Endpoint Plan 2 on onboarded Windows or macOS devices
(commercial cloud only).

Frameworks: OWASP ASI02 (tool misuse) and ASI09 (human-agent trust); MCSB v2 AI-5 (human-in-the-loop); Five Eyes
Careful Adoption of Agentic AI (human oversight); NIST 800-53 CM-7.

> [!NOTE]
> The initial tenant sample didn't include `RawAgentInfo`; the later live pass is recorded below. The fail
> branch remains unit-tested only.

**Live run** Nov 19, 2026: **Passed**, 3 local AI agents, none auto-approving or in an untrusted process. The fail
branch is unit-tested only.

**Fixed Dec 14, 2026 (issue #69):** the query now tolerates a tenant where the `LifecycleStatus`, `RawAgentInfo` or `Version` column is missing.

<a id="mp-aigov-1056"></a>

## MP.AIGOV.1056: Foundry hosted agent egress rules should be enforced and deny by default

Checks the network egress rules of Microsoft Foundry hosted agents. Reads the accounts from Azure Resource Graph
(`Microsoft.CognitiveServices/accounts` of kind `OpenAI` or `AIServices`), then each account's RAI policies
(`{account}/raiPolicies`) from Azure Resource Manager with api-version `2026-09-01`. Egress rules are stored on the
RAI policy (guardrail) a hosted agent uses, in `properties.egressPolicy`; older api-versions such as `2026-07-01`
don't return them. A policy with egress rules fails (Medium) when:

- `mode` is `Audit`: requests that should be denied are logged but still go out;
- `defaultAction` is `Allow`: any host no rule names is reachable;
- an `Allow` or `Transform` rule, or a `Rewrite` rule that keeps the original host, has no `match.host`, or `*`: rules
  are evaluated in order and the first match wins, so that rule lets everything through before the default action is
  reached. A `Rewrite` rule that sends every request to one named host (an egress gateway) isn't counted; review that
  gateway's own rules.

**Fixed Dec 14, 2026 (issue #53):** only `Allow` rules on every host were counted. Learn says a request that should be
blocked goes through when an `Allow`, `Transform` or `Rewrite` rule matches first
([Troubleshoot egress](https://learn.microsoft.com/azure/foundry/agents/how-to/troubleshoot-hosted-agent-egress)).

Microsoft documents `Enforced` and `Deny` as the defaults when the values are omitted, and says a GET always returns
the effective values, so a missing value counts as the default. Policies without `egressPolicy` are counted in a note:
most RAI policies only filter model content. Accounts whose policies can't be read are named in a note; if none can
be read (no Reader role, or a region or cloud without api-version `2026-09-01`), the test skips. No policy with
egress rules is a pass. Skips when no account is visible.

**Fixed Dec 14, 2026 (issue #114):** when no account is visible, the check now skips instead of passing. Azure returns the same empty list when there are no accounts and when Maester has no role on the subscriptions.

What it can't see: hosted agents are a Foundry data-plane object (`Microsoft.CognitiveServices.Data/accounts/projects/agents`),
not an Azure Resource Manager resource, so a hosted agent that uses no RAI policy with egress rules isn't found. The
result points to the Azure Policy built-in *Microsoft Foundry hosted agents should enforce resolved RAI egress
restrictions* (`d279dbb1-e60e-4ca0-8c2f-cc7a0f46166b`, preview in six regions) for that. Transform rules' static header
values are write-only and never returned, so they aren't checked.

Data source facts are from Microsoft Learn: [Add guardrails to a hosted agent](https://learn.microsoft.com/azure/foundry/agents/how-to/add-hosted-agent-guardrails#network-egress-controls),
[Govern hosted agent egress with Azure Policy](https://learn.microsoft.com/azure/foundry/agents/how-to/govern-hosted-agent-egress-azure-policy)
and the [raiPolicies 2026-09-01 reference](https://learn.microsoft.com/azure/templates/microsoft.cognitiveservices/2026-09-01/accounts/raipolicies).
Network egress controls for hosted agents became generally available on Nov 17, 2026 (Azure update 571821); Transform
rules are still in preview.

Frameworks: MCSB v2 AI-4 (least privilege for agent functions: "allowing only predefined, approved endpoints"); OWASP
ASI02 (tool misuse and exploitation); NIST 800-53 SC-7 (boundary protection).

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data), and the RAI policy shape follows
> Microsoft's reference, not a live sample. Validate with a hosted agent whose guardrail has egress rules: run once in
> `Audit` (expect Fail), then `Enforced` with default `Deny` (expect Pass).

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

<a id="mp-aigov-1057"></a>

## MP.AIGOV.1057: Published Copilot Studio agents should require authentication

Checks Copilot Studio agents that have been published (`lastPublishedAt` is set) and whose `authentication` is `None`.
Reads the `PowerPlatformResources` table in Azure Resource Graph (type `microsoft.copilotstudio/agents`) because the
Power Platform inventory API returns 403 for service principals and managed identities. Microsoft 365 Copilot Agent
Builder agents with no authentication value are listed and not judged. No agents is a pass.

**Fixed Dec 14, 2026 (issue #115):** 1057, 1058, 1063 and 1065 used to count a published agent with no value in the
preview field they read as compliant. With no findings, such a run is now skipped as a partial check that names the
agents, and the pass text counts only what was judged. Agent Builder agents with no value are still not flagged in 1057
and 1063 (Microsoft's [schema](https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory) says some
fields are null for them); they're named. For 1058 and 1065 nothing documented says the field is empty for any agent
type, so no type is exempt. Which agents return null hasn't been seen in a live tenant.

Every test in 1057–1060 first reads the environments (`microsoft.powerplatform/environments`). A tenant always has
the default environment, so zero environments means the identity can't see the table and the test skips instead of
passing on an empty inventory. The inventory shows the published version, refreshes within about 20 minutes and leaves
out V1 (Power Virtual Agents) agents.

**Fixed Dec 14, 2026 (issue #128):** the pack's Resource Graph queries now keep `id` and order by it. Resource Graph
returns a skip token only when `id` is in the output, so more than 1,000 rows could be cut without notice
([paging](https://learn.microsoft.com/azure/governance/resource-graph/concepts/paging-results)). This applies to the
environment and agent queries, the AI account queries, `tools/Get-AgentRiskTier.ps1` and MP.AIGOV.1080. Not
reproduced in a tenant with more than 1,000 rows.

**US government clouds (1057–1065, 1067).** Microsoft's [sovereign cloud table](https://learn.microsoft.com/power-platform/admin/power-platform-inventory#sovereign-clouds)
says the inventory has no agents on the Microsoft Copilot or Copilot Chat harness and no Agent Builder agents in GCC,
GCC High or DoD, and no Standard harness agents in DoD. **Fixed Dec 14, 2026 (issue #116):** in those clouds a run with
no findings is skipped as a partial check that names what wasn't evaluated, and a failing result carries the same note.
The cloud comes from Maester's `Get-MtTenantContext`. Graph detects GCC High and DoD; it can't tell GCC from
Commercial, so a GCC tenant must set `"Environment": { "Cloud": "GCC" }` in its Maester config, or the check still
treats it as Commercial. 1066 reads environments and their settings, which the table lists in every government cloud, so
it isn't changed. Not run in a sovereign tenant.

Data source facts are from Microsoft Learn: [Copilot Studio agent inventory](https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory)
and [Power Platform inventory API](https://learn.microsoft.com/power-platform/admin/inventory-api).

**Permission (1057–1067).** Microsoft lists [Microsoft Entra roles for viewing the inventory](https://learn.microsoft.com/power-platform/admin/power-platform-inventory);
AI Reader (agents and environments only) and Global Reader are the read-only ones, and the tests declare those. The page
doesn't say separately what a Resource Graph query needs, and service principal access hasn't been tested.

**Maester core overlap.** Core's Copilot Studio tests read Dataverse for one environment and only unmanaged agents.
These tests read every environment in the inventory and only published agents, so both are worth running. MT.1114
relates to 1057, MT.1113 to 1058, MT.1118 to 1059 and MT.1122 to 1061; each section below says how they differ
(compared by reading the source of Maester 3.0.0, not by running them side by side).

**Compared with MT.1114:** core also flags agents that have authentication but sign-in set to "As Needed", and includes drafts. This test flags only authentication `None`.

> [!NOTE]
> **Validated live** Dec 1, 2026, signed in as a **user**, in a test tenant with 3 environments and 5 Copilot Studio agents
> (2 published, 3 drafts, all `Microsoft Entra` authentication). Pester 6.2.0: 27 of 27 unit tests pass. End-to-end run of
> the real functions through Maester 3.0.0's `Invoke-MtAzureResourceGraphRequest`: **1057, 1058 and 1059 passed** (2
> published agents checked); **1060 failed** for both published agents (one in the unmanaged Default environment, one in an
> unmanaged Developer environment), which matches the environment records. No Fail case was seen for 1057-1059 because no
> agent in the tenant has authentication None, tenant-wide sharing or a maker connection. Field shapes: `isManaged`,
> `entireTenant` and `isQuarantined` come back as 0 or 1, not true or false (PowerShell's `-eq $true` and `-eq $false`
> handle both); `lastPublishedAt` is an empty string for drafts; `channels` and `connectors` are arrays; the end-user
> `connectionProvider` value is `End user`.
> **Still open:** whether a **service principal** with Azure read access sees `PowerPlatformResources`. Validate by
> running `PowerPlatformResources | where type =~ 'microsoft.powerplatform/environments' | count` as the identity
> Maester uses; expect at least 1.

<a id="mp-aigov-1058"></a>

## MP.AIGOV.1058: Published Copilot Studio agents should not be shared with the entire tenant

Flags published agents whose `sharedWithViewers.entireTenant` is true. Microsoft notes the flag is set when a maker
shared the agent with the whole tenant, even if an admin didn't approve it. The field is preview in the schema.

**Fixed Dec 14, 2026 (issue #115):** an agent with no value is not judged; with no findings the run is a partial skip.

**Compared with MT.1113:** core flags an access control policy of `Any` or `Any multitenant`. This test reads a different field, `sharedWithViewers.entireTenant`. Whether the two agree for the same agent hasn't been checked.

> [!NOTE]
> Validated live together with MP.AIGOV.1057 (see its note). Same open question about service principals.

<a id="mp-aigov-1059"></a>

## MP.AIGOV.1059: Published Copilot Studio agents should not run connector operations on the maker's credentials

Flags published agents with an enabled connector operation on a maker connection (the maker set it at authoring time,
so every user acts with the maker's access): `connectionIdSharedByMaker` is set, or `connectionProvider` is anything
other than `User` or `End user`. A live tenant returns `End user` for the end-user case; Microsoft's
[reference](https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory#connector-properties) says `User`
and `Maker`, and the live maker value hasn't been seen. The result is a review list, not proof of a misconfiguration: a
shared service account can be intended. The per-operation fields are preview.

**Fixed Dec 14, 2026 (issue #90):** only the exact value `Maker` used to fail, and the 200-item limit was ignored. With
no findings, the run is now a partial skip when an enabled operation has neither value, or when fewer operations or
connectors are listed than `capabilitiesCounts` says are configured (the inventory shows a random 200 of more than 200).
How `capabilitiesCounts` compares with the list on an agent with connectors hasn't been checked in a live tenant.

**Compared with MT.1118:** the same finding from a different source. Core flags a connector tool with a `connectionReference` and no `mode: Invoker` in the agent's Dataverse data, drafts included.

> [!NOTE]
> Validated live together with MP.AIGOV.1057 (see its note). Same open question about service principals.

<a id="mp-aigov-1060"></a>

## MP.AIGOV.1060: Published Copilot Studio agents should run in managed environments, not the default environment

Joins each published agent's `environmentId` to its environment record and flags `environmentType` `Default` or
`isManaged` false. An environment with no `isManaged` value, or one that isn't in the inventory, can't be judged.

> [!NOTE]
> Validated live together with MP.AIGOV.1057 (see its note). Same open question about service principals.

**Fixed Dec 14, 2026 (issue #69):** an environment with a null or unread `isManaged`, or one that isn't in the inventory, is no longer passed or failed. It makes the check skip as a partial check when nothing else is found.

<a id="mp-aigov-1061"></a>

## MP.AIGOV.1061: Published Copilot Studio agents should have an active owner

**Changed Dec 18, 2026:** `Service` now lists Graph as well as Azure, because the check reads each owner from Microsoft Graph (`users/{id}`, and `directoryObjects/{id}` after a 404). Maester now skips it up front when Graph isn't connected. `Directory.Read.All` stays optional and undeclared: without it an owner that isn't a user counts as deleted, as before.

Looks up each distinct `ownerId` of published agents in Microsoft Graph (`users/{id}`, `accountEnabled`). Fails for an owner that is disabled, deleted (404) or missing from the inventory. Owners Graph can't be read for are listed for information; if none can be read the test skips. Needs `User.Read.All`. Microsoft documents a Power Platform API call to [reassign ownership of orphaned agents](https://learn.microsoft.com/microsoft-copilot-studio/admin-api-reassign-ownership-orphaned-agent).

**Compared with MT.1122:** the same finding. Core checks every owner UPN recorded in Dataverse and fails when none is active; this test checks the single `ownerId` in the inventory.

> [!NOTE]
> Validated live Dec 1, 2026: passed (2 agents, both owners active). The Fail branches are covered by unit tests only.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

**Fixed Dec 14, 2026 (issue #69):** on a 404 the owner ID is now also looked up in `directoryObjects`. An owner that is another kind of directory object is reported as unchecked instead of deleted. Not validated live.

<a id="mp-aigov-1062"></a>

## MP.AIGOV.1062: Published Copilot Studio agents should only use approved channels

Compares each published agent's `channels` (preview field, display names) with `AIGOV.ApprovedAgentChannels` (default: Teams, SharePoint, Microsoft 365 Copilot; wildcards allowed). The default list is my recommendation, not a Microsoft baseline. Channel names other than Teams, SharePoint and `Direct Line Channels` haven't been seen live, so an unexpected name needs a decision from you. An empty list skips.

**Fixed Dec 14, 2026:** a published agent with null or empty `channels` counted as approved. The [inventory documentation](https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory) doesn't say empty means no channel, so it now makes the check skip as a partial check when nothing else is found.

> [!NOTE]
> Validated live Dec 1, 2026: failed for one agent published to `Direct Line Channels`.

**Changed Dec 18, 2026 (issue #66):** no rule change. The [MCP client and A2A client channels](https://learn.microsoft.com/microsoft-copilot-studio/agents-experience/publication-channels-mcp-agent-to-agent) (preview, early release cycle environments only) expose an agent to outside apps. If the inventory's `channels` field lists them, they fail this check unless you add them to `AIGOV.ApprovedAgentChannels`; their inventory names haven't been seen live. The client apps that can call agents through them are in Microsoft Entra, not in the inventory, so `MP.AIGOV.1102` reviews those.

<a id="mp-aigov-1063"></a>

## MP.AIGOV.1063: Published Copilot Studio agents in Production should be deployed as managed solutions

Flags published agents in `Production` environments whose `isManaged` (preview) is false, following Microsoft's [ALM guidance](https://learn.microsoft.com/microsoft-copilot-studio/guidance/manage-checklist) of managed solutions in production. Agents outside Production aren't flagged.

**Fixed Dec 14, 2026 (issue #115):** Agent Builder agents with no value are named and not judged; any other Production
agent with no value makes a run with no findings a partial skip.

**Fixed Dec 14, 2026 (issue #130):** an agent whose environment (or environment type) isn't listed in the inventory used
to count as not in Production. Unless the agent is known to be managed (or is an Agent Builder agent with no value), a
run with no findings is now skipped as a partial check that names it.

> [!NOTE]
> Validated live Dec 1, 2026: passed, but the test tenant has no Production environment, so nothing was evaluated (0 agents). The Fail branch is covered by unit tests only.

<a id="mp-aigov-1064"></a>

## MP.AIGOV.1064: Environments that host published Copilot Studio agents should belong to an environment group

Flags environments with at least one published agent and an empty `environmentGroupId`. Environment groups apply rules (sharing limits, connector policies) to many environments at once. See [environment groups](https://learn.microsoft.com/power-platform/admin/environment-groups).

**Fixed Dec 14, 2026 (issue #130):** published agents in environments the inventory didn't list used to be dropped. A run
with no findings is now skipped as a partial check that names them; a failing run lists them in a note.

> [!NOTE]
> Validated live Dec 1, 2026: failed for the Default and one Developer environment (no groups in the tenant).

<a id="mp-aigov-1065"></a>

## MP.AIGOV.1065: Published Copilot Studio agents should not use public web search unless approved

Lists published agents with `isWebSearchEnabledForKnowledge` (preview) true whose agent ID isn't in `AIGOV.ApprovedWebSearchAgents`. The setting is empty by default, so every such agent is listed until you approve it. Entries are agent IDs (the inventory item ID, shown in the result), matched without regard to case; the environment isn't part of the match. Web search is sometimes intended, so this is Low severity.

**Fixed Dec 14, 2026 (issue #115):** an unapproved agent with no value is not judged; with no findings the run is a partial
skip.

> [!NOTE]
> Validated live Dec 1, 2026: failed for one agent (`TestEntraID`). The approval list was added Dec 4, 2026 and is covered by unit tests only.

<a id="mp-aigov-1066"></a>

## MP.AIGOV.1066: Copilot governance settings should match your baseline in every environment

Reads each environment's settings from the [Copilot Settings API](https://learn.microsoft.com/rest/api/power-platform/copilotgovernance/copilot-settings/list-copilot-settings) with the Azure sign-in and compares them with `AIGOV.CopilotSettingBaseline` (`settingName=value`). The default baseline (computer use off, cross-geography data movement off) is my recommendation, not a Microsoft default; change it to fit your policy. Environments that return 401, 403 or 404 are listed; if none can be read the test skips. A baseline name the API doesn't return is listed, not failed.

> [!NOTE]
> Validated live Dec 1, 2026 as a user: failed for 2 environments (4 settings, both `True`). **Permission:** a signed-in user's app needs the delegated permission `CopilotGovernance.Settings.Read` ([permission reference](https://learn.microsoft.com/power-platform/admin/programmability-permission-reference)). The Power Platform API uses delegated permissions only; a service principal is given a [Power Platform RBAC role](https://learn.microsoft.com/power-platform/admin/programmability-authentication-v2) instead. **Open:** which role is enough hasn't been tested.

**Fixed Dec 10, 2026 (issue #91):** when a baseline setting isn't returned by the API, or an environment can't be read, and nothing differs, the check now skips as a partial check. It used to say *All N baseline setting(s) match* even when nothing was compared. `invertValue` handling hasn't been changed; it needs a live response to confirm first.

<a id="mp-aigov-1067"></a>

## MP.AIGOV.1067: Published Copilot Studio agents should have an active Microsoft Entra agent identity

**Changed Dec 18, 2026:** `Service` now lists Graph as well as Azure, because the check reads each identity from Microsoft Graph (`servicePrincipals/{id}`). The `Permission` metadata now names `Application.Read.All | Directory.Read.All`, matching the skip message: [Get servicePrincipal](https://learn.microsoft.com/graph/api/serviceprincipal-get?view=graph-rest-1.0) lists `Application.Read.All` as least privileged and `Directory.Read.All` as a higher one.

Looks up each published agent's `entraAgentId` as a service principal in Microsoft Graph (`servicePrincipals/{id}`, `accountEnabled`). Fails when it is empty, deleted or disabled. In the test tenant `entraAgentId` resolved to an `agentIdentity` object. Needs `Application.Read.All` or `Directory.Read.All`. Broad Graph write permissions and blueprint secrets on agent identities are already covered by the existing agent identity checks (broad Graph write permissions, blueprint client secrets, credential expiry), so they are not repeated here.

**Fixed Dec 14, 2026 (issue #89):** every agent without `entraAgentId` used to be reported as *No identity*. The [inventory](https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory) says older agents might only have `entraAppId` and Agent Builder agents have no identity properties. The check now reads `entraAppId` and `createdIn`: an agent with only an app registration still fails, as *Legacy app registration - migrate* ([migration](https://learn.microsoft.com/microsoft-copilot-studio/govern-migrate-api-entra-agent-identity)), and Agent Builder agents aren't judged and are named in the result. When only Agent Builder agents are published, the check passes and says so. The `createdIn` value for Agent Builder is matched on the text *Agent Builder*; confirm it on a tenant that has one.

> [!NOTE]
> Validated live Dec 1, 2026: passed (2 agents, both identities active).

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

<a id="mp-aigov-1068"></a>

## MP.AIGOV.1068: Teams apps with a bot in the organization catalog should be reviewed

Reads `GET appCatalogs/teamsApps?$filter=distributionMethod eq 'organization'` with `appDefinitions` (and `bot`) expanded, and lists apps whose **published** definition contains a bot. It is a Low review list, not proof of a misconfiguration. Needs `AppCatalog.Read.All`. Microsoft's [List teamsApp](https://learn.microsoft.com/graph/api/appcatalogs-list-teamsapps) reference says the API is supported in user context and not in the admin view, yet lists `AppCatalog.Read.All` as the application permission. **Service principal behavior hasn't been tested**; a refused call skips the test. The API only returns apps that comply with the admin's app management policies, and it can take 24-48 hours for a newly published app to appear.

> [!NOTE]
> Validated live Dec 1, 2026 as a user: passed (3 organization apps, no bots). In that tenant `createdBy` and `lastModifiedDateTime` came back empty, so the owner columns may be blank. The Fail branch is covered by unit tests only.

**Fixed Dec 14, 2026 (issue #69):** the result now says that the check only covers the apps the signed-in identity can see.

<a id="mp-aigov-1069"></a>

## MP.AIGOV.1069: Teams apps in the organization catalog should not request application resource-specific permissions

Same catalog read. Fails for each app whose published definition lists a resource-specific permission (RSC) with `permissionType` `application` in `authorization.requiredPermissionSet.resourceSpecificPermissions`. See [resource-specific consent](https://learn.microsoft.com/microsoftteams/platform/graph-api/rsc/resource-specific-consent). Same service principal caveat as 1068.

> [!NOTE]
> Validated live Dec 1, 2026 as a user: passed (3 apps, no application permissions). The Fail branch is covered by unit tests only.

**Fixed Dec 14, 2026 (issue #69):** the result now says that the check only covers the apps the signed-in identity can see.

<a id="mp-aigov-1070"></a>

## MP.AIGOV.1070: AI administration roles and agent access should be governed by access reviews and access packages

> [!NOTE]
> **Findings validated live 2026-12-04** (one test tenant, delegated sign-in). Failed for 3 directory roles and 23 groups. The tenant had one active review, of access package assignments. One flagged group is granted by that access package (see Limits). The pass path hasn't been run live.

**Reads**

| What | Call | Version | Documentation |
|---|---|---|---|
| Review definitions (100 per page with `$top`/`$skip`) | `GET identityGovernance/accessReviews/definitions` | v1.0 | [List definitions](https://learn.microsoft.com/graph/api/accessreviewset-list-definitions?view=graph-rest-1.0) |
| `status`, `scope`, `instanceEnumerationScope` | same | v1.0 | [accessReviewScheduleDefinition](https://learn.microsoft.com/graph/api/resources/accessreviewscheduledefinition?view=graph-rest-1.0), [scope query formats](https://learn.microsoft.com/graph/accessreviews-scope-concept) |
| Active and eligible role assignments | `roleManagement/directory/roleAssignmentScheduleInstances`, `roleEligibilityScheduleInstances` (falls back to `roleAssignments` for active) | v1.0 | [List roleEligibilityScheduleInstances](https://learn.microsoft.com/graph/api/rbacapplication-list-roleeligibilityscheduleinstances?view=graph-rest-1.0) |
| Agent and tool assignment groups | package `allowedUsersAndGroups`, `acquireUsersAndGroups`, `sharedWithUsersAndGroups` | v1.0 | [copilotPackage](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage) (needs Microsoft Agent 365, global cloud) |
| Spending policy groups | `copilot/costManagement/spendingPolicies/{id}/.../assignedGroups` | **beta** | [List assigned groups](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/selectedgroupsspendingpolicy-list-assignedgroups) |
| Access package assignment policies, `allowedTargetScope`, `expiration` | `GET identityGovernance/entitlementManagement/assignmentPolicies?$expand=accessPackage` | v1.0 | [accessPackageAssignmentPolicy](https://learn.microsoft.com/graph/api/resources/accesspackageassignmentpolicy?view=graph-rest-1.0) |
| Whether any agent identity exists (one item, read only when no policy targets all agent identities) | `GET servicePrincipals/microsoft.graph.agentIdentity?$select=id&$top=1` | v1.0 | [List agentIdentity objects](https://learn.microsoft.com/graph/api/agentidentity-list?view=graph-rest-1.0) |
| License | Maester's `Get-MtLicenseInformation EntraID` | | [Access review licensing](https://learn.microsoft.com/entra/id-governance/access-reviews-overview#license-requirements) |

**Rules**

- Roles: AI Administrator, Agent ID Administrator, Agent ID Developer and Agent Registry Administrator. A role needs a review only when it has at least one active or eligible assignment.
- A role is covered when a counted review's query names `roleManagement` and the role's template ID. A group is covered when a query names `groups/{id}`.
- A review counts when its `status` is `Initializing`, `NotStarted`, `Starting`, `InProgress`, `Completing` or `AutoReviewing`. Reviews of guests only or inactive users only don't count.
- Only groups on agents and tools users can reach are checked. A deleted group is left to `MP.AIGOV.1021`.
- An access package assignment policy with `allowedTargetScope` `allDirectoryAgentIdentities` and `expiration.type` `noExpiration` is a finding.
- When the tenant has at least one agent identity, at least one policy must have `allowedTargetScope` `allDirectoryAgentIdentities`; if none does, `All agent identities` is a finding. Policies that do are listed in the result. With no agent identities, this rule isn't evaluated. A policy with `allDirectoryServicePrincipals` doesn't count (see Why).
- Fails (Medium) for each finding. Skips without Entra ID P2 or ID Governance, without permission to read reviews, or when nothing is found but a source couldn't be read (for example a 403 on assignment policies or agent identities).

**Why** (all-agents policy): the [Zero Trust Assessment AI pillar](https://learn.microsoft.com/security/zero-trust/assessment/ai-pillar) check for agent sponsor governance also verifies that at least one assignment policy targets all directory agent identities. Without such an access package, agent permissions are granted directly, with no expiry, approver or review. [Access packages for agent identities](https://learn.microsoft.com/entra/agent-id/agent-access-packages) sets this up with **Who can get access** > **All agents**, and says to also create an **All Service principals** policy only if agents use service principals rather than agent identities. So a service principal policy is a separate choice and doesn't satisfy this rule, which is only evaluated when agent identities exist. A result that has a finding also says how many all-service-principal policies were found.

**Permissions** (all needed): `AccessReview.Read.All`, `RoleManagement.Read.Directory`, `Organization.Read.All`, `CopilotPackages.Read.All`, `CopilotCostManagement-Policy.Read.All`, `CopilotCostManagement-Assignment.Read.All`, `Group.Read.All` (group names only), `EntitlementManagement.Read.All`, `AgentIdentity.Read.All`. With a delegated sign-in, role reviews are returned only to Security Reader, Identity Governance Administrator, Privileged Role Administrator or Security Administrator.

**Limits**

- It doesn't judge reviewers, recurrence, whether decisions are applied, or whether every kind of principal is in scope. A review of service principals only still counts.
- Whether a recurring series keeps an in-flight `status` between occurrences isn't confirmed. If it doesn't, the check reports a finding you can close by looking at the series.
- What the API returns to a signed-in user without a supported role (an error or a shorter list) isn't confirmed.
- Reviews created through PIM for Groups or access packages aren't matched. Seen live: a group granted by a reviewed access package was still flagged. That review doesn't cover members added to the group directly.
- Maester core has no test for access reviews of these roles or groups.
- The all-agents rule only asks that one such policy exists. It doesn't check that the policy's access package holds the resources agents use, that it requires approval, or that agents hold no direct grants.

**Licensing note:** Microsoft says access reviews need Entra ID Governance or Entra Suite, and some capabilities work with Entra ID P2.

**Added Dec 8, 2026 (not yet validated live):** also reports access package assignment policies for all agent identities that never expire. Needs `EntitlementManagement.Read.All`.

**Changed Dec 17, 2026 (issues #121, #66):** not yet validated live. When the tenant has agent identities, the check now fails if no access package assignment policy targets all agent identities, and lists the policies that do (issue #121). It reads one agent identity to tell, which needs `AgentIdentity.Read.All`. Agent ID Developer is added to the role list: the role creates agent identity blueprints and makes the creator an owner ([Agent ID Developer](https://learn.microsoft.com/entra/identity/role-based-access-control/permissions-reference#agent-id-developer), template ID `adb2368d-a9be-41b5-8667-d96778e081b0`) (issue #66, idea 10). The title changed from "AI administration roles and agent access groups should have an active access review". Existing rules are unchanged; tenants with agent identities and no such policy, or with an Agent ID Developer holder that no review covers, see a new finding.

<a id="mp-aigov-1071"></a>

## MP.AIGOV.1071: Blocked or disabled agents should not keep access

> [!NOTE]
> **Partly validated live 2026-12-04** (one test tenant). Failed Low for 2 blocked Microsoft-published packages still `allowedForAll`. The tenant had no disabled agent identities (of 12) or blueprint principals (of 9) and no agent users, so the Medium branch is covered by unit tests only. The run found that `users/microsoft.graph.agentUser` rejects `$select=appId` with 400; fixed the same day and rerun.

**Reads** (all `v1.0`)

| What | Call | Documentation |
|---|---|---|
| `isBlocked`, `availableTo`, `deployedTo` | `GET copilot/admin/catalog/packages` | [copilotPackage](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage) (needs Microsoft Agent 365, global cloud) |
| Agent identities and blueprint principals, `accountEnabled` | `servicePrincipals/microsoft.graph.agentIdentity`, `.../agentIdentityBlueprintPrincipal` | [Agent identity](https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-1.0) |
| Agent users | `users/microsoft.graph.agentUser` | [List agentUser objects](https://learn.microsoft.com/graph/api/agentuser-list?view=graph-rest-1.0) |
| Access of service principals | `servicePrincipals/{id}/appRoleAssignments`, `/oauth2PermissionGrants` | [List appRoleAssignments](https://learn.microsoft.com/graph/api/serviceprincipal-list-approleassignments?view=graph-rest-1.0) |
| App roles of agent users | `users/{id}/appRoleAssignments` | [List a user's appRoleAssignments](https://learn.microsoft.com/graph/api/user-list-approleassignments?view=graph-rest-1.0) |
| Delegated grants of agent users | `oauth2PermissionGrants?$filter=principalId eq '{id}'` (the per-user endpoint has no application permission) | [List oauth2PermissionGrants](https://learn.microsoft.com/graph/api/oauth2permissiongrant-list?view=graph-rest-1.0) |
| Blueprint credentials | `applications/microsoft.graph.agentIdentityBlueprint`, `applications/{id}/federatedIdentityCredentials` | [Agent identity blueprints](https://learn.microsoft.com/entra/agent-id/identity-platform/agent-blueprint) |

**Rules**

- **Low:** a package with `isBlocked` true that is still `allowedForSome`/`allowedForAll` or `acquiredForSome`/`acquiredForAll`. Blocking already stops use, which is why this is rated lower.
- **Medium:** an agent identity, blueprint principal or agent user with `accountEnabled` false that has any app role assignment or delegated permission grant (all consent types), or a disabled blueprint principal whose blueprint has an unexpired secret or certificate, or a federated credential.
- Skips when nothing can be read, or when nothing is found but a source couldn't be read.

**Permissions** (all needed): `CopilotPackages.Read.All`, `Application.Read.All`, `Directory.Read.All`, `User.Read.All`, `GroupMember.Read.All`, `AgentIdentity.Read.All`, `AgentIdentityBlueprintPrincipal.Read.All`, `AgentIdentityBlueprint.Read.All`.

**Limits**

- Inherited permissions of agent identities aren't read (broad Graph permissions, including inherited ones, are `MP.AIGOV.1022`).
- Group and directory role memberships are read: transitive for agent identities and agent users, direct (`memberOf`) for blueprint principals.
- Azure roles and SharePoint or Teams permissions aren't read. **Fixed Dec 14, 2026 (issue #67):** this list used to say memberships and directory roles weren't read either.
- Blocking can leave `availableTo` set: live, 2 of 6 blocked packages were still `allowedForAll`. Microsoft says an unblocked agent [returns to its previous availability and deployment state](https://learn.microsoft.com/microsoft-agent-365/admin/manage-agents#actions-for-agent-365-agents), so a Low row means "who gets it back if someone unblocks it", not current access.
- Whether blueprint credentials remain usable while the principal is disabled isn't claimed; they're reported as access left behind.
- Maester core's agent identity tests (`MT.1204`–`MT.1206`) check owners, sponsors and sign-in activity, not what a disabled object still holds.

**Added Dec 8, 2026 (not yet validated live):** also reports group and directory role memberships of disabled agent objects. Needs `GroupMember.Read.All`.

<a id="mp-aigov-1072"></a>

## MP.AIGOV.1072: Admin consent requests should be decided within the review limit

> [!NOTE]
> **Only the skip path run live, 2026-12-04**: the admin consent workflow was off and no request was pending. A direct `GET` of the same list also returned no requests. The fail path is covered by unit tests only.

**Reads** (all `v1.0`)

| What | Call | Documentation |
|---|---|---|
| Apps with a pending request, `pendingScopes` | `GET identityGovernance/appConsent/appConsentRequests?$filter=userConsentRequests/any (u:u/status eq 'InProgress')` | [List appConsentRequests](https://learn.microsoft.com/graph/api/appconsentapprovalroute-list-appconsentrequests?view=graph-rest-1.0) |
| `createdDateTime` of each waiting user request | `GET .../appConsentRequests/{id}/userConsentRequests?$filter=status eq 'InProgress'` | [List userConsentRequests](https://learn.microsoft.com/graph/api/appconsentrequest-list-userconsentrequests?view=graph-rest-1.0), [userConsentRequest](https://learn.microsoft.com/graph/api/resources/userconsentrequest?view=graph-rest-1.0) |
| Workflow on or off, expiry in days | `GET policies/adminConsentRequestPolicy` (`isEnabled`, `requestDurationInDays`) | [adminConsentRequestPolicy](https://learn.microsoft.com/graph/api/resources/adminconsentrequestpolicy?view=graph-rest-1.0) |

**Rules**

- **Low:** the oldest `InProgress` user request for an app is more than `AIGOV.MaxPendingRequestDays` days old (default 14, which is this pack's choice, not a Microsoft figure).
- Skips when requests can't be read; when nothing is overdue and the workflow is off with nothing pending; when nothing is overdue and requests expire at or before the limit; or when nothing is overdue but something couldn't be read.

**Permissions** (all needed): `ConsentRequest.Read.All`, `Policy.Read.All`. A signed-in user also needs a [supported role](https://learn.microsoft.com/graph/api/resources/consentrequests-overview?view=graph-rest-1.0) such as Global Reader.

**Limits**

- Covers consent requests for every app, not only agents.
- Requests that expired without a decision aren't reported.
- Agent package requests aren't dated. The `beta` Package API documents [`requestedDateTime`](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackagerequestinfo), not yet confirmed live. `MP.AIGOV.1002` looks at requests on blocked packages without their age.
- No Maester core test was found that ages consent requests; core tests check how the consent workflow is configured.

<a id="mp-aigov-1073"></a>

## MP.AIGOV.1073: Tenant-built agent packages should match the baseline you approved

> [!NOTE]
> **Only the skip path run live, 2026-12-04** (no baseline configured). The comparison is covered by unit tests only.

**Reads** (both `v1.0`)

| What | Call | Documentation |
|---|---|---|
| Packages that contain an agent | `GET copilot/admin/catalog/packages` | [List packages](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list) (an unfiltered call returns only titles with an agent) |
| Packages that contain MCP servers or skills | `GET copilot/admin/catalog/packages?$filter=elementTypes/any(e:e eq 'AgentConnectors' or e eq 'AgentSkills')` | Same page |
| `type`, `version`, `elementTypes`, `availableTo`, `deployedTo`, `isBlocked` | Fields of each package | [copilotPackage](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage) (needs Microsoft Agent 365, global cloud) |

**Rules**

- Compared: reachable (not blocked, not `allowedForNone`) agent and tool packages built in the tenant (`type` not Microsoft's or a vendor's).
- **Medium:** a package not in `AIGOV.AgentPackageBaseline`, or whose `version`, `elementTypes`, `availableTo` or `deployedTo` differs from it.
- With no baseline the test skips and prints the current values.
- Skips when the catalog can't be read, or when nothing differs but the tool packages couldn't be listed.

**Permissions:** `CopilotPackages.Read.All`.

**Limits**

- Microsoft's page says `version` is "Not updatable after creation". Whether it changes when a maker publishes an update hasn't been checked live, so don't rely on `version` alone to catch content changes.
- Instructions, knowledge sources, actions and the package file aren't compared. MCP tool definitions are `MP.AIGOV.1038`.
- Which users or groups are in `allowedForSome` isn't compared, so adding a group isn't detected.
- No Maester core test was found that compares agent packages with a baseline.

<a id="mp-aigov-1082"></a>

## MP.AIGOV.1082: Foundry ACS guardrails should check tool calls and tool results

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data), and the guardrail shape follows Microsoft's reference, not a live sample. Validate with an ACS-format guardrail: one that binds `input` and `output` only (expect Fail), then one that also binds `pre_tool_call` and `post_tool_call` (expect Pass).

**Reads**

| What | Call | Documentation |
|---|---|---|
| Foundry and Azure OpenAI accounts | Azure Resource Graph, `Microsoft.CognitiveServices/accounts` of kind `OpenAI` or `AIServices` | Same as `MP.AIGOV.1046`–`1048` |
| Guardrails (RAI policies) of each account | `GET {account}/raiPolicies`, api-version `2026-11-15-preview` | [accounts/raiPolicies 2026-11-15-preview](https://learn.microsoft.com/azure/templates/microsoft.cognitiveservices/2026-11-15-preview/accounts/raipolicies) |

**Rules**

- A guardrail is in ACS format when `properties.format` is `ACS`. Its manifest is `properties.acs`, and `intervention_points` holds one binding per point it checks.
- **Medium:** an ACS guardrail has no `pre_tool_call` binding (tool call arguments aren't checked), no `post_tool_call` binding (tool results aren't checked), or no manifest in the response.
- Guardrails with no format, or the older content-filter format, are counted in a note and not judged.
- Accounts whose policies can't be read are named in a note. When none can be read (no Reader role, or a region or cloud without api-version `2026-11-15-preview`), the test skips. No ACS guardrail is a pass. No visible AI account skips.

**Permissions:** Reader on the subscriptions (Azure).

**Limits**

- The binding is checked, not the Rego policy behind it. A binding that allows everything passes.
- Whether a hosted agent uses the guardrail isn't read: hosted agents aren't Azure Resource Manager resources (see `MP.AIGOV.1056`).
- Preview API: Microsoft says the stable `2026-11-01` version removes `format`, `acs`, `acsRegos` and `customExternalSafetyProviders`, so this test needs the preview version. If Microsoft changes the shape, the test can skip or misjudge.
- Content-filter guardrails with a tool-call source (`PreToolCall`, `PostToolCall`) aren't read until a live sample confirms their filter names.
- **Maester core overlap:** none. Searched Maester core main (commit `be5e35c`, Dec 9, 2026) on Dec 10, 2026 for guardrail, intervention point, `pre_tool_call`, Foundry and Cognitive Services terms. Core has no Foundry or guardrail tests. Open core PRs weren't checked.

Frameworks: MCSB v2 AI-2 (multi-layered content filtering); OWASP ASI01 (agent goal hijack, including injection through tool results) and ASI02; NIST 800-53 SI-10 (information input validation).

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

**Fixed Dec 14, 2026:** when no AI account is visible the check now skips instead of passing. Azure Resource Graph returns an empty list, not an error, to an identity without Reader.

<a id="mp-aigov-1083"></a>

## MP.AIGOV.1083: Subscriptions with Foundry ACS guardrails should assign an ACS baseline Azure Policy

**Fixed Dec 14, 2026 (issue #111):** when no ACS guardrail is found but some accounts couldn't be read, the check now skips as a partial check instead of passing.

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). Validate on a subscription with an ACS guardrail: with no assignment (expect Fail), then with either built-in policy assigned in `Audit` (expect Pass).

**Reads**

| What | Call | Documentation |
|---|---|---|
| Accounts with an ACS-format guardrail | Azure Resource Graph, then `GET {account}/raiPolicies`, api-version `2026-11-15-preview` | As `MP.AIGOV.1082` |
| Policy assignments of those subscriptions, including inherited ones | `GET /subscriptions/{id}/providers/Microsoft.Authorization/policyAssignments`, api-version `2023-04-01` | [Policy Assignments - List](https://learn.microsoft.com/rest/api/policy/policy-assignments/list) |
| Contents of an assigned initiative | `GET` its `policySetDefinitions` id, once per initiative | [Policy Set Definitions - Get](https://learn.microsoft.com/rest/api/policy/policy-set-definitions/get) |

**Rules**

- An account is covered when an assignment of one of these preview built-ins applies to all of it, at management group, subscription, resource group or account scope: [Preview]: Microsoft Foundry Guardrails should automatically enforce an ACS policy baseline (`9edf9b13-68ea-4cf8-8ac4-4e29ff113bdf`), or should satisfy an ACS policy baseline without automatic changes (`11f7e854-02de-41b2-a10e-0bad91fcea42`). Direct assignments and assignments through an initiative count.
- An assignment doesn't count when it is `DoNotEnforce`, has its effect set to `Disabled` (parameter or `overrides`), lists the account or a parent of it in `notScopes`, or applies only to something inside the account. An exclusion inside the account makes it not evaluated. `Audit` counts.
- **Fixed Dec 14, 2026 (issue #132):** `overrides` and `resourceSelectors` were ignored. An assignment narrowed by [resource selectors](https://learn.microsoft.com/azure/governance/policy/concepts/assignment-structure#resource-selectors) or a location [override](https://learn.microsoft.com/azure/governance/policy/concepts/assignment-structure#overrides) is now reported as not evaluated, so the check skips when nothing else covers.
- **Low:** an account with an ACS guardrail and no covering assignment.
- No ACS guardrail is a pass. No visible AI account skips. Skips when no RAI policy, or no subscription's assignments, can be read.

**Permissions:** Reader on the subscriptions (Azure). Reader includes reading policy assignments.

**Limits**

- Which baseline guardrail the assignment points at isn't read, and neither are policy exemptions or whether an initiative disables the policy through a parameter.
- Both definitions are preview and may not be offered in every region or cloud.
- Subscriptions without an ACS guardrail aren't checked, so this doesn't tell you to start using ACS.
- **Maester core overlap:** none. Searched Maester core main (commit `be5e35c`, Dec 9, 2026) on Dec 10, 2026 for Azure Policy and policy assignment terms. Core's Azure tests (`MT.1056`, `MT.1064`, `MT.1065`, `MT.1227`, `MT.1266`, `MT.1271`, `MT.1272`) don't read Azure Policy assignments. Open core PRs weren't checked.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note. This covers both unread RAI policies and unread policy assignments.

**Fixed Dec 14, 2026:** when no AI account is visible the check now skips instead of passing. Azure Resource Graph returns an empty list, not an error, to an identity without Reader.

<a id="mp-aigov-1084"></a>

## MP.AIGOV.1084: Subscriptions with Foundry accounts should assign an Azure Policy that limits agent kinds or tools

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). Validate on a subscription with a Foundry account: with no assignment (expect Fail), then with one of the three policies assigned in `Audit` (expect Pass).

**Reads**

| What | Call | Documentation |
|---|---|---|
| Foundry accounts (kind `AIServices`) | Azure Resource Graph, `Microsoft.CognitiveServices/accounts` | As `MP.AIGOV.1046`–`1048` |
| Policy assignments of those subscriptions, including inherited ones | `GET /subscriptions/{id}/providers/Microsoft.Authorization/policyAssignments`, api-version `2023-04-01` | [Policy Assignments - List](https://learn.microsoft.com/rest/api/policy/policy-assignments/list) |

**Rules**

- An account is covered when an enforced assignment of at least one of these preview built-ins applies to all of it, at management group, subscription, resource group or account scope: allowed agent kinds (`85455646-5d02-433e-a42d-265151140427`), denied agent kinds (`b6ca2367-8597-4a3f-ab19-48f58d6d9278`), or approved tools (`e7352ad2-6c86-4a07-9573-47f67b557ba8`). Direct assignments and assignments through an initiative count.
- The same exclusions as `MP.AIGOV.1083`: `DoNotEnforce`, a `Disabled` effect (parameter or override), `notScopes`, scope inside the account. `Audit` counts. A denied agent kinds assignment with an empty `deniedAgentKinds` doesn't count. Assignments limited by resource selectors or a location override are reported as not evaluated (issue #132, Dec 14, 2026).
- **Low:** a Foundry account with no covering assignment. Plain Azure OpenAI accounts don't have Foundry agents and aren't counted.
- Visible AI accounts but no Foundry account is a pass. No visible AI account skips. Skips when no subscription's assignments can be read.

**Fixed Dec 14, 2026 (issue #51):** coverage was judged per subscription, so an assignment at the account scope, which [Microsoft recommends for the tools policy](https://learn.microsoft.com/azure/foundry/control-plane/govern-tools#assign-an-azure-policy-for-tools), was reported as a finding. It's now judged per account (also in `MP.AIGOV.1083`), `notScopes` is honored at resource group and account level, and an empty denied agent kinds list no longer counts.

**Permissions:** Reader on the subscriptions (Azure).

**Limits**

- Which values are allowed or denied isn't judged. An empty allow list counts (nothing is allowed); an empty denied list on a direct assignment doesn't (Microsoft says it restricts nothing). Inside an initiative, parameter values aren't read.
- Hosted agent container images are checked by `MP.AIGOV.1104`, and egress by `MP.AIGOV.1056`.
- Policies are preview and may not be offered in every region or cloud. Policy exemptions aren't read.
- **Maester core overlap:** none. Searched Maester core main (commit `be5e35c`, Dec 9, 2026) on Dec 10, 2026, same terms as `MP.AIGOV.1083`. No core test reads Foundry agent kind or tool policies. Open core PRs weren't checked.

**Fixed Dec 10, 2026 (issue #78):** when part of the data couldn't be read and nothing was found in the rest, the check now skips as a partial check instead of passing with a note.

**Fixed Dec 14, 2026:** when no AI account is visible the check now skips instead of passing. Azure Resource Graph returns an empty list, not an error, to an identity without Reader.

**Changed Dec 18, 2026 (issue #66):** no rule change. The allowed container images built-in on the same Microsoft page is now checked by `MP.AIGOV.1104`. Project runtime tool controls (`toolControls`), which act when an agent runs rather than when it's saved, are checked by `MP.AIGOV.1103`.

<a id="mp-aigov-1085"></a>

## MP.AIGOV.1085: Agent identities that fail the lifecycle policy should not stay enabled

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). The properties were added to Microsoft Graph beta in November 2026. Validate on a tenant with an agent identity lifecycle policy and an identity that has missed attestation.

**Reads** (`beta`)

| What | Call | Documentation |
|---|---|---|
| Agent identities with `accountEnabled` and the lifecycle compliance properties (`$select` is required to return them) | `GET servicePrincipals/microsoft.graph.agentIdentity` | [List agentIdentity objects](https://learn.microsoft.com/graph/api/agentidentity-list?view=graph-rest-beta), [agentIdentity](https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-beta) |

**Rules**

- **Medium:** `lifecyclePolicyComplianceState` is `nonCompliant` and `accountEnabled` isn't `false`. The result shows the reason and when the state last changed.
- **Fixed Dec 14, 2026 (issue #67):** `lifecyclePolicyNonComplianceDisablementDateTime` is [when the identity was disabled](https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-beta), so it's empty for an identity that was never disabled. The column now appears only when a finding has a value.
- `warning` and `warningNotify` (inside the grace period), a non-compliant identity that is already disabled, and an identity that returned no state are counted in notes.
- No agent identity is a pass. Skips when no identity returns a state: the properties may not be available yet, or no lifecycle policy applies.
- Skips as not authorized on a 403.

**Permissions:** `AgentIdentity.Read.All`. A signed-in user who doesn't own the agents also needs the Agent ID Administrator role ([List agentIdentity objects](https://learn.microsoft.com/graph/api/agentidentity-list?view=graph-rest-beta)).

**Limits**

- Beta API, subject to change. The values listed in this pack come from Microsoft's documentation (`compliant`, `warning`, `warningNotify`, `nonCompliant`); other values are treated as not a finding.
- The lifecycle policy itself isn't read here. **Changed Dec 18, 2026 (issue #66):** [`MP.AIGOV.1098`](#mp-aigov-1098) now checks that an enabled agent identity lifecycle policy covers all agent identities with an enabled rule.
- Agent identity blueprint principals have the same properties and aren't read.
- Maester core's `MT.1204`–`MT.1206` and `MP.AIGOV.1036` check owners, sponsors and sign-in activity, not the lifecycle compliance state. Searched Maester core main (commit `be5e35c`, Dec 9, 2026) on Dec 10, 2026 for agent identity lifecycle, compliance and attest terms. No core test reads the lifecycle compliance state. Related: [`MT.1205`](https://maester.dev/docs/tests/MT.1205) and [`MT.1206`](https://maester.dev/docs/tests/MT.1206). Open core PRs weren't checked.

<a id="mp-aigov-1086"></a>

## MP.AIGOV.1086: There should be no active Microsoft Entra health alerts for Agent ID sign-in failures

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). An Agent ID alert only exists when failures actually spike, so a live fail branch needs a real spike. The pass branch needs a tenant that returned at least one health alert in the past 30 days.

**Fixed Dec 14, 2026 (issue #52):** the check used to pass when no alert at all came back, including in tenants that never get alerts. Microsoft [requires](https://learn.microsoft.com/entra/identity/monitoring-health/scenario-health-agent-id-autonomous-sign-ins#prerequisites) a non-trial Entra ID P1 or P2 license and at least 100 monthly active users to view alerts. The check can't read either, so it now skips unless at least one alert of any type was returned. A qualifying tenant with a quiet month skips too. The broken list-alerts link was also replaced.

**Reads** (`beta`)

| What | Call | Documentation |
|---|---|---|
| Health monitoring alerts from the past 30 days | `GET /beta/reports/healthMonitoring/alerts` with `Prefer: include-unknown-enum-members`, following `@odata.nextLink` | [alert resource type](https://learn.microsoft.com/graph/api/resources/healthmonitoring-alert?view=graph-rest-beta), [Agent ID autonomous sign-ins](https://learn.microsoft.com/entra/identity/monitoring-health/scenario-health-agent-id-autonomous-sign-ins) |

**Rules**

- **Medium:** an alert with `alertType` `agentIdAutonomousSignInFailure` or `agentIdInteractiveSignInFailure` and `state` `active`. The result lists the alert ID, type, created time and impacted counts.
- Resolved alerts are counted in a note. Other alert types are ignored.
- Skips as not authorized on a 403 or a license error, and with an error on any other failure.
- Skips when no health monitoring alert of any type was returned.

**Permissions:** `HealthMonitoringAlert.Read.All`, plus a supported Entra role such as Global Reader or Security Reader, and a Microsoft Entra ID P1 or P2 license.

**Limits**

- Without the `Prefer: include-unknown-enum-members` header Graph returns the Agent ID types as `unknownFutureValue`. This test sends it with `Invoke-MgGraphRequest`, not `Invoke-MtGraphRequest`, because the Maester command's header support wasn't confirmed.
- Health monitoring alerts are preview. `alertType` supports `$filter` (`eq`), but this test filters in the script so one call covers both Agent ID types.
- An alert says failures rose, not why or which agents. It also doesn't alert on a slow, steady rise.
- Adjacent to the "Entra diagnostic categories" gap: it doesn't tell you whether the agent logs are exported (`MP.AIGOV.1054` does).
- **Maester core overlap:** adjacent only. Searched Maester core main (commit `be5e35c`, Dec 9, 2026) on Dec 10, 2026 for health monitoring and Agent ID terms. No core test calls `reports/healthMonitoring`. [`MT.1284`](https://maester.dev/docs/tests/MT.1284) and [`MT.1285`](https://maester.dev/docs/tests/MT.1285) check risky agents in Entra ID Protection, and `MT.1181` checks for a Conditional Access policy that blocks high agent risk. Those are a different signal. Open core PRs weren't checked.

<a id="mp-aigov-1087"></a>

## MP.AIGOV.1087: Copilot agent packages should have an active owner

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). Microsoft's List packages examples don't show `owners`, so this check reads it from each package's detail call. A live run should confirm that the detail call returns `owners` (including an empty list for a package with no owner).

**Reads** (`v1.0`)

| What | Call | Documentation |
|---|---|---|
| Package catalog, agents and tools | `GET /copilot/admin/catalog/packages`, then the same call with `$filter=elementTypes/any(e:e eq 'AgentConnectors' or e eq 'AgentSkills')` (see [How the package catalog is listed](#catalog-listing)) | [List packages](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list) |
| Owners of each package in scope | `GET /copilot/admin/catalog/packages/{id}`, property `owners` (`resourceId`, `resourceType` user or group) | [Get Copilot package details](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackagedetail-get), [packageAccessEntity](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/packageaccessentity) |
| Each user owner, once | `GET /users/{id}?$select=id,accountEnabled` | [Get user](https://learn.microsoft.com/graph/api/user-get?view=graph-rest-1.0) |
| Each group owner, once | `GET /groups/{id}?$select=id` | [Get group](https://learn.microsoft.com/graph/api/group-get?view=graph-rest-1.0) |

**Scope:** tenant-built packages that users can reach: any `type` other than `firstParty`, `microsoft`, `thirdParty` or `external` (the shared rule in `Test-AIGovTenantPackage`). Packages from Microsoft or other vendors are left out. Blocked packages and packages allowed for no one are skipped, and the result says how many.

**Rules**

- An owner is active when it is a user that exists and whose `accountEnabled` isn't false, or a group that exists. A 404 counts as deleted.
- **Medium:** a `custom` or `shared` package with an empty `owners` list ("no owner listed").
- **Not judged:** a package of any other tenant-built type, such as `lob`, with an empty `owners` list. The result counts and names these. If no package in scope can be judged, the check skips.
- **Medium:** a package whose owners are all disabled or deleted.
- A package counts as unread when its detail call fails, when the detail doesn't return the `owners` property at all, or when an owner can't be read and no other owner is active. An owner with a `resourceType` other than user or group counts as unread.
- Skips as not authorized on a 403 from the catalog, with an error when no package can be read, and as a partial check when nothing is found but some packages or owners couldn't be read. It never passes on data it couldn't read.

**Permissions:** `CopilotPackages.Read.All`, `User.Read.All`, `GroupMember.Read.All`. Microsoft Learn says the package catalog requires a Microsoft Agent 365 license (see [Copilot package catalog license](#copilot-package-catalog-license)).

**Limits**

- One detail call per package in scope, so this test is marked long-running.
- A group owner counts as active if the group exists, even with no members.
- The admin center's **Agents without owners** view counts owners who were deleted. This check also counts owners who are disabled and not yet deleted.
- **Maester core overlap:** none. Searched Maester core main on GitHub on Dec 14, 2026 for `catalog/packages`, `copilot/admin/catalog`, `copilotPackage` and package owners. No core test reads the package catalog; the only hit was the Zero Trust Assessment pack's permission list. [`MT.1122`](https://maester.dev/docs/tests/MT.1122) checks orphaned owners of Copilot Studio agents in Dataverse, as does `MP.AIGOV.1061` in this pack. This check covers the package catalog, which also holds Agent Builder agents and MCP server and skill packages. Open core PRs couldn't be read.

**Changed Dec 18, 2026:** an empty `owners` list is a finding only on `custom` and `shared` packages. Microsoft's [copilotPackage](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage) page lists `microsoft`, `external`, `shared` and `custom` as `packageType` values and describes `owners` as the accountable users and groups, but doesn't document `lob`. On one test tenant (Dec 4, 2026) `owners` was filled on 3 of 3 `shared` packages and empty on 5 of 5 `lob` packages ([open items](pilot-and-open-questions.md#open-items-dec-4-2026)). Without this change, every reachable `lob` package would have been reported as having no owner. A `lob` package that lists owners who are all disabled or deleted still fails. Unit-tested only (`unit-tests/Test.MP.AIGOV.1087.Audit.Tests.ps1`).

<a id="mp-aigov-1088"></a>

## MP.AIGOV.1088: Microsoft 365 Copilot licenses should be in use

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). A live run should confirm that the beta report returns JSON through `Invoke-MtGraphRequest`, and that the `assignedLicenses/any` filter on users works with Maester's default `ConsistencyLevel: eventual` header.

**Reads**

| What | Call | Documentation |
|---|---|---|
| Copilot SKUs and assigned seats | `GET /v1.0/subscribedSkus` (`skuId`, `consumedUnits`, `servicePlans`) | [List subscribedSkus](https://learn.microsoft.com/graph/api/subscribedsku-list?view=graph-rest-1.0) |
| Last Copilot activity per licensed user | `GET /beta/copilot/reports/getMicrosoft365CopilotUsageUserDetail(period='D90')` (JSON; v1.0 returns CSV) | [getMicrosoft365CopilotUsageUserDetail](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/reports/copilotreportroot-getmicrosoft365copilotusageuserdetail) |
| Users who hold each Copilot SKU | `GET /v1.0/users?$filter=assignedLicenses/any(x:x/skuId eq {skuId})`, with `assignedLicenses`, `licenseAssignmentStates`, `assignedPlans` | [List users](https://learn.microsoft.com/graph/api/user-list?view=graph-rest-1.0) |

**Rules**

- A SKU is a Copilot license when it contains a plan in `AIGOV.CopilotServicePlanIds`, the same rule as `MP.AIGOV.1032`.
- **Medium:** a seat whose Last Activity Date is empty or older than `AIGOV.UnusedCopilotLicenseDays` (default 30) before the report refresh date.
- **Medium:** a seat whose Copilot plan is turned off, or whose assignment is in an error state. It still uses a license.
- A license whose Copilot plan was assigned less than `AIGOV.UnusedCopilotLicenseDays` ago is too new to judge. It's counted, not reported.
- Passes when no Copilot seats are assigned. Skips when the report returns no users while seats are assigned, when the report hasn't refreshed in 14 days, on a 403 (as not authorized), or when `subscribedSkus` can't be read.

**When names are hidden.** If the Microsoft 365 admin center conceals user names in reports, the report can't be matched to users. The check then counts unused rows from the report alone. It can't leave out new licenses or list names, and the result says so. It does the same when the licensed users can't be listed.

**Permissions:** `Reports.Read.All`, `User.Read.All`, `Organization.Read.All`. A signed-in user also needs a usage-report role such as Reports Reader or AI Administrator.

**Limits**

- The report only covers users with a Microsoft 365 Copilot license. Unlicensed Copilot Chat use isn't in it.
- Report data lags about two days. Activity is judged against the refresh date, not today.
- **FinOps mapping (this pack's own):** Usage optimization, and Licensing and SaaS.
- **Maester core overlap:** none. Searched Maester core main (commit `4d53e76`, Dec 16, 2026) for `copilot/reports`, `getMicrosoft365CopilotUsage`, `costManagement`, `spendingPolicies`, `allocationsV2`, `allocationsByEnvironment`, `billingPolicies`, `Microsoft.Consumption`, `MCSMessages` and `creditRequest`. Nothing matched. Core's Copilot Studio tests (`MT.1113`–`MT.1122`) and Purview Copilot tests (`MT.1172`–`MT.1176`) cover security, not cost. Open core PRs weren't checked.

<a id="mp-aigov-1089"></a>

## MP.AIGOV.1089: Copilot Studio environments should not draw Copilot Credits from the tenant pool without a cap

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). A live run should confirm the response shape of `licensing/allocationsByEnvironment` (a bare array or a `value` page; both are handled) and that an environment with no allocation configuration is absent from it.

**Reads**

| What | Call | Documentation |
|---|---|---|
| Environments and Copilot Studio agents | `PowerPlatformResources` in Azure Resource Graph, through `Get-AIGovCopilotStudioAgent` (same as `MP.AIGOV.1057`–`1067`) | [Power Platform inventory](https://learn.microsoft.com/power-platform/admin/power-platform-inventory) |
| Copilot Credit allocation and enforcement rules per environment | `GET https://api.powerplatform.com/licensing/allocationsByEnvironment?api-version=2024-10-01`, currency type `MCSMessages`, rule `TenantPool` | [List Allocations By Environment](https://learn.microsoft.com/rest/api/power-platform/licensing/allocations-by-environment/list-allocations-by-environment) |
| Spending policy types (to spot possible resource-based policies) | `GET /beta/copilot/costManagement/spendingPolicies` (`@odata.type`, `status`) | [List spendingPolicies](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/spendingpolicy-list) |

**Rules**

- In scope: environments that hold at least one Copilot Studio agent in the inventory.
- **Medium:** the `TenantPool` rule (Draw from the available capacity in my tenant) is on. A missing allocation, or a missing `TenantPool` rule, counts as on, because Microsoft turns the draw on by default for environments with no allocation configuration ([Manage Copilot Credits and capacity](https://learn.microsoft.com/power-platform/admin/manage-copilot-studio-copilot-credits-capacity#overage-management)).
- Environments in `AIGOV.ApprovedTenantPoolEnvironments` (ID or display name, wildcards allowed) are left out and counted.
- Environments in `AIGOV.M365ManagedSpendingEnvironments` (ID or display name, wildcards allowed) are left out and listed as managed in the Microsoft 365 admin center, with a reminder to confirm the policy has a monthly limit, a per-agent limit and alerts. When every environment with agents is in it, the check skips. The single value `*` (an All environments policy) makes the check skip without judging any environment.
- A spending policy whose `@odata.type` isn't one of the two documented identity-based types is named as a possible resource-based policy. Findings stay findings, with a note that such a policy might cover them. If the spending policy list can't be read, the result says that Power Platform settings don't apply to environments a resource-based policy covers.
- The `PayGo` rule is shown in the result but doesn't change it. Pay-as-you-go spending is checked by `MP.AIGOV.1090`.
- Skips when the inventory can't be seen, when the allocations return 401 or 403 (as not authorized), or on another error. In US government clouds a clean result skips as partial.

**Why (Microsoft docs):** "To contain prepaid consumption, allocate a defined amount and turn off **Draw from the available capacity in my tenant**" ([Govern Copilot Credit consumption](https://learn.microsoft.com/microsoft-copilot-studio/guidance/govern-credit-consumption)).

**Permissions:** the Power Platform administrator role for a signed-in user, or `Licensing.Allocations.Read` (Power Platform API) for an app registration, plus the Azure read access the inventory needs, and `CopilotCostManagement-Policy.Read.All` for the spending policy list (if it can't be read, the check carries on and says so).

**Changed Dec 18, 2026:** Microsoft 365 resource-based spending policies can now manage Copilot Studio spending, and for the environments they cover, Power Platform allocations no longer apply ([Manage Copilot Studio costs in the Microsoft 365 admin center](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-studio-costs#understand-what-happens-to-power-platform-controls)). Judging those environments by the tenant-pool draw gave false findings. The check now reads `AIGOV.M365ManagedSpendingEnvironments` and the spending policy list, as described in the rules above and in [Copilot Studio spending](how-spending-checks-work.md#copilot-studio-spending-resource-based-policies). `Service` now lists Graph as well as Azure, so Maester skips the check when Graph isn't connected. Unit tested only.

**Limits**

- Environments without agents can still spend credits on authoring. They aren't checked, to keep the result to environments in use.
- Per-agent monthly limits and **Stop usage** have no documented read API, so they stay a manual control.
- **Maester core overlap:** none (see the search under `MP.AIGOV.1088`).

<a id="mp-aigov-1090"></a>

## MP.AIGOV.1090: Pay-as-you-go Copilot billing should have an Azure budget with alerts

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). A live run should confirm that `billingInstrument` is returned by the spending policy list, and that the Power Platform billing policies call works with Maester's Azure sign-in.

**Reads**

| What | Call | Documentation |
|---|---|---|
| Pay-as-you-go Microsoft 365 Copilot spending policies | `GET /beta/copilot/costManagement/spendingPolicies` (`status`, `billingMethods`, `billingInstrument`) | [spendingPolicy](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicy), [costManagementBillingInstrument](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/costmanagementbillinginstrument) |
| Power Platform billing policies | `GET https://api.powerplatform.com/licensing/billingPolicies?api-version=2024-10-01`, following `@odata.nextLink` | [List Billing Policies](https://learn.microsoft.com/rest/api/power-platform/licensing/billing-policy/list-billing-policies) |
| Environments linked to each enabled Power Platform billing policy, only when `AIGOV.M365ManagedSpendingEnvironments` is set and isn't `*` | `GET https://api.powerplatform.com/licensing/billingPolicies/{id}/environments?api-version=2024-10-01`; names through the Power Platform inventory in Azure Resource Graph when it can be read | [List Billing Policy Environments](https://learn.microsoft.com/rest/api/power-platform/licensing/billing-policy-environment/list-billing-policy-environments) |
| Budgets at the resource group and the subscription | `GET {scope}/providers/Microsoft.Consumption/budgets?api-version=2023-05-01`, following `nextLink` | [Budgets - List](https://learn.microsoft.com/rest/api/consumption/budgets/list) |

**Rules**

- A billing target is the subscription and resource group of an enabled spending policy whose `billingMethods` include `payAsYouGo`, or of an enabled Power Platform billing policy. Targets are deduplicated.
- A target is covered by a budget at its resource group, or by a subscription budget with no `filter` (a filter might leave the resource group out).
- **Medium:** no budget covers the target.
- **Medium:** budgets cover it, but none has an enabled notification with at least one email address, action group or role.
- A pay-as-you-go spending policy with no billing target, a source that can't be read, or budgets that can't be read are listed. A clean result then skips as partial. Skips as not authorized when neither source can be read.
- A Power Platform billing policy whose linked environments are all in `AIGOV.M365ManagedSpendingEnvironments` isn't judged and is listed: linked billing plans don't apply to environments a Microsoft 365 resource-based policy covers. With `*`, Power Platform billing policies aren't read. When that leaves nothing judged on the Power Platform side, a clean result skips (Custom) instead of passing.
- A spending policy of a type the Graph API doesn't document is judged like any other when it returns `status` and `billingMethods`, and listed as not judged otherwise. It's also named as a possible resource-based policy next to Power Platform findings. If the spending policy list can't be read, the result says that Power Platform billing policies don't apply to environments such a policy covers.

**Why (Microsoft docs):** "Use Azure Cost Management to create budgets and alerts for the Power Platform account resource associated with the billing plan" ([Manage costs for agents powered by the Microsoft Copilot harness](https://learn.microsoft.com/power-platform/admin/manage-usage-microsoft-copilot-harness#manage-pay-as-you-go-costs)). Budgets alert but don't stop spending.

**Permissions:** `CopilotCostManagement-Policy.Read.All`; the Power Platform administrator role or `Licensing.BillingPolicies.Read`; Reader or Cost Management Reader on the billing subscriptions.

**Changed Dec 18, 2026:** a Power Platform billing policy linked only to environments that a Microsoft 365 resource-based spending policy manages no longer bills Copilot Studio there ([Manage Copilot Studio costs in the Microsoft 365 admin center](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-studio-costs#understand-what-happens-to-power-platform-controls)), so asking for a budget on it gave false findings. The check now reads `AIGOV.M365ManagedSpendingEnvironments` and the environments linked to each billing policy, and handles spending policies of undocumented types, as described above and in [Copilot Studio spending](how-spending-checks-work.md#copilot-studio-spending-resource-based-policies). It may still bill other Power Platform meters in those environments; that isn't judged. Unit tested only.

**Limits**

- Budgets in `Microsoft.CostManagement` scopes above the subscription (billing account, management group) aren't read.
- The amount of a budget isn't judged, only that one exists and alerts someone.
- Matching environment names in `AIGOV.M365ManagedSpendingEnvironments` reads the Power Platform inventory with the same Azure access as `MP.AIGOV.1089`. It's optional and not declared: without it, only environment IDs match and the result says so.
- **Maester core overlap:** none (see the search under `MP.AIGOV.1088`).

<a id="mp-aigov-1091"></a>

## MP.AIGOV.1091: Copilot retention should not depend on a legacy 'Teams chats and Copilot interactions' policy

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). A live run should confirm how
> `Get-AppRetentionCompliancePolicy` returns `Applications` (one string or one value per app), and which properties a
> legacy 'Teams chats and Copilot interactions' policy returns through `Get-RetentionCompliancePolicy` without
> `-DistributionDetail` (`TeamsChatLocation`, `MicrosoftCopilotLocation`, `Workload`, `Applications`).

Added Dec 17, 2026 (issue #134).

**Reads**

| What | Call | Documentation |
|---|---|---|
| App retention policies (newer locations, including **Microsoft Copilot experiences**) | `Get-MtExo -Request AppRetentionCompliancePolicy` (`Get-AppRetentionCompliancePolicy`): `Name`, `Enabled`, `Applications` | [Retention cmdlets for newer locations](https://learn.microsoft.com/purview/retention-cmdlets#retention-cmdlets-for-newer-locations), [New-AppRetentionCompliancePolicy `-Applications`](https://learn.microsoft.com/powershell/module/exchangepowershell/new-appretentioncompliancepolicy) |
| Legacy retention policies (older locations, including **Teams chats and Copilot interactions**), only when no app policy passes | `Get-MtExo -Request RetentionCompliancePolicy` (`Get-RetentionCompliancePolicy`): `Name`, `Enabled`, `TeamsChatLocation`, `MicrosoftCopilotLocation`, `Workload`, `Applications` | [Retention cmdlets for older locations](https://learn.microsoft.com/purview/retention-cmdlets#retention-cmdlets-for-older-locations) |

**Rules**

| Result | When |
|---|---|
| Pass | An enabled app retention policy has `M365Copilot` in `Applications` (for example `User:M365Copilot`). The legacy policies aren't read. |
| Fail (Medium) | No enabled app policy does, and an enabled legacy policy covers Copilot: it has a `TeamsChatLocation`, a `MicrosoftCopilotLocation` or a `Workload` that names Copilot, and its `Applications` don't include `TeamsChatUserInteractions`. The result lists the legacy policies, names any app policy for Copilot that is turned off, and says the change starts Jan 15, 2027. |
| Skip (custom) | Neither surface has an enabled policy that covers Copilot. `MT.1176` reports that finding. |
| Skip (custom) | `Get-AppRetentionCompliancePolicy` isn't recognized while `Get-RetentionCompliancePolicy` is, so the module or session doesn't offer the newer cmdlet. |
| Skip (not connected) | `Get-RetentionCompliancePolicy` isn't recognized: Security & Compliance isn't connected. |
| Skip (not authorized / error) | Either read is denied (403, forbidden, access denied, not authorized) or fails. |

The test never passes on the legacy result, and never fails without reading the app policies.

**Why (Microsoft docs):** beginning Jan 15, 2027, Microsoft Purview treats 'Teams chats and Copilot interactions'
policies as **Teams-only policies**. Microsoft 365 Copilot interactions "will no longer be retained or deleted" through
them, and that includes interactions already retained. A Get command on these policies still shows them covering Teams
and Copilot (`MicrosoftTeams`, not `TeamsChatUserInteractions`), so the cmdlet output doesn't reveal the change
([Separate an existing 'Teams chats and Copilot interactions' policy](https://learn.microsoft.com/purview/create-retention-policies)).
The fix Learn gives is a new policy for the **Microsoft Copilot experiences** location, or adding `User:M365Copilot` to
an existing app retention policy. Learn's `-Applications` reference says the Copilot experiences values must be set
together, `User:M365Copilot` among them, so the test looks for `M365Copilot` only.

`MT.1176` passes when either surface targets Copilot, so a tenant whose only Copilot policy is the legacy one still
passes it after Jan 15, 2027. This check covers that gap. `MP.AIGOV.1044` is about audit log retention, not content.

**Permissions:** View-Only Retention Management (Purview role), the read-only role Learn names for retention policies
([Permissions for retention policies](https://learn.microsoft.com/purview/get-started-with-data-lifecycle-management#permissions-for-retention-policies-and-retention-labels)).
Not tested as least privilege in a live tenant.

**License:** Learn lists Microsoft 365 E3 or E5 with Microsoft 365 Copilot (or E3 with Microsoft Purview Suite or E5
Information Protection and Governance, plus Microsoft 365 Copilot) for retention policies that apply to Copilot
interactions
([Purview service description](https://learn.microsoft.com/office365/servicedescriptions/microsoft-365-service-descriptions/microsoft-365-tenantlevel-services-licensing-guidance/microsoft-purview-service-description#microsoft-purview-data-lifecycle--records-management)).
Creating a policy for **Microsoft Copilot experiences** also needs pay-as-you-go billing set up, with no charge for
Microsoft 365 Copilot interactions
([Licensing and billing requirements](https://learn.microsoft.com/purview/get-started-with-data-lifecycle-management#licensing-and-billing-requirements)).

**Limits**

- Learn says `Get-RetentionCompliancePolicy` shows accurate `*Location` values only with `-DistributionDetail`, which
  `Get-MtExo` doesn't pass. If `TeamsChatLocation` comes back empty, a legacy-only tenant skips (pointing to `MT.1176`)
  instead of failing. It doesn't pass.
- Who the app policy applies to (all users, some users, adaptive scopes) and its retention rule
  (`Get-AppRetentionComplianceRule`) aren't read. A policy with no rule, or for some users only, passes.
- Other Copilot experiences (Security Copilot, Copilot Studio, Copilot in Fabric), Enterprise AI apps and Other AI
  apps aren't judged.
- **Maester core overlap:** `MT.1176` (any Copilot retention policy on either surface). Read in Maester core main,
  Dec 17, 2026. Both read through `Get-MtExo`, which caches, so the policies are read once per run.

<a id="mp-aigov-1094"></a>

## MP.AIGOV.1094: Spending policies should be a small set of named tiers that keep agent services separate

Reads, rules, skip behavior and limits are in
[how the spending policy practice checks work](how-spending-checks-work.md#mp-aigov-1094). The check has no fixed
severity: a result takes its highest finding, Medium (an agent or developer service shares a policy with other
services) or Low (too many policies, unclear or off-convention names, old pilots). See
[Shared rules used by several checks](#shared-rules-used-by-several-checks).

**Permissions:** `CopilotCostManagement-Policy.Read.All`.

**Changed Dec 18, 2026:** policies of a type the Graph API doesn't document (possibly Copilot Studio resource-based policies) are judged by every rule whose property they return; a missing name, creation date or service list is listed as not judged instead of failing or making the check partial. See [Copilot Studio spending](how-spending-checks-work.md#copilot-studio-spending-resource-based-policies).

<a id="mp-aigov-1095"></a>

## MP.AIGOV.1095: Spending policies should be in use, with limits sized to actual use

Reads, rules, skip behavior and limits are in
[how the spending policy practice checks work](how-spending-checks-work.md#mp-aigov-1095). Findings are Low: a policy
whose groups used no Copilot Credits in the window, or whose limit is far above its groups' use. A policy with a group
that has no row in the usage report is unknown, not idle, and isn't judged (issue #167).

**Permissions:** `CopilotCostManagement-Policy.Read.All`, `CopilotCostManagement-Assignment.Read.All`, `CopilotCostManagement-UserData.Read.All`.

**Changed Dec 18, 2026:** enabled policies of a type the Graph API doesn't document (possibly Copilot Studio resource-based policies) aren't judged and are listed; when they're the only enabled policies, the check skips as partial. See [Copilot Studio spending](how-spending-checks-work.md#copilot-studio-spending-resource-based-policies).

<a id="mp-aigov-1096"></a>

## MP.AIGOV.1096: Enabled CIMD-backed agent identities should be on your approved client list

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). Client ID Metadata Document (CIMD) support in Microsoft Entra ID is in public preview and the properties are Microsoft Graph beta only. A live run should confirm that the filter works with app-only access, and the shape of a 400 in a tenant or cloud without CIMD support. Proposed in issue #123 as `MP.AIGOV.1090`; that ID went to the Azure budget check, so this check is `1096`.

**Reads** (`beta`)

| What | Call | Documentation |
|---|---|---|
| Agent identities backed by a CIMD, with `id`, `displayName`, `accountEnabled`, `clientIdMetadataDocumentUrl` and `createdDateTime` | `GET /beta/servicePrincipals/microsoft.graph.agentIdentity?$filter=hasClientIdMetadataDocument eq true&$count=true&$select=...` with `ConsistencyLevel: eventual`, following `@odata.nextLink` | [Manage CIMD clients](https://learn.microsoft.com/entra/agent-id/manage-client-id-metadata-document-clients#list-via-microsoft-graph), [List agentIdentity objects](https://learn.microsoft.com/graph/api/agentidentity-list?view=graph-rest-beta), [agentIdentity](https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-beta) |

Learn says this filter needs `$count=true` and the `ConsistencyLevel: eventual` header. The check sends the header with `Invoke-MgGraphRequest`, as `MP.AIGOV.1086` does for its `Prefer` header, because the Maester command's header support wasn't confirmed.

**Rules**

- An identity is enabled when `accountEnabled` isn't `false`.
- **Medium:** an enabled CIMD-backed agent identity whose `clientIdMetadataDocumentUrl` isn't in `AIGOV.ApprovedCimdClientUrls`. The result lists the name, URL, creation date and object ID. The URL is the public address of the client's metadata document, so it is shown (escaped like other tenant text).
- `AIGOV.ApprovedCimdClientUrls` (default empty) holds exact canonical URLs. Before comparing, the check trims spaces and a trailing slash from both sides and ignores case. Wildcards aren't supported. Copy each URL from the result or the admin center: Entra stores the canonical form, and URLs that differ only by an explicit port are different clients.
- Disabled CIMD-backed identities are listed for information only. They don't fail the check or stop it from passing.
- Pass: no enabled CIMD-backed agent identity, or every enabled one is on the list.
- Skips (`Custom`) when the list is empty and enabled CIMD-backed identities exist. The reason lists them, because the check can't judge them without a list.
- Skips as not authorized on a 403. Skips with an error and a reason when Graph rejects the query with a 400 or says it's unsupported (for example, the filter isn't available in the tenant or cloud yet), and with the error on any other failure.
- Reads at most 500 pages (100 identities each). If more remain, findings are still reported, and a clean result skips as a partial check.

**Why (Microsoft docs):** under the default consent policy, users can sign in to any CIMD client and create an agent identity in the tenant ([Manage CIMD clients](https://learn.microsoft.com/entra/agent-id/manage-client-id-metadata-document-clients#understand-the-default-posture)). Microsoft warns that "anyone can publish a CIMD document" and that unrestricted consent exposes the tenant to consent phishing. CIMD clients can't be publisher verified, and Entra has no tenant-managed allowlist or blocklist for CIMD URLs ([Client ID Metadata Documents](https://learn.microsoft.com/entra/agent-id/client-id-metadata-documents#governance-considerations)). This check is that list, kept in your Maester config. NIST 800-53 AC-2 is mapped because an agent identity is an account, and AC-2 expects account creation to be approved.

**Permissions:** `AgentIdentity.Read.All`, the least privileged permission on [List agentIdentity objects](https://learn.microsoft.com/graph/api/agentidentity-list?view=graph-rest-beta). A signed-in user who doesn't own the agents also needs a role such as Agent ID Administrator. `Application.Read.All` is declared too, like the other agent identity checks: Learn doesn't list it for this call, but no app-only live run has shown it can be dropped (see [Permissions for Agent ID reads](#agent-id-permissions)).

**Limits**

- Beta API and preview feature, subject to change.
- The check doesn't read the tenant consent posture (strict, default or open). Blocking user consent to unverified apps stops new CIMD clients, but doesn't remove existing identities or grants. Measuring the posture is a separate control.
- The check doesn't read what an approved client was granted, who uses it, or whether the metadata document changed. The client owner controls the document and can change it.
- Agent identities created from a blueprint aren't CIMD-backed and aren't read here. `MP.AIGOV.1041` judges blueprints from other organizations by publisher; CIMD identities have no blueprint principal and can't be publisher verified, so `1041` doesn't cover them.
- **Maester core overlap:** none found. A search of Maester core for `hasClientIdMetadataDocument` and `clientIdMetadataDocument` was reported in issue #123 (Dec 10, 2026) with no match; it wasn't repeated for this change.

## Information-only reports

| Field | Source | Status |
| --- | --- | --- |
| `availableTo`, `deployedTo`, `isBlocked`, `agentIdentityId`, `elementDetails` | [copilotPackageDetail](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackagedetail) | v1.0 |
| `activeUsers`, `lastUsedDateTime`, `totalSessions`, `totalRunTimeInHours`, `exceptionRate` | same page | v1.0 |
| MCP tool `destructiveHint`, `openWorldHint` | `elementDetails` definitions, as `MP.AIGOV.1011` reads them (seen live) | v1.0 |
| `orchestration`, `entraAgentId` | [Agent inventory](https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory) | Generally available; the article carries a preview notice |
| `powerPlatformConnectors` operations, `isWebSearchEnabledForKnowledge` | same page | Preview |
| `localAgentMetadata.autoApprove`, `trustedProcess` | [Discover local AI agents](https://learn.microsoft.com/defender-endpoint/discover-local-ai-agents), as `MP.AIGOV.1055` reads them | Preview |
| Spending policy `status` and type | [spendingPolicy](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicy) | Beta |

The tier rule is this pack's own, written in the script help. It is not a Microsoft rating.

Live, Dec 4, 2026 (one test tenant, read-only):

- Risk tiers: 4 tenant-built agents, all available to everyone; 2 High, 2 Medium. 2 joined to the inventory.
- Generative orchestration alone gives Medium, not High (changed after the first run).
- No joined agent had connectors, so connector and maker-credential signals are unit-tested only.
- Local agents: 4, none auto-approving or in an untrusted process.
- Usage: 4 rows, all details read; 2 agents used. 21 enabled group spending policies, no all-users policy.

<a id="catalog-listing"></a>

## How the package catalog is listed

An unfiltered `GET copilot/admin/catalog/packages` returns only titles that contain an agent ([List packages](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list)). On a test tenant (2026-12-04), 481 packages came back only from `?$filter=elementTypes/any(e:e eq 'AgentConnectors' or e eq 'AgentSkills')`, including MCP servers published by the organization.

Since pack 0.20.0, `MP.AIGOV.1002`, `1007`, `1008`, `1010`, `1011`, `1012`, `1016`, `1020`, `1021`, `1038`, `1039`, `1070` and `1071` make both calls. `1087` (added in 0.24.0) does too. Expect findings these checks didn't report before, and a new baseline entry for each tool `MP.AIGOV.1038` now sees. Validation notes dated before 2026-12-04 in the sections above were made with the unfiltered list only.

Live comparison, 2026-12-04, one test tenant (before → after the second call):

| Check | Before | After | What was added |
|---|---|---|---|
| `1007` findings | 4 | 7 | Custom or external packages |
| `1010` findings | 1 | 17 | 16 Microsoft-published packages that point to vendor hosts |
| `1012` findings | 30 | 71 | 40 Microsoft-published skills and 1 published by the organization |
| `1016` findings | 1 | 22 | 20 Microsoft-published and 1 organization package; 19 of the 22 rows are `ConnectionVault` |
| `1021` findings | 7 | 8 | One group problem |
| `1039` rows | 1 | 187 | 186 Microsoft-published tools with no behavior annotations |
| `1070` findings | 25 | 26 | One group |
| `1008`, `1011`, `1020` | pass | pass | More packages checked |

`1071` found the 2 blocked packages only with the second call. The full pack (69 checks) took 17 minutes 40 seconds.

Fixed Dec 14, 2026 (issue #69): `MP.AIGOV.1003` and `1006` now make both calls too.

<a id="mp-aigov-1074"></a>

## MP.AIGOV.1074: Agent identity blueprint owners should be protected like privileged accounts

Owners of a blueprint or blueprint principal can create and change its agent identities without holding an
Agent ID role, so their accounts should be protected like administrator accounts. Reads the owners of every
agent identity blueprint and blueprint principal (v1.0), then each owner's accountEnabled and userType, and
reports/authenticationMethods/userRegistrationDetails/{id} for the registered methods.

A user owner fails when the account is disabled, is a guest, or has no phishing-resistant method registered
(FIDO2 security key, passkey, Windows Hello for Business or macOS Secure Enclave key). This is registration,
not enforcement: it doesn't show that Conditional Access requires the method. Certificate-based
authentication isn't read from this report, so an owner who uses only a certificate is reported.
Owners that aren't users (for example service principals) are listed for review but don't fail the test.

Permissions: `Application.Read.All`, `AgentIdentityBlueprint.Read.All`, `AgentIdentityBlueprintPrincipal.Read.All`, `User.Read.All`, `AuditLog.Read.All`.

> [!NOTE]
> Run live Dec 8, 2026 by calling the test directly (not through Invoke-Maester). Pass with 1 user owner. The fail branch has unit tests only.

<a id="mp-aigov-1075"></a>

## MP.AIGOV.1075: Agent identity blueprint federated credentials should match approved workloads

A federated identity credential lets an outside token (issuer and subject) sign in as the blueprint, and so as
its agents. Reads every agent identity blueprint and its federatedIdentityCredentials (v1.0).

A credential fails when "issuer|subject" doesn't match an entry in AIGOV.ApprovedBlueprintFederatedCredentials
(wildcards allowed), or when an audience doesn't start with api://AzureADTokenExchange. A credential with no
subject (one that uses a claims matching expression) is compared as "issuer|".

With no approved list the test skips and prints the current values so you can review them and paste the ones
you approve.

Permissions: `Application.Read.All`, `AgentIdentityBlueprint.Read.All`.

> [!NOTE]
> Run live Dec 8, 2026 by calling the test directly (not through Invoke-Maester). With no list it skipped and listed 2 credentials; a wildcard list passed; a non-matching list failed (High, 2 rows).

<a id="mp-aigov-1076"></a>

## MP.AIGOV.1076: Agent identities sharing one blueprint credential should stay under your limit

The blueprint holds the credentials for all of its agent identities, so it is the boundary that one stolen
credential reaches. Counts agent identities by agentIdentityBlueprintId (v1.0) and fails each blueprint with
more than MaxIdentitiesPerBlueprint (AIGOV.MaxAgentIdentitiesPerBlueprint, default 10). The default is this
pack's, not a Microsoft limit.

The test can't tell whether agents that share a blueprint handle data of different sensitivity. Review that
by hand.

Permissions: `Application.Read.All`, `AgentIdentity.Read.All`, `AgentIdentityBlueprint.Read.All`.

> [!NOTE]
> Run live Dec 8, 2026 by calling the test directly (not through Invoke-Maester). Pass with 12 identities and the default limit of 10. The fail branch has unit tests only.

<a id="mp-aigov-1077"></a>

## MP.AIGOV.1077: Agent identity blueprints should not list high-impact inheritable scopes

Reads each blueprint's inheritablePermissions (v1.0). For entries that list scopes (kind enumerated), a scope
fails when Test-AIGovHighImpactScope treats it as high impact and it doesn't match an entry in
AIGOV.ApprovedInheritableScopes.

**Fixed Dec 14, 2026 (issue #119):** delegated `User.ReadWrite` is no longer treated as high impact. It lets an app read and update only the [signed-in user's own profile](https://learn.microsoft.com/graph/permissions-reference#userreadwrite). `User.ReadWrite.All` still is.

Entries that inherit every scope (kind allAllowed) are MT.1211 and aren't reported here. A scope is only
inherited when it is also granted to the blueprint principal; this test reports the configuration.

Permissions: `Application.Read.All`, `AgentIdentityBlueprint.Read.All`.

> [!NOTE]
> Run live Dec 8, 2026 by calling the test directly (not through Invoke-Maester). Pass across 6 blueprints, but none listed inheritable permissions, so scope matching has unit tests only.

<a id="mp-aigov-1078"></a>

## MP.AIGOV.1078: Grants on agent identity blueprint principals should be approved

A grant on a blueprint principal can be inherited by its agent identities, so review it as a grant to all of
them. Reads appRoleAssignments and oauth2PermissionGrants of every agent identity blueprint principal (v1.0),
for every resource API, and names app roles from the resource service principal.

A grant fails when `blueprint app ID|resource app ID|permission` doesn't match an entry in
AIGOV.ApprovedBlueprintPrincipalGrants (wildcards allowed, for example
`*|00000003-0000-0000-c000-000000000000|User.Read` for Microsoft Graph). With no approved list the test skips and
prints the current grants.

**Fixed Dec 14, 2026 (issue #96):** approvals were matched on the resource display name, which isn't unique. They now bind to the resource `appId`. Old `resource name` entries still work, but the result warns and lists each grant approved that way, so replace them.

MP.AIGOV.1022 reports broad Microsoft Graph permissions; this test covers every grant on every API.

Permissions: `Application.Read.All`, `AgentIdentityBlueprintPrincipal.Read.All`, `Directory.Read.All`.

> [!NOTE]
> Run live Dec 8, 2026 by calling the test directly (not through Invoke-Maester). With no list it skipped and listed 9 grants; a wildcard list passed; a non-matching list failed (High, 9 rows).

<a id="mp-aigov-1079"></a>

## MP.AIGOV.1079: Agent identities should only be members of approved groups

Reads each agent identity's transitiveMemberOf (v1.0), so nested groups count. Membership of a role-assignable
group always fails (High). Any other group fails (Medium) unless its object ID or display name matches an
entry in AIGOV.ApprovedAgentGroups; use object IDs.

**Fixed Dec 14, 2026 (issue #96):** a group approved only by display name still passes, but the result now warns and lists it, and an approved object ID no longer matches a group that carries that ID as its name.

With no approved list, role-assignable groups still fail; if there are only other memberships, the test skips
and lists them. Directory roles are left to MT.1209, and agent users to MT.1210.

Permissions: `Application.Read.All`, `AgentIdentity.Read.All`, `GroupMember.Read.All`.

> [!NOTE]
> Run live Dec 8, 2026 by calling the test directly (not through Invoke-Maester). Pass across 12 identities, none of them in a group, so group findings have unit tests only.

<a id="mp-aigov-1080"></a>

## MP.AIGOV.1080: Agent identities should not hold broad Azure roles at subscription or management group scope

Looks for Owner, Contributor, User Access Administrator and Role Based Access Control Administrator held by an
agent identity or agent user:

- Subscription scope: Azure Resource Graph (authorizationresources), for the subscriptions Maester can read.
- Management group and root scope: Azure Resource Manager role assignments of each management group
  Maester can read.

Needs Reader at the scopes to check. Only direct assignments are matched: a role held through a group isn't
found (see MP.AIGOV.1079 for memberships). Eligible (PIM) assignments that aren't active aren't read, and
custom roles aren't evaluated. If management groups can't be read, a run with no findings is skipped.

**Fixed Dec 14, 2026 (issue #128):** the role assignment query now keeps `id` and orders by it, so more than 1,000
assignments are paged instead of cut.

Permissions: `Application.Read.All`, `AgentIdentity.Read.All`, `User.Read.All`. Azure Reader at the scopes to check.

> [!NOTE]
> Run live Dec 8, 2026 by calling the test directly (not through Invoke-Maester). The Resource Graph query ran with no findings; listing management groups returned 403, so the check skipped as designed. Findings and management group reads have unit tests only.

<a id="mp-aigov-1081"></a>

## MP.AIGOV.1081: Agent users should exist only where a user account is needed

An agent user is a second account that can hold licenses, a mailbox and group memberships. Create one only when
the agent needs a user object. Reads users/microsoft.graph.agentUser (v1.0).

An agent user fails when neither its object ID nor its userPrincipalName matches an entry in
AIGOV.ApprovedAgentUsers (wildcards allowed). With no approved list the test skips and lists the agent users.
An agent user with no parent agent identity is MT.1201.

Permissions: `User.Read.All`.

> [!NOTE]
> Run live Dec 8, 2026 by calling the test directly (not through Invoke-Maester). The tenant had no agent users, so findings have unit tests only.

<a id="mp-aigov-1097"></a>

## MP.AIGOV.1097: Enabled agent identities should carry a custom security attribute

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). Validate on a tenant with an attribute set assigned to some agent identities, once with the Attribute Assignment Reader role and once without it, to confirm the empty-attribute behavior described below. Added Dec 17, 2026 (issue #120). The issue proposed the ID `MP.AIGOV.1087`, which was taken by the agent package owner check before this was built.

**Why:** the Zero Trust Assessment check [Custom security attributes for agent identities are present](https://learn.microsoft.com/security/zero-trust/assessment/ai-pillar) calls custom security attributes the primary way for Conditional Access to tell agent identities apart at scale. Without them, a policy can target only all agent identities, single agents by object ID, or blueprints, so a new or rogue agent identity gets the same controls as a vetted one. Microsoft's [policy for autonomous agents](https://learn.microsoft.com/entra/identity/conditional-access/policy-autonomous-agents#allow-only-specific-agents-to-access-resources) uses an attribute such as `AgentApprovalStatus` to block every agent that isn't approved.

**Reads** (`v1.0`, as the other agent identity list checks)

| What | Call | Documentation |
|---|---|---|
| Agent identities with `accountEnabled` and `customSecurityAttributes` (`$select` is required to return the attributes) | `GET servicePrincipals/microsoft.graph.agentIdentity` | [List agentIdentity objects](https://learn.microsoft.com/graph/api/agentidentity-list?view=graph-rest-1.0), [agentIdentity](https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-1.0) |

`customSecurityAttributes` holds one entry per attribute set, and each set holds its attributes and `@odata.type` annotations ([examples](https://learn.microsoft.com/graph/custom-security-attributes-examples)). An identity counts as classified when a set holds at least one attribute.

**Setting:** `AIGOV.AgentAttributeSet` (default empty). Empty counts an attribute in any set. Set it to one attribute set name (for example `AgentAttributes`) to count only that set; the name is matched without regard to case. The default is empty because many tenants have no attribute taxonomy yet, and any classification already gives Conditional Access something to filter on.

**Rules**

- **Low:** an enabled agent identity (`accountEnabled` isn't `false`) with no counted attribute. The result lists the first 50, sorted by name, and gives the total. With `AIGOV.AgentAttributeSet` set, it also shows the other sets each listed identity has.
- **Pass:** every enabled agent identity has a counted attribute. The result lists the attribute sets in use and how many identities carry each, to help you choose a value for the setting.
- **Skip (Custom), no agent identity returns a counted attribute.** Microsoft Learn's example for a user says `customSecurityAttributes` comes back `null` both when nothing is assigned and when the caller doesn't have access ([List custom security attribute assignments](https://learn.microsoft.com/graph/custom-security-attributes-examples)). Service principals, and so agent identities, use the same property. So a tenant with no classification and a run without the role look the same. The test needs at least one agent identity, enabled or disabled, with a counted attribute before it fails any. With the setting configured, the reason names the sets it did see, which also catches a misspelled set name.
- **Skip (Custom):** no agent identities, or none enabled.
- **Skip (NotAuthorized):** a 403 on the list call. The reason names `AgentIdentity.Read.All`, `CustomSecAttributeAssignment.Read.All` and the Attribute Assignment Reader role. Other errors skip with an error.
- The check makes one list call (Maester follows the next links), so the read succeeds or fails as a whole. There is no partial state to report.

**Permissions:** `Application.Read.All`, `AgentIdentity.Read.All` (see [Permissions for Agent ID reads](#agent-id-permissions)) and `CustomSecAttributeAssignment.Read.All`. In a delegated run the signed-in user also needs the Attribute Assignment Reader or Attribute Assignment Administrator role ([examples](https://learn.microsoft.com/graph/custom-security-attributes-examples), [Get servicePrincipal](https://learn.microsoft.com/graph/api/serviceprincipal-get?view=graph-rest-1.0#permissions-for-specific-scenarios)). By default, Global Administrator and other admin roles [can't read custom security attributes](https://learn.microsoft.com/entra/identity/role-based-access-control/permissions-reference#attribute-assignment-reader). For app-only use, Learn lists the application permission alone. Custom security attributes [need no extra license](https://learn.microsoft.com/entra/fundamentals/custom-security-attributes-overview#license-requirements).

**Limits**

- The attribute roles can be [assigned at attribute set scope](https://learn.microsoft.com/entra/fundamentals/custom-security-attributes-manage). An attribute in a set the reading account can't read looks the same as no attribute, so an identity tagged only in such a set is reported. Assign the reader role at tenant scope, or set `AIGOV.AgentAttributeSet` to a set the account can read.
- Attributes on an agent identity blueprint or blueprint principal aren't read. Microsoft's guidance lets you assign attributes to an agent or a blueprint; an agent identity whose classification is only on its blueprint is reported.
- The test doesn't judge attribute values (for example whether an agent is `New` or approved), and doesn't read whether a Conditional Access policy uses the attributes. `MP.AIGOV.1017` reads Conditional Access coverage of agent identities.
- Agent users (`agentUser`) can carry attributes too and aren't read.
- **Maester core overlap:** issue #120 searched Maester core for `customSecurityAttributes` with agent terms on Dec 10, 2026 and found no match. Not searched again for this change.

<a id="mp-aigov-1098"></a>

## MP.AIGOV.1098: An enabled agent identity lifecycle policy should cover all agent identities

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). Agent ID lifecycle policies are preview. Validate on a tenant where the default inactivity policy is turned off, then on, and with a custom policy scoped to selected agents.

Added Dec 18, 2026 (issue #66). [`MP.AIGOV.1085`](#mp-aigov-1085) reads each agent identity's compliance result. This check reads the policies that produce it: whether one exists, is enabled, covers all agent identities and has an enabled rule. Microsoft's [lifecycle policy guidance](https://learn.microsoft.com/entra/id-governance/agent-lifecycle-policies) says identities without lifecycle controls can persist beyond their usefulness and keep access with no clear accountability.

**Reads** (`v1.0`)

| What | Call | Documentation |
|---|---|---|
| Lifecycle policies, kept when `@odata.type` is `#microsoft.graph.identityGovernance.agentIdentityLifecyclePolicy` (guest policies come from the same list and are ignored). The list doesn't support `$select`, so whole policies are read | `GET identityGovernance/lifecycleWorkflows/lifecyclePolicies` | [List lifecyclePolicies](https://learn.microsoft.com/graph/api/identitygovernance-lifecycleworkflowscontainer-list-lifecyclepolicies?view=graph-rest-1.0), [lifecyclePolicy](https://learn.microsoft.com/graph/api/resources/identitygovernance-lifecyclepolicy?view=graph-rest-1.0), [agentIdentityLifecyclePolicy](https://learn.microsoft.com/graph/api/resources/identitygovernance-agentidentitylifecyclepolicy?view=graph-rest-1.0) |

**Rules**

A policy counts when `isEnabled` is `true`, its `scope` covers all agent identities, and at least one of its `rules` has `isEnabled` `true` ([lifecyclePolicyRule](https://learn.microsoft.com/graph/api/resources/identitygovernance-lifecyclepolicyrule?view=graph-rest-1.0): each enabled rule is evaluated).

| `scope` (`@odata.type`) | Read as |
|---|---|
| `null` (as in Microsoft's [Get example](https://learn.microsoft.com/graph/api/identitygovernance-lifecyclepolicy-get?view=graph-rest-1.0)) | All agent identities |
| `allExcludingSpecificObjectsSubjectSet`, `allExcludingGroupsSubjectSet`, `allExcludingAgentBuilderPlatformsSubjectSet` | All agent identities, with exclusions (shown in the result) |
| `selectedObjectsSubjectSet`, `selectedAgentBuilderPlatformsSubjectSet` | Only the selected identities or builder platforms |
| Any other type | Undocumented; not judged |

The subject set types are listed in [subjectSet](https://learn.microsoft.com/graph/api/resources/subjectset?view=graph-rest-1.0).

- **Pass:** at least one enabled policy covers all agent identities and has an enabled rule. The result lists every agent identity lifecycle policy with its source, scope, enabled rule count and enforcement action.
- **High:** no agent identity lifecycle policy exists, or none is enabled. Microsoft provides a [default inactivity policy](https://learn.microsoft.com/entra/id-governance/agent-default-inactivity-policy) to all tenants with no license required, but it has to be turned on.
- **Medium:** enabled policies exist, but each covers only selected identities or platforms, or has no enabled rule.
- **Skip (partial):** no enabled policy passes, and an enabled policy couldn't be judged: it covers all agent identities but its `rules` weren't returned, or its scope type isn't documented.
- **Skip (partial):** no policy is typed as an agent identity lifecycle policy, but some returned no `@odata.type`, so they couldn't be told apart from guest policies.
- The default policy (`policySource` `systemDefault`) counts as having one enabled rule when no rules come back, because Microsoft fixes its inactivity behavior (notify at 60 days, disable at 90, delete at 455).
- Skips as not authorized on a 403, and with an error on any other failure.

**Permissions:** `LifecyclePolicies-AgentId.Read.All` (least privileged for both delegated and application access). Agent identity and guest policy permissions aren't interchangeable.

**Limits**

- Preview. The list API is available in the global service only, not in US Government or China clouds; there it skips with an error.
- `rules` is a relationship. Microsoft's List and Get examples return it inline, but that isn't promised. When it's missing for a custom policy, the check skips rather than passes.
- Learn doesn't say what a `null` scope means. The check reads it as all agent identities, matching the "All Agent IDs" option of the default policy. Confirm on a live tenant.
- Excluded identities, groups and platforms are named only by type. `inScopeObjects`, `excludedObjects` and `excludedGroups` are relationships and aren't read.
- Policy priority, notification recipients, grace periods and the enforcement action aren't judged. Which policy wins for an identity in several scopes isn't computed.
- **Maester core overlap:** none. Searched Maester core main on GitHub on Dec 18, 2026 for `lifecyclePolicies`. No core test reads lifecycle policies. [`MT.1206`](https://maester.dev/docs/tests/MT.1206) checks agent identity sign-in activity and [`MT.1286`](https://maester.dev/docs/tests/MT.1286) checks sponsors' managers; neither reads the policy.

**Changed Dec 18, 2026 (live run):** on a test tenant the list left out each policy's `rules` and `policySource`, while a GET of one policy returned both (the default policy came back `systemDefault`, disabled, with one enabled inactivity rule). The check now reads a policy on its own when either is missing, and judges the listed copy as before if that read fails. Without this, an enabled policy whose rules the list leaves out could only give a partial result.

<a id="mp-aigov-1099"></a>

## MP.AIGOV.1099: Conditional Access should cover agent user accounts

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). Agent user targeting in Conditional Access is preview. Validate on a tenant with at least one agent user, first with no agent user policy, then with a report-only and an enabled **All agent users** policy, and record which JSON shape Graph returns for it.

Added Dec 18, 2026 (issue #66). An agent user account is the agent's own user identity, used for a mailbox, chat or team work. Microsoft says [policies that target all users don't include agent user accounts](https://learn.microsoft.com/entra/identity/conditional-access/policy-agent-user), and a policy that targets an agent identity doesn't apply to the agent's user account. [`MP.AIGOV.1017`](#mp-aigov-1017) checks agent identities only. Without a policy that targets agent users, nothing in Conditional Access can block a risky agent user or require a compliant device.

**Reads**

| What | Call | Documentation |
|---|---|---|
| Agent users (`id`, `displayName`, `userPrincipalName`, `accountEnabled`) | `GET /v1.0/users/microsoft.graph.agentUser` | [List agentUser objects](https://learn.microsoft.com/graph/api/agentuser-list?view=graph-rest-1.0) |
| Conditional Access policies (`id`, `displayName`, `state`, `conditions`) | `GET /beta/identity/conditionalAccess/policies` | [conditionalAccessUsers (beta)](https://learn.microsoft.com/graph/api/resources/conditionalaccessusers?view=graph-rest-beta) |

**Rules**

- A policy targets **all agent users** when `conditions.users.includeUsers` contains `AllAgentIdUsers`, the value in Microsoft's "Block agent's user account authentication" example in [Disable agent identities](https://learn.microsoft.com/entra/agent-id/disable-agent-identities). It also counts `conditions.agents.includeAgentUsers` containing `All` or `AllAgentIdUsers`: Maester core's `MT.1036` and `MT.1005` read that shape, but Learn doesn't document it. Accepting it avoids a false finding if Graph returns it.
- An agent user's object ID in either include list targets that agent user. An ID in `conditions.users.excludeUsers` or `conditions.agents.excludeAgentUsers` excludes it.
- An enabled agent user (`accountEnabled` not `false`) is covered when a policy with `state` `enabled` targets it and doesn't exclude it. Report-only and disabled policies don't count, and are named in a note.
- **Pass:** no agent users, every agent user is disabled, or every enabled agent user is covered. Enabled agent user policies whose target resources aren't All resources are named in a note.
- **High:** no enabled policy covers any enabled agent user. The result lists the agent users.
- **Medium:** some enabled agent users are covered and others aren't. The result lists the ones that aren't.
- Skips as not authorized on a 403 from either read, and with an error on any other failure.

**Permissions:** `Policy.Read.All` and `User.Read.All`. `User.ReadBasic.All` is the least privileged scope for listing agent users, but the pack already requests `User.Read.All`, which also returns `accountEnabled`.

**Limits**

- Target resources, conditions (agent risk, execution environment, device platforms) and grant controls aren't judged. A policy that blocks only high-risk agent users on one app still counts as coverage.
- Agent users selected by a custom security attribute filter aren't evaluated, because Learn doesn't document how that filter appears in the policy. Such an agent user is reported as uncovered unless another policy covers it.
- Agent users in `users.includeUsers` look like any user ID. The check recognises them by matching the IDs from the agent user list.
- **Not built from issue #66:** a check for a policy that blocks high-risk agents. Maester core's [`MT.1181`](https://maester.dev/docs/tests/MT.1181) already fails when no enabled policy with `agentIdRiskLevels` `high` blocks access, whatever the policy targets. A check for policies that target **All agent resources** (`AllAgentIdResources`) wasn't built either: Learn shows that target only in a template that stops people from signing in to agents, not as a baseline. See [manual controls](manual-controls.md).
- **Maester core overlap:** none for coverage. Searched Maester core main on GitHub on Dec 18, 2026 for `AllAgentIdUsers`, `AllAgentIdResources` and `includeAgentUsers`. `MT.1036` reads agent user exclusions to find exclusions with no fallback policy, and `MT.1005` leaves agent policies out of its emergency access check. Neither checks that agent users are covered.

<a id="mp-aigov-1100"></a>

## MP.AIGOV.1100: Unmanaged agent packages should not be available or deployed tenant-wide

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). A live run should confirm that `$select=governanceMetadata` is accepted on v1.0 and which values come back for Microsoft, external and tenant-built packages.

Added Dec 18, 2026 (issue #66). Microsoft documents `governanceMetadata` on [copilotPackage](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage) as the agentic classification of the agent: `PromptAgent`, `HostedAgent`, `WorkflowAgent`, `ManagedAgent`, `Unmanaged` or `AIApp`. The [agent registry](https://learn.microsoft.com/microsoft-agent-365/admin/agent-registry-overview#agent-registry-summary) counts unmanaged agents as created or managed outside Agent 365, without its risk protection and observability.

**Reads** (`v1.0`)

| What | Call | Documentation |
|---|---|---|
| Catalog packages (`id`, `displayName`, `type`, `publisher`, `availableTo`, `deployedTo`, `elementTypes`, `isBlocked`, `governanceMetadata`), unfiltered and filtered to tool element types through `Get-AIGovCatalogPackage` | `GET copilot/admin/catalog/packages` | [List packages](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list) |

**Rules**

- **Medium:** `governanceMetadata` is `Unmanaged`, users can reach the package (not blocked, not `allowedForNone`, `Test-AIGovPackageUserAccessible`), and it is tenant-wide: `availableTo` `allowedForAll` or `deployedTo` `acquiredForAll`, the rule [`MP.AIGOV.1007`](#mp-aigov-1007) and [`MP.AIGOV.1011`](#mp-aigov-1011) use. Every publisher type is checked, Microsoft's included.
- **Pass:** no reachable tenant-wide package is `Unmanaged`, or the catalog is empty.
- **Skip:** no package returns a classification (the property may not be available yet).
- **Skip (partial):** nothing is found, but a reachable tenant-wide agent or tool package returned no classification. Office add-ins and tabs (`App` kind in `Get-AIGovPackageKind`) without one don't cause this. With findings, unclassified packages are counted in a note.
- Skips as not authorized on a 403 (shared package catalog message), and with an error on any other failure.

**Permissions:** `CopilotPackages.Read.All`. Microsoft says the Package Management API requires a Microsoft Agent 365 license.

**Limits**

- Learn describes `governanceMetadata` in one line. That `Unmanaged` here means the same as the registry's **Unmanaged agents** count is this pack's reading, not a Microsoft statement. Medium, not High, for that reason.
- Overlaps [`MP.AIGOV.1007`](#mp-aigov-1007) on purpose: 1007 fails every tenant-wide custom or external package, and this check narrows to the unmanaged ones, as 1011 narrows to packages with high-impact MCP tools. A tenant-wide unmanaged custom package shows up in both.
- **Maester core overlap:** none. Searched Maester core main on GitHub on Dec 18, 2026 for `governanceMetadata`. No core test reads the Copilot package catalog. [`MP.AIGOV.1063`](#mp-aigov-1063) checks Power Platform's `isManaged` for Copilot Studio agents, a different property.

<a id="mp-aigov-1102"></a>

## MP.AIGOV.1102: Only approved client apps should call Copilot Studio agents through the MCP or A2A channel

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). The MCP client and A2A client channels are preview and available only in early release cycle environments. A live run should confirm that the API's service principal appears only after a maker opens one of the channels, and that the grants carry the scope values `MCS.InvokeAsMCP` and `MCS.InvokeAsA2A`. Added Dec 18, 2026 (issue #66, idea 5).

**Why (Microsoft docs):** the [MCP client and A2A client channels](https://learn.microsoft.com/microsoft-copilot-studio/agents-experience/publication-channels-mcp-agent-to-agent) expose a published Copilot Studio agent to apps outside Copilot Studio, as a remote MCP server or as an Agent2Agent agent. A client app calls the agent on behalf of a signed-in user, with the delegated permission `MCS.InvokeAsMCP` or `MCS.InvokeAsA2A` of the API **Microsoft Copilot Studio Agent as MCP channel** (app ID `6f46e6ed-07bf-4616-80f0-47546850f654`). Copilot Studio still checks that the user has access to the agent, but the client app decides what happens to the answers. A delegated grant to that API is the record of which apps can do this, so the check reviews the grants against an approved list. NIST 800-53 AC-3 is mapped because the grant is the access decision being enforced.

**Reads** (`v1.0`)

| What | Call | Documentation |
|---|---|---|
| Service principal of the channel API | `GET /servicePrincipals?$filter=appId eq '6f46e6ed-07bf-4616-80f0-47546850f654'` (`id`, `appId`, `displayName`) | [Connect clients to your agent with the MCP and A2A channels](https://learn.microsoft.com/microsoft-copilot-studio/agents-experience/publication-channels-mcp-agent-to-agent) |
| Delegated grants to that API | `GET /oauth2PermissionGrants?$filter=resourceId eq '{id}'` (`clientId`, `consentType`, `principalId`, `scope`) | [List oauth2PermissionGrants](https://learn.microsoft.com/graph/api/oauth2permissiongrant-list?view=graph-rest-1.0), [oAuth2PermissionGrant](https://learn.microsoft.com/graph/api/resources/oauth2permissiongrant?view=graph-rest-1.0) (`resourceId` supports `$filter` with `eq`) |
| Each client app's name and app ID | `GET /servicePrincipals/{clientId}` | [Get servicePrincipal](https://learn.microsoft.com/graph/api/serviceprincipal-get?view=graph-rest-1.0) |

**Setting:** `AIGOV.ApprovedAgentProtocolClients` (default empty): app IDs of client apps you allow, wildcards allowed.

**Rules**

- A grant counts when its `scope` holds `MCS.InvokeAsMCP` or `MCS.InvokeAsA2A`. Grants are grouped by client app; the result shows the protocols and the consent: **admin, for all users** (`consentType` `AllPrincipals`) and/or how many users consented for themselves (`Principal`).
- **Medium:** a client app whose app ID isn't in `AIGOV.ApprovedAgentProtocolClients`.
- **Pass:** the API has no service principal in the tenant (Learn says opening a channel provisions it), no grant holds an MCP or A2A permission, or every client app is approved.
- **Skip (Custom):** the approved list is empty and client apps hold grants. The result lists them, because the check can't judge them without a list (as `MP.AIGOV.1078` and `1096` do).
- **Skip (Custom), partial:** a client service principal can't be read and nothing else is found. Unread clients are named by object ID in a failing result too.
- **Skip (NotAuthorized):** a 403. Other errors skip with an error.

**Permissions:** `Application.Read.All` (service principals) and `Directory.Read.All`, the least privileged permission Learn lists for [List oauth2PermissionGrants](https://learn.microsoft.com/graph/api/oauth2permissiongrant-list?view=graph-rest-1.0). Both are already in the manifest.

**Limits**

- The check reads grants, not use. It doesn't show which agents a client called, or whether an agent has the MCP or A2A channel turned on. `MP.AIGOV.1062` lists published channels from the Power Platform inventory, if the inventory reports these two.
- Learn says the scope URIs use `api.powerplatform.com` for production environments and another host for other environments. Only the API with app ID `6f46e6ed-…` is read.
- Microsoft recommends allowing user consent only for apps from verified publishers ([Configure how users consent to applications](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-user-consent)). The consent setting itself isn't read here.
- **Maester core overlap:** none found. Searched maester365/maester (default branch) on Dec 18, 2026 for `InvokeAsMCP`, `6f46e6ed-07bf-4616-80f0-47546850f654`, `McpServers` and `toolControls`: no match. Core reads `oauth2PermissionGrants` in other checks (for example `MT.1280` and `MT.1287`), but none of the matches names this API or its scopes.

<a id="mp-aigov-1103"></a>

## MP.AIGOV.1103: Foundry projects should deny tools by default at run time

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). `toolControls` is returned only by preview API versions of `Microsoft.CognitiveServices/accounts/projects` (`2026-09-15-preview`, `2026-11-15-preview`; the stable `2026-11-01` removes it). A live run should confirm that the project list returns `toolControls` and that `name` is the project name or `account/project`. Added Dec 18, 2026 (issue #66, idea 6).

**Why (Microsoft docs):** [Govern tools in Microsoft Foundry](https://learn.microsoft.com/azure/foundry/control-plane/govern-tools) describes two separate controls. Azure Policy checks agents and toolboxes when they're saved (`MP.AIGOV.1084`). Project tool controls, in the project's `properties.toolControls`, restrict tool use at run time: set `defaultAction` to `Deny` and list the permitted tools in `allowedTools`. Runtime uses the stored controls for inline tools and for agent versions saved earlier, and a policy assignment doesn't change them. Microsoft says that when `toolControls` is absent, the feature doesn't restrict the project's runtime tool use. For hosted agents, Microsoft says to restrict runtime tool use through the toolbox with project `toolControls`.

**Reads**

| What | Call | Documentation |
|---|---|---|
| Foundry accounts (kind `AIServices`) | Azure Resource Graph, `Microsoft.CognitiveServices/accounts` | As `MP.AIGOV.1046`–`1048` |
| Projects of each account, with `properties.toolControls` | `GET {account}/projects`, api-version `2026-11-15-preview`, following `nextLink` | [accounts/projects template reference](https://learn.microsoft.com/azure/templates/microsoft.cognitiveservices/accounts/projects), [change log](https://learn.microsoft.com/azure/templates/microsoft.cognitiveservices/change-log/accounts/projects) |

**Rules**

- **Low:** a project with no `toolControls` (the template reference says responses omit it when no policy is configured).
- **Low:** `toolControls.defaultAction` isn't `Deny`, or is missing. Microsoft's SDK reference says only `Deny` is supported today.
- **Low:** an `allowedTools` entry of type `mcp` whose `serverUrl` host is only `*` (for example `https://*`), which allows every MCP server. Learn asks for the narrowest URL or pattern, and for concrete MCP targets rather than broad MCP access. A pattern such as `https://*.contoso.com/mcp` isn't flagged.
- **Pass:** every project denies by default; or no Foundry account, or Foundry accounts with no project.
- **Skip:** no visible AI account (Resource Graph returns nothing without Reader), Resource Graph fails, or no account's projects can be read. With an unread account and no finding, skips as partial; with findings, fails and names the unread accounts.

**Permissions:** Reader on the subscriptions (Azure).

**Limits**

- The tools in `allowedTools` aren't judged, beyond the MCP wildcard. Whether a project's agents need each tool is a review for the project owner.
- Tool controls restrict tools that Foundry runs for an agent. Microsoft says they aren't a network firewall and don't govern outbound calls from hosted agent code; see `MP.AIGOV.1056` for egress rules.
- A project that hosts no agent is still checked, because agents can't be listed from Azure Resource Manager.
- The preview API version may change or retire.
- **Maester core overlap:** none found (`toolControls` search on Dec 18, 2026, see `MP.AIGOV.1102`).

<a id="mp-aigov-1104"></a>

## MP.AIGOV.1104: Foundry accounts should allow only approved container images for hosted agents with Azure Policy

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). Validate on a subscription with a Foundry account: with no assignment (expect Fail), then with the allowed container images policy assigned in `Audit` (expect Pass). Added Dec 18, 2026 (issue #66, idea 6). Round 6 of the [coverage matrix](coverage-matrix.md) listed this built-in as seen and not checked.

**Why (Microsoft docs):** [Govern agent kinds and hosted agent container images](https://learn.microsoft.com/azure/foundry/how-to/agent-deployment-policy) describes the built-in **[Preview]: Microsoft Foundry hosted agents should only use allowed container images** (`d0d9ac6c-628b-46c1-a177-eb22b12ce588`). It applies when `agentKind` is `hosted` and `hostedAgent.sourceType` is `container`, and rejects (with `Deny`) an image that matches no approved entry. Without it, anyone who can deploy a hosted agent can run any image they can pull. NIST 800-53 CM-7(5) (authorized software, allow by exception) is mapped.

**Reads**

| What | Call | Documentation |
|---|---|---|
| Foundry accounts (kind `AIServices`) | Azure Resource Graph, `Microsoft.CognitiveServices/accounts` | As `MP.AIGOV.1046`–`1048` |
| Policy assignments of those subscriptions, including inherited ones | `GET /subscriptions/{id}/providers/Microsoft.Authorization/policyAssignments`, api-version `2023-04-01` (shared helper `Get-AIGovPolicyCoverage`, as `MP.AIGOV.1083` and `1084`) | [Policy Assignments - List](https://learn.microsoft.com/rest/api/policy/policy-assignments/list) |

**Rules**

- An account is covered when an enforced assignment of the allowed container images built-in applies to all of it, at management group, subscription, resource group or account scope, directly or in an initiative. The same exclusions as `MP.AIGOV.1084`: `DoNotEnforce`, a `Disabled` effect, `notScopes`, scope inside the account, resource selectors or a location override (reported as not evaluated). `Audit` counts.
- An empty `allowedContainerImages` counts: Learn says it matches no image, so with `Deny` it rejects every container-based hosted agent. That suits a tenant that doesn't use them.
- The deny-list built-in (**...should not use denied container images**, `215c2c77-3afb-4f55-be2f-709b60dc8d53`) doesn't count: it lets through every image it doesn't list.
- **Low:** a Foundry account with no covering assignment. Plain Azure OpenAI accounts aren't counted.
- **Pass:** every Foundry account is covered, or there are visible AI accounts but no Foundry account.
- **Skip:** no visible AI account, Resource Graph fails, or no subscription's assignments can be read. With an unreadable subscription and no finding, skips as partial.

**Permissions:** Reader on the subscriptions (Azure).

**Limits**

- The approved images aren't judged. Learn notes that a mutable tag can point to different content and recommends a digest when one specific image is approved, and that approval doesn't check signatures or scan images.
- Hosted agents can't be read from Azure Resource Manager, so an account without hosted agents is still reported.
- The policy is preview and rolling out by region. Policy exemptions aren't read.
- **Maester core overlap:** none found (search for `d0d9ac6c-628b-46c1-a177-eb22b12ce588` on Dec 18, 2026).




