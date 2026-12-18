# Copilot AI Governance

A [Maester Pack](https://maester.dev/docs/packs). Install it with:

```powershell
Install-MtPack chadmcox/maester-ai-governance-pack/pack
```

The installable pack lives in [`pack/`](pack/) (`maester-pack.json`, `tests/`, `helpers/`), not the
repo root. [`unit-tests/`](unit-tests/) holds this repo's own Pester unit tests and is not part of
the installed pack -- see the comment in
[`.github/workflows/test-pack.yml`](.github/workflows/test-pack.yml) for why.

**Getting the current version.** That command installs the newest
[GitHub release](https://github.com/chadmcox/maester-ai-governance-pack/releases) that is past Maester's cooldown,
not `main`. The version on `main` is the `Version` in [`pack/maester-pack.json`](pack/maester-pack.json). When the
newest release has a lower version, no release has been published yet for the current checks and fixes. On
Dec 18, 2026 the newest release was `v0.23.2`, several versions behind `main` (issue #39). Until a matching release
is published, install `main` from a local copy. Maester can install a pack from a local folder and treats it like a
private pack:

```powershell
git clone https://github.com/chadmcox/maester-ai-governance-pack.git
Install-MtPack ./maester-ai-governance-pack/pack
```

After a matching release is published, install from GitHub again with the first command. A release that is newer
than the cooldown (72 hours by default) needs `-IncludeRecent`.

Requires PowerShell 7.4 or later and Maester 3.0.0 or later. The stable 3.0.0 module exports `Install-MtPack`,
`Update-MtPack` and `Test-MtPack`; on Dec 18, 2026 the maester.dev page for `Install-MtPack` still said it was only in the
3.1.0 preview. All 96 checks are Preview. After installing and
connecting the services you need, include Preview and long-running checks explicitly:

```powershell
Invoke-Maester -Pack AIGOV -SkipBuiltIn -IncludePreview -IncludeLongRunning
```

## Validate this repository locally

These checks use mocked data and do not sign in to a tenant. Run them from the repository root in
PowerShell 7.4 or later; the versions match CI:

```powershell
Install-Module Maester -RequiredVersion 3.0.0 -Scope CurrentUser
Install-Module Pester -RequiredVersion 6.2.0 -Scope CurrentUser
Import-Module Maester -RequiredVersion 3.0.0
Import-Module Pester -RequiredVersion 6.2.0

$Pack = Test-MtPack -Path .\pack
if (-not $Pack.IsValid) { throw ($Pack.Errors | ConvertTo-Json -Depth 5) }
$Tests = Invoke-Pester -Path .\unit-tests -PassThru
if ($Tests.Result -ne 'Passed' -or $Tests.TotalCount -eq 0) { throw 'Repository validation failed.' }
```

The suite covers all 96 check functions, shared helpers and all four scripts in `tools/`. It also checks
local Markdown links, check-detail anchors, the README check index and manifest settings index. Offline
coverage does not prove that a live API, tenant permission, license or service connection works. Historical
tenant results below were not rerun by these tests; remaining live gaps are kept explicit.

CI also compares the copied high-risk permission list with a pinned Maester source file. That parity check
requires a sibling `maester-src` checkout locally; it skips when absent locally but fails if missing in CI.

## Release checklist

`Install-MtPack` and `Update-MtPack` install from the repository's newest release that is past Maester's
[cooldown](https://maester.dev/docs/packs/security#cooldown), so a change on `main` reaches users only after a release.

1. In the pull request, raise `Version` in `pack/maester-pack.json`.
2. Merge it after the `Test pack` workflow passes.
3. Publish a GitHub release from `main` with the tag `v<Version>`.

Turn on [release immutability](https://docs.github.com/code-security/supply-chain-security/understanding-your-software-supply-chain/immutable-releases)
in the repository settings before publishing. It applies to releases published afterwards. An immutable release's
cooldown starts when it is published; otherwise it starts when each computer first sees the commit.

## Tests

[`catalog.csv`](catalog.csv) lists every test in plain language: severity, area, title, why it matters, action, Microsoft Learn link and permissions.

Twenty-two checks rate each result by its worst finding, so their catalog severity is the usual rating, not a fixed one. A run that selects tests by severity doesn't pick them; see [Shared rules used by several checks](docs/how-checks-work.md#shared-rules-used-by-several-checks).

In the Maester report, each test's page says why the check matters and how to fix it. What each check reads,
its exact pass and fail rules, its settings and the notes from live test runs are in
[`docs/how-checks-work.md`](docs/how-checks-work.md). The spending policy practice checks (`MP.AIGOV.1094`, `1095`, and the new rules in `1025` and `1026`) are in [`docs/how-spending-checks-work.md`](docs/how-spending-checks-work.md).

| ID | Title | Lifecycle | Status |
| --- | --- | --- | --- |
| MP.AIGOV.1002 | Blocked package has an open pending install or consent request | Preview | Validated, Graph only |
| MP.AIGOV.1003 | Agent is assigned directly to users instead of via a group | Preview | Validated, Graph only |
| MP.AIGOV.1004 | Agent identity, blueprint, or blueprint principal has exactly one sponsor and zero owners | Preview | Validated, Graph only |
| MP.AIGOV.1005 | Classic Copilot Studio service principal has no corresponding Agent ID registration | Preview | Validated, Graph only |
| MP.AIGOV.1006 | Agent display name or description is empty or a placeholder value | Preview | Validated, Graph only |
| MP.AIGOV.1007 | Custom or external package is available or deployed tenant-wide | Preview | Validated, Graph only |
| MP.AIGOV.1008 | MCP server endpoint should not be reachable over plain HTTP | Preview | Validated, Graph only |
| MP.AIGOV.1009 | Agent Identity Blueprint credential should not be nearing expiration | Preview | Validated, Graph only |
| MP.AIGOV.1010 | MCP server should be hosted on an allowlisted domain | Preview | Validated, Graph only |
| MP.AIGOV.1011 | MCP tool with a destructive or open-world effect should not be in a tenant-wide package | Preview | Validated, Graph only |
| MP.AIGOV.1012 | Agent skill should have a clear description, and should not be exposed to Copilot tenant-wide without review | Preview | Validated, Graph only |
| MP.AIGOV.1013 | Enabled spending policy should have a credit ceiling | Preview | Validated, Graph only |
| MP.AIGOV.1014 | Group backing a spending policy should have owners and a description | Preview | Validated, Graph only |
| MP.AIGOV.1015 | Spending policy cap should not be overridden by a more permissive overlapping policy | Preview | Validated, Graph only |
| MP.AIGOV.1016 | MCP server should not use weak or no authentication | Preview | Validated, Graph only |
| MP.AIGOV.1017 | Conditional Access should cover agent identities | Preview | Not yet validated, Graph only |
| MP.AIGOV.1018 | Agent identity currently at risk should be remediated or dismissed | Preview | Validated, Graph only |
| MP.AIGOV.1019 | Agent identity should not have user-consented delegated permissions | Preview | Validated, Graph only |
| MP.AIGOV.1020 | Custom agent or tool that nobody uses should be blocked or removed | Preview | Validated, Graph only |
| MP.AIGOV.1021 | Group an agent or tool is assigned to should exist, have two owners and a description | Preview | Validated, Graph only |
| MP.AIGOV.1022 | Agent identity should not hold broad Microsoft Graph write permissions | Preview | Validated, Graph only |
| MP.AIGOV.1023 | Agent identity and blueprint should have a clear name and description | Preview | Validated, Graph only |
| MP.AIGOV.1024 | Classic Copilot Studio service principal should have an owner and be in use | Preview | Validated (empty-inventory case), Graph only |
| MP.AIGOV.1025 | Spending policy should be scoped to a group and fully configured | Preview | Validated, Graph only |
| MP.AIGOV.1026 | Enabled spending policy should alert at least two active recipients | Preview | Validated, Graph only |
| MP.AIGOV.1027 | Group behind a spending policy should be a populated security group without nesting | Preview | Validated, Graph only |
| MP.AIGOV.1032 | Spending policy groups should contain only enabled, active, licensed members | Preview | Validated uncapped (11,445 members), Graph only |
| MP.AIGOV.1033 | Copilot connectors users can search should only take content from apps you govern | Preview | Validated, Graph only |
| MP.AIGOV.1034 | AI administration roles should be eligible through PIM and held by a small number of internal users | Preview | Validated, Graph only |
| MP.AIGOV.1035 | Agent identity blueprints should not authenticate with client secrets | Preview | Validated, Graph only |
| MP.AIGOV.1036 | Enabled agent identities should have at least one active sponsor | Preview | Validated, Graph only |
| MP.AIGOV.1037 | Agents discovered by Microsoft Defender should have a Microsoft Entra identity | Preview | Validated (catalog vendor agents reported for information), Graph (advanced hunting) |
| MP.AIGOV.1038 | MCP tools should match the definitions you approved | Preview | Not yet validated, Graph only |
| MP.AIGOV.1039 | MCP tool descriptions should describe the tool, not instruct the model | Preview | Steering branch validated (seeded), Graph only |
| MP.AIGOV.1040 | Sensitivity labels should include a sites and groups label and use unique names | Preview | Validated, Graph only |
| MP.AIGOV.1041 | Agent identity blueprints from other organizations should come from a verified publisher | Preview | Not yet validated, Graph only |
| MP.AIGOV.1042 | Web search in Copilot should be off, or limited to Web mode | Preview | Validated (unconfigured-policy case), Graph (delegated only) |
| MP.AIGOV.1043 | Copilot DLP policies should block sensitive prompts, labeled content, and web search for sensitive prompts | Preview | Validated (seeded), Exchange Online + Security & Compliance |
| MP.AIGOV.1044 | Copilot interaction audit records should be retained for at least your required period | Preview | Validated (missing-policy case), Security & Compliance |
| MP.AIGOV.1045 | Azure OpenAI and AI Services accounts should require Entra auth, restrict network access and be covered by Defender for AI | Preview | Network and Defender branches validated (seeded), Azure |
| MP.AIGOV.1046 | Azure AI model deployments should use a content filter that blocks prompt attacks | Preview | Validated (seeded), Azure |
| MP.AIGOV.1047 | Azure OpenAI and AI Services accounts should export their audit and request logs | Preview | Pass branch validated, Azure |
| MP.AIGOV.1048 | Azure AI model deployments should only use approved models | Preview | Not yet validated, Azure |
| MP.AIGOV.1049 | Agentic users should not be able to share SharePoint content with external users | Preview | Validated, SharePoint Online |
| MP.AIGOV.1050 | Only SharePoint admins should manage Restricted Content Discovery and Restricted Access Control | Preview | Pass branch validated, SharePoint Online |
| MP.AIGOV.1051 | Users should see a disclaimer before they share SharePoint content with an agent | Preview | Fail branch validated, SharePoint Online |
| MP.AIGOV.1052 | Agents should not have active risk indicators in Microsoft Defender | Preview | Fail branch validated, Graph only |
| MP.AIGOV.1053 | MCP servers on agents found by Microsoft Defender should use HTTPS, trusted hosts and approval | Preview | Pass branch validated, Graph only |
| MP.AIGOV.1054 | Microsoft Entra diagnostic settings should export the agent risk logs | Preview | Fail branch validated, Azure |
| MP.AIGOV.1055 | Local AI agents should ask before acting and run in a trusted process | Preview | Pass branch validated, Graph only |
| MP.AIGOV.1056 | Foundry hosted agent egress rules should be enforced and deny by default | Preview | Not yet validated, Azure |
| MP.AIGOV.1057 | Published Copilot Studio agents should require authentication | Preview | Pass branch validated (live), Azure |
| MP.AIGOV.1058 | Published Copilot Studio agents should not be shared with the entire tenant | Preview | Pass branch validated (live), Azure |
| MP.AIGOV.1059 | Published Copilot Studio agents should not run connector operations on the maker's credentials | Preview | Pass branch validated (live), Azure |
| MP.AIGOV.1060 | Published Copilot Studio agents should run in managed environments, not the default environment | Preview | Fail branch validated (live), Azure |
| MP.AIGOV.1061 | Published Copilot Studio agents should have an active owner | Preview | Pass branch validated (live), Azure + Graph |
| MP.AIGOV.1062 | Published Copilot Studio agents should only use approved channels | Preview | Fail branch validated (live), Azure |
| MP.AIGOV.1063 | Published Copilot Studio agents in Production should be deployed as managed solutions | Preview | Pass branch validated (live), Azure |
| MP.AIGOV.1064 | Environments that host published Copilot Studio agents should belong to an environment group | Preview | Fail branch validated (live), Azure |
| MP.AIGOV.1065 | Published Copilot Studio agents should not use public web search unless approved | Preview | Fail branch validated (live); approval list not yet validated, Azure |
| MP.AIGOV.1066 | Copilot governance settings should match your baseline in every environment | Preview | Fail branch validated (live), Azure |
| MP.AIGOV.1067 | Published Copilot Studio agents should have an active Microsoft Entra agent identity | Preview | Pass branch validated (live), Azure + Graph |
| MP.AIGOV.1068 | Teams apps with a bot in the organization catalog should be reviewed | Preview | Pass branch validated (live), Graph |
| MP.AIGOV.1069 | Teams apps in the organization catalog should not request application resource-specific permissions | Preview | Pass branch validated (live), Graph |
| MP.AIGOV.1070 | AI administration roles and agent access should be governed by access reviews and access packages | Preview | Findings validated live, Graph |
| MP.AIGOV.1071 | Blocked or disabled agents should not keep access | Preview | Blocked-package branch validated, Graph |
| MP.AIGOV.1072 | Admin consent requests should be decided within the review limit | Preview | Only the skip path run live, Graph |
| MP.AIGOV.1073 | Tenant-built agent packages should match the baseline you approved | Preview | Only the skip path run live, Graph |
| MP.AIGOV.1074 | Agent identity blueprint owners should be protected like privileged accounts | Preview | Pass run live (1 user owner); fail not yet validated, Graph |
| MP.AIGOV.1075 | Agent identity blueprint federated credentials should match approved workloads | Preview | Pass and fail run live, Graph |
| MP.AIGOV.1076 | Agent identities sharing one blueprint credential should stay under your limit | Preview | Pass run live; fail not yet validated, Graph |
| MP.AIGOV.1077 | Agent identity blueprints should not list high-impact inheritable scopes | Preview | Run live with no inheritable entries; fail not yet validated, Graph |
| MP.AIGOV.1078 | Grants on agent identity blueprint principals should be approved | Preview | Pass and fail run live, Graph |
| MP.AIGOV.1079 | Agent identities should only be members of approved groups | Preview | Run live with no group memberships; fail not yet validated, Graph |
| MP.AIGOV.1080 | Agent identities should not hold broad Azure roles at subscription or management group scope | Preview | Partial-read skip run live; fail not yet validated, Graph and Azure |
| MP.AIGOV.1081 | Agent users should exist only where a user account is needed | Preview | Run live with no agent users; fail not yet validated, Graph |
| MP.AIGOV.1082 | Foundry ACS guardrails should check tool calls and tool results | Preview | Not yet validated, Azure |
| MP.AIGOV.1083 | Subscriptions with Foundry ACS guardrails should assign an ACS baseline Azure Policy | Preview | Not yet validated, Azure |
| MP.AIGOV.1084 | Subscriptions with Foundry accounts should assign an Azure Policy that limits agent kinds or tools | Preview | Not yet validated, Azure |
| MP.AIGOV.1085 | Agent identities that fail the lifecycle policy should not stay enabled | Preview | Not yet validated, Graph |
| MP.AIGOV.1086 | There should be no active Microsoft Entra health alerts for Agent ID sign-in failures | Preview | Not yet validated, Graph |
| MP.AIGOV.1087 | Copilot agent packages should have an active owner | Preview | Not yet validated, Graph |
| MP.AIGOV.1088 | Microsoft 365 Copilot licenses should be in use | Preview | Not yet validated, Graph |
| MP.AIGOV.1089 | Copilot Studio environments should not draw Copilot Credits from the tenant pool without a cap | Preview | Not yet validated, Graph and Azure |
| MP.AIGOV.1090 | Pay-as-you-go Copilot billing should have an Azure budget with alerts | Preview | Not yet validated, Graph and Azure |
| MP.AIGOV.1091 | Copilot retention should not depend on a legacy 'Teams chats and Copilot interactions' policy | Preview | Not yet validated, Security & Compliance |
| MP.AIGOV.1094 | Spending policies should be a small set of named tiers that keep agent services separate | Preview | Not yet validated, Graph only |
| MP.AIGOV.1095 | Spending policies should be in use, with limits sized to actual use | Preview | Not yet validated, Graph only |
| MP.AIGOV.1096 | Enabled CIMD-backed agent identities should be on your approved client list | Preview | Not yet validated, Graph only |
| MP.AIGOV.1097 | Enabled agent identities should carry a custom security attribute | Preview | Not yet validated, Graph only |
| MP.AIGOV.1098 | An enabled agent identity lifecycle policy should cover all agent identities | Preview | Not yet validated, Graph only |
| MP.AIGOV.1099 | Conditional Access should cover agent user accounts | Preview | Not yet validated, Graph only |
| MP.AIGOV.1100 | Unmanaged agent packages should not be available or deployed tenant-wide | Preview | Not yet validated, Graph only |
| MP.AIGOV.1102 | Only approved client apps should call Copilot Studio agents through the MCP or A2A channel | Preview | Not yet validated, Graph only |
| MP.AIGOV.1103 | Foundry projects should deny tools by default at run time | Preview | Not yet validated, Azure |
| MP.AIGOV.1104 | Foundry accounts should allow only approved container images for hosted agents with Azure Policy | Preview | Not yet validated, Azure |

**Manual controls.** Practices Maester can't measure (data policies, network isolation, Defender real-time protection rules for Copilot Studio, federated connectors that can write, Agent 365 connected platforms, whether people may sign in to agents, kill-switch drills, ASI06–ASI08 design review, and the spending policy practices with no API, such as chargeback and change logs) are listed in [docs/manual-controls.md](docs/manual-controls.md). Its [spending policy section](docs/manual-controls.md#copilot-spending-policy-practices-rec) maps each FinOps practice to the check or manual control that covers it.

**Scope of the connector checks.** MP.AIGOV.1003, 1007, 1008, 1010, 1011, 1012, 1016, 1020, 1021, 1038, 1039, 1070, 1073, 1087 and 1100 only report on catalog
packages users can reach: a package that is blocked (`isBlocked`) or allowed for no one
(`availableTo = allowedForNone`) is skipped. The connector results say how many were skipped. MP.AIGOV.1033
does the same for synced Copilot connectors, covering only connections in the `ready` or
`limitExceeded` state.

**Connections.** 65 tests need only Microsoft Graph. 31 tests reach other services Maester already
connects to; they skip when that service isn't connected:

```powershell
Connect-Maester -Service Graph, ExchangeOnline, SecurityCompliance, Azure, SharePointOnline
```

| Test | Service | Why |
| --- | --- | --- |
| MP.AIGOV.1043 | Exchange Online + Security & Compliance | DLP rule actions for the Copilot location aren't in Graph |
| MP.AIGOV.1044 | Security & Compliance | Audit log retention policies aren't in Graph |
| MP.AIGOV.1091 | Security & Compliance | Retention policies for Copilot and for Teams chats and Copilot interactions aren't in Graph |
| MP.AIGOV.1045 | Azure | Azure OpenAI and AI Services accounts and Defender plans |
| MP.AIGOV.1046–1048 | Azure | Model deployments, content filters (RAI policies) and diagnostic settings of those accounts. Reader on the subscriptions is enough |
| MP.AIGOV.1080 | Azure + Microsoft Graph | Azure role assignments held by agents, from Resource Graph and management groups. Reader at the scopes to check |
| MP.AIGOV.1056 | Azure | Hosted agent egress rules on the same accounts' RAI policies (api-version `2026-09-01`). Reader is enough |
| MP.AIGOV.1082–1084 | Azure | Guardrails (RAI policies, api-version `2026-11-15-preview`) and Azure Policy assignments, including inherited ones, on the same accounts' subscriptions. Reader is enough. Both policy sets are preview |
| MP.AIGOV.1103 | Azure | Project runtime tool controls (`toolControls`) on the same Foundry accounts' projects (api-version `2026-11-15-preview`; the property is preview only). Reader is enough |
| MP.AIGOV.1104 | Azure | Azure Policy assignments for the allowed hosted agent container images built-in (preview), including inherited ones, on the same accounts' subscriptions. Reader is enough |
| MP.AIGOV.1057–1067 | Azure (1061 and 1067 also Microsoft Graph; 1066 also the Power Platform API with the Azure sign-in) | Copilot Studio agents and environments from the `PowerPlatformResources` table in Azure Resource Graph. The Power Platform inventory API refuses service principals, so these tests don't use it. Whether a service principal with Azure read access can see the table is **not yet confirmed**; the tests skip (not pass) when no environment is visible |
| MP.AIGOV.1089 | Azure + Microsoft Graph (and the Power Platform API with the Azure sign-in) | Environments and agents from the `PowerPlatformResources` table, then Copilot Credit allocations from `licensing/allocationsByEnvironment`. Needs the Power Platform administrator role. Also reads the spending policy list to spot possible resource-based policies |
| MP.AIGOV.1090 | Microsoft Graph + Azure (and the Power Platform API with the Azure sign-in) | Pay-as-you-go billing targets from spending policies and Power Platform billing policies (and, when `AIGOV.M365ManagedSpendingEnvironments` is set, their linked environments), then `Microsoft.Consumption/budgets`. Reader or Cost Management Reader on the billing subscriptions |
| MP.AIGOV.1054 | Azure | Microsoft Entra diagnostic settings (`microsoft.aadiam`), read the same way as Maester core's CISA MS.AAD.4.1 |
| MP.AIGOV.1049–1051 | SharePoint Online | Tenant settings for agents and oversharing controls aren't in Graph. Uses Maester's PnP connection; some settings are preview and newer than older PnP.PowerShell versions |

**US government clouds.** In GCC and GCC High the Power Platform inventory has no agents on the Microsoft Copilot or
Copilot Chat harness and no Agent Builder agents, and in DoD it has no agents at all
([availability table](https://learn.microsoft.com/power-platform/admin/power-platform-inventory#sovereign-clouds)).
MP.AIGOV.1057–1065 and 1067 then skip as a partial check instead of passing. Graph can't tell GCC from Commercial, so
set `"Environment": { "Cloud": "GCC" }` in your Maester config for a GCC tenant (fixed Dec 14, 2026, issue #116).

MP.AIGOV.1042 reads an API that supports delegated permissions only, so it skips in an app-only run.
MP.AIGOV.1037 needs Microsoft Defender XDR with Microsoft Agent 365 for the `AgentsInfo` table.
MP.AIGOV.1070 is Graph only and needs Microsoft Entra ID P2 or ID Governance; it skips without one.
MP.AIGOV.1085 reads Microsoft Graph beta properties added in November 2026 and skips when they aren't returned. MP.AIGOV.1086 reads Microsoft Entra health monitoring alerts (beta), which need a Microsoft Entra ID P1 or P2 license; it skips without one. MP.AIGOV.1096 reads Client ID Metadata Document (CIMD) properties that are Microsoft Graph beta and preview; it skips with an error when Graph rejects the query. MP.AIGOV.1097 reads custom security attributes, which need `CustomSecAttributeAssignment.Read.All` and, for a signed-in user, the Attribute Assignment Reader role (Global Administrator doesn't have it by default). Without them the attributes come back empty, so the test skips when no agent identity returns one. MP.AIGOV.1098 reads agent identity lifecycle policies (preview, Microsoft Graph v1.0, global service only) with `LifecyclePolicies-AgentId.Read.All`; it skips as a partial check when an enabled policy's rules aren't returned. MP.AIGOV.1099 reads agent users and Conditional Access policies (beta). MP.AIGOV.1100 reads the package `governanceMetadata` classification and skips when no package returns one. MP.AIGOV.1103 reads `toolControls`, which only preview API versions of Foundry projects return.

**SharePoint on Maester 3.0.** On Nov 19, 2026 (Maester 3.0.0-rc83, PnP.PowerShell 3.5.0, PowerShell 7.7) `Connect-Maester
-Service SharePointOnline` failed with `Method not found: ...AuthenticationManager.CreateWithInteractiveWebBrowserLogin`:
most likely because Maester loads the Microsoft Graph sign-in module first and its MSAL version clashes with PnP's. Signing in with PnP
before any Maester command works, and Maester reuses that session. Run the SharePoint checks in their own window:

```powershell
Connect-PnPOnline -Url https://<tenant>-admin.sharepoint.com -ClientId '<PnP app client ID>' -Interactive
Invoke-Maester -Pack AIGOV -SkipBuiltIn -TestId 'MP.AIGOV.1049','MP.AIGOV.1050','MP.AIGOV.1051'
```

**Settings.** 45 tests read `GlobalSettings` from `maester-config.json`:

| Setting | Default | Used by |
| --- | --- | --- |
| `AIGOV.MaxSpendingPolicyMembers` | `5000` unique members (`0` = no cap); a clean run past the cap skips as partial coverage | MP.AIGOV.1032 |
| `AIGOV.MaxAiAdminRoleHolders` | `3` | MP.AIGOV.1034 |
| `AIGOV.ExcludedAgentPlatforms` | empty; review the platform counts in the result, then list platforms whose agents run as the signed-in user | MP.AIGOV.1037, MP.AIGOV.1052 |
| `AIGOV.McpToolBaseline` | empty (test skips and prints current fingerprints) | MP.AIGOV.1038 |
| `AIGOV.McpSteeringPatterns` | 8 built-in patterns | MP.AIGOV.1039 |
| `AIGOV.MinimumAiAuditRetention` | `TwelveMonths` | MP.AIGOV.1044 |
| `AIGOV.RequireIndirectAttackFilter` | `false`; set `true` if your apps pass documents or tool results to the model | MP.AIGOV.1046 |
| `AIGOV.RequiredAiLogCategories` | `Audit`, `RequestResponse` | MP.AIGOV.1047 |
| `AIGOV.ApprovedModels` | empty (test skips); list approved models as `name` or `name:version`, wildcards allowed | MP.AIGOV.1048 |
| `AIGOV.AllowedMcpHosts` | common Microsoft domains (see the manifest); your list replaces the default, and subdomains of an entry match | MP.AIGOV.1010, MP.AIGOV.1053 |
| `AIGOV.MinAgentRiskSeverity` | `Medium` | MP.AIGOV.1052 |
| `AIGOV.RequiredAgentLogCategories` | `RiskyAgents`, `AgentRiskEvents` | MP.AIGOV.1054 |
| `AIGOV.ApprovedAgentChannels` | `Teams`, `SharePoint`, `Microsoft 365 Copilot`; wildcards allowed, empty skips | MP.AIGOV.1062 |
| `AIGOV.ApprovedWebSearchAgents` | empty (approves none); list agent IDs that may use public web search | MP.AIGOV.1065 |
| `AIGOV.CopilotSettingBaseline` | `CopilotStudio_CUAEnabled=false`, `__CrossGeoDataMovement__=false`; empty skips | MP.AIGOV.1066 |
| `AIGOV.MaxPendingRequestDays` | `14` days (1 to 365). Keep it shorter than the consent request expiry, or the test skips | MP.AIGOV.1072 |
| `AIGOV.AgentPackageBaseline` | empty (test skips and prints current values) | MP.AIGOV.1073 |
| `AIGOV.ApprovedBlueprintFederatedCredentials` | empty (test skips and lists current values) | MP.AIGOV.1075 |
| `AIGOV.MaxAgentIdentitiesPerBlueprint` | 10 | MP.AIGOV.1076 |
| `AIGOV.ApprovedInheritableScopes` | empty | MP.AIGOV.1077 |
| `AIGOV.ApprovedBlueprintPrincipalGrants` | empty (test skips and lists current grants) | MP.AIGOV.1078 |
| `AIGOV.ApprovedAgentGroups` | empty (only role-assignable groups fail) | MP.AIGOV.1079 |
| `AIGOV.ApprovedAgentUsers` | empty (test skips and lists agent users) | MP.AIGOV.1081 |
| `AIGOV.KnownAgentAppIds` | empty | MP.AIGOV.1005 |
| `AIGOV.RequireServiceManagementReference` | `false` | MP.AIGOV.1023 |
| `AIGOV.ApprovedForeignBlueprints` | empty | MP.AIGOV.1041 |
| `AIGOV.BlueprintCredentialWarningDays` | `30` | MP.AIGOV.1009 |
| `AIGOV.PlaceholderNamePatterns` | 7 built-in patterns; added to the shared unclear-name rule | MP.AIGOV.1006, MP.AIGOV.1094 |
| `AIGOV.MicrosoftPublishers` | 4 Microsoft publisher names; used only when a package has no type | MP.AIGOV.1007 |
| `AIGOV.MinSkillDescriptionLength` | `40` characters | MP.AIGOV.1012 |
| `AIGOV.MinGroupOwners` | `2` | MP.AIGOV.1014, MP.AIGOV.1021 |
| `AIGOV.StaleAgentDays` | `180` | MP.AIGOV.1020, MP.AIGOV.1024 |
| `AIGOV.MinPerUserCredits` | `2000` | MP.AIGOV.1025 |
| `AIGOV.InactiveMemberDays` | `90` (`0` turns the sign-in check off) | MP.AIGOV.1032 |
| `AIGOV.LicensedSpendingServices` | `cowork`, `code` | MP.AIGOV.1032 |
| `AIGOV.CopilotServicePlanIds` | the Microsoft 365 Copilot business chat plan ID | MP.AIGOV.1032, MP.AIGOV.1088 |
| `AIGOV.UnusedCopilotLicenseDays` | `30` days (7 to 180); licenses assigned more recently aren't judged | MP.AIGOV.1088 |
| `AIGOV.ApprovedTenantPoolEnvironments` | empty; list environment IDs or names (wildcards allowed) allowed to draw from the tenant pool | MP.AIGOV.1089 |
| `AIGOV.M365ManagedSpendingEnvironments` | empty; list environment IDs or names (wildcards allowed) whose Copilot Studio spending a Microsoft 365 resource-based spending policy manages, or `*` when an All environments policy exists. Power Platform allocations and billing policies aren't judged for them ([how it works](docs/how-spending-checks-work.md#copilot-studio-spending-resource-based-policies)) | MP.AIGOV.1089, MP.AIGOV.1090 |
| `AIGOV.SpendingAlertPercentages` | `50`, `80`, `100` percent of the policy limit; empty turns the rule off | MP.AIGOV.1026 |
| `AIGOV.MaxSpendingPolicies` | `15` | MP.AIGOV.1094 |
| `AIGOV.SpendingPolicyNamePatterns` | empty (convention rule off); list regular expressions for your naming convention | MP.AIGOV.1094 |
| `AIGOV.MaxPilotPolicyDays` | `90` days (`0` turns the pilot rule off) | MP.AIGOV.1094 |
| `AIGOV.SeparateSpendingServices` | `code`; service IDs that belong in a policy of their own | MP.AIGOV.1094 |
| `AIGOV.SpendingUsageDays` | `30` days (7 to 31) | MP.AIGOV.1095 |
| `AIGOV.MaxLimitToUseRatio` | `3` (`0` turns the sizing rule off) | MP.AIGOV.1095 |
| `AIGOV.ApprovedCimdClientUrls` | empty (test skips and lists enabled CIMD clients); exact canonical CIMD URLs, compared without case and without a trailing slash, no wildcards | MP.AIGOV.1096 |
| `AIGOV.AgentAttributeSet` | empty (an attribute in any set counts); name one attribute set to count only that set | MP.AIGOV.1097 |
| `AIGOV.ApprovedAgentProtocolClients` | empty (test skips and lists the client apps); app IDs of client apps allowed to call Copilot Studio agents through the MCP or A2A channel, wildcards allowed | MP.AIGOV.1102 |
| `AIGOV.ApprovedLocalMcpServers` | empty, so every local MCP server Defender finds is listed; server names or commands, wildcards allowed | MP.AIGOV.1053 |
| `AIGOV.ApprovedSpendingServices` | `cowork`, `workIQ`, `code`; service IDs a spending policy may govern, wildcards allowed; empty turns the rule off | MP.AIGOV.1094 |

See [`docs/pilot-and-open-questions.md`](docs/pilot-and-open-questions.md) for the full data-source
and skip-condition rationale behind each test, and [`docs/coverage-matrix.md`](docs/coverage-matrix.md)
for how each one maps to existing Maester tests and framework controls.

## Information-only reports

Two read-only scripts in `tools/`, not part of the installable pack. Nothing passes or fails; the output feeds a manual
classification. It names agents, so treat exports as internal.

| Script | Output | Lifecycle | Status |
| --- | --- | --- | --- |
| `Get-AgentRiskTier.ps1` | Suggested risk tier per tenant-built agent (reach, autonomy, data); `-LocalAgent` lists local agents on devices | Preview | Validated Dec 4, 2026; connector, maker-credential and MCP tool-annotation signals unit-tested only |
| `Get-AgentUsageReport.ps1` | Usage per tenant-built agent, plus a tenant-level count of spending policies | Preview | Validated Dec 4, 2026 |

```powershell
./tools/Get-AgentRiskTier.ps1 | Export-Csv -NoTypeInformation agent-risk.csv
./tools/Get-AgentUsageReport.ps1 | Export-Csv -NoTypeInformation agent-usage.csv
```

Permissions are named in each script's help. Local agents are listed separately because they don't join to catalog
packages. The usage script requests both package and spending-policy permissions when either is missing from
the current Graph sign-in. The tiers cover agents in the package catalog: an inventory agent with no matching
package isn't listed.

Two developer probes also live in `tools/`: `Get-PackageOpenQuestion.ps1` samples package-list differences and
owners; `Get-CopilotGovernanceSetting.ps1` exports Power Platform Copilot settings. The latter follows Resource
Graph continuation tokens and stops before export if the environment inventory is incomplete. Its delegated
permission is [`CopilotGovernance.Settings.Read`](https://learn.microsoft.com/power-platform/admin/programmability-permission-reference);
service-principal access remains unvalidated. These probes are not installed with the pack.

## Manual checks

Conditions that are real governance risks but can't be automated today because the Microsoft 365
admin center exposes them with no corresponding Graph API (confirmed 2026-11-06; see `docs/coverage-matrix.md`
G29). Resource-based spending policies ("Resources" scope → Specific resource/Resource collection,
in the Cost management dashboard) are a case where the Graph beta `spendingPolicy` type documents
only `allUsersSpendingPolicy` and `selectedGroupsSpendingPolicy` — review these by hand in the admin
center until Microsoft exposes a resource-scoped type. List the environments such a policy covers in
`AIGOV.M365ManagedSpendingEnvironments`, so `MP.AIGOV.1089` and `MP.AIGOV.1090` don't judge them by Power Platform
settings that no longer apply ([Copilot Studio spending](docs/how-spending-checks-work.md#copilot-studio-spending-resource-based-policies)):

| Check | Why it matters |
| --- | --- |
| A resource policy's scope is "All environments" | Starting with specific environments and expanding deliberately is the documented guidance; an all-environments resource policy removes that control. |
| A resource policy has no per-agent limit set | An unlimited per-agent limit defeats the purpose of a resource-scoped cap. |
| Agent adoption across the tenant | The pack has no check. The Copilot user usage report has no agent activity column (seen Dec 4, 2026; [report fields](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/reports/copilotreportroot-getmicrosoft365copilotusageuserdetail)), so `MP.AIGOV.1001` was removed. Review the [Copilot Agents usage report](https://learn.microsoft.com/microsoft-365/admin/activity-reports/microsoft-365-copilot-agents-new) in the admin center. No API for that report has been confirmed. |
| An agent is covered by more than one enabled resource policy | Overlapping resource policies don't combine — the highest per-agent/per-user limit wins, which can silently grant a higher effective limit than intended. |
| An identity policy has "Auto-apply new services" turned on without review | Enabled by default tenant-wide (Message Center MC1470425, Sept 2026); newly released UBB services and agents automatically inherit policy coverage unless an admin reviews and disables it per policy. |
| A synced Copilot connector is rolled out to everyone, or set so every user sees all content | Graph doesn't expose a connection's staged-rollout audience or its item access rules. Review under Copilot > Connectors > Your connections. |
| A tenant-built agent has no spending cap of its own | No API for resource-based policies. A read API for Power Platform agent limits exists ([resource thresholds](https://learn.microsoft.com/rest/api/power-platform/licensing/resource-threshold/get-all-resource-thresholds)), but its least-privileged permission isn't documented and which agent ID it returns isn't confirmed. A Microsoft 365 policy covering the agent [takes precedence](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-studio-costs#understand-policy-hierarchy) over it. |
| AI Builder credits | Not covered by resource-based spending policies at all — see [Usage-based billing and cost management for Copilot Credits](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-studio-costs). |

### Framework controls with no automated check yet

These come from CISA's draft SCuBA agent baseline (`MS.SI.*`), CISA/NSA *Careful Adoption of Agentic AI Services*,
and NIST AI RMF. They are either process controls, or settings with no API that Maester can read today
(see [`docs/coverage-matrix.md`](docs/coverage-matrix.md), section "Framework gap review (2026-11-18)").

| Check | Source | Why it's manual |
| --- | --- | --- |
| Publishing to public channels is blocked at the source | MS.SI.4.2, 13.3 | MP.AIGOV.1062 lists published agents on channels outside your approved list and MP.AIGOV.1057 flags no authentication. Neither reads the control that stops a maker from publishing to a channel |
| Agent knowledge sources carry the required protection | MS.SI.13.2 | MP.AIGOV.1065 covers public web search only. The inventory fields the pack reads don't show how other knowledge sources are protected |
| Power Platform data (DLP) policies cover the default environment and every agent environment and restrict connector combinations, and tenant isolation is on | MS.SI.13.5; SCuBA MS.POWERPLATFORM.1–3 | Azure Resource Graph's `PowerPlatformResources` table holds neither, and no `api.powerplatform.com` read for either was found. Microsoft's PowerShell cmdlets need a separate sign-in in Windows PowerShell. ScubaGear checks the SCuBA Power Platform baseline. See [the design note](docs/design-power-platform-connection.md) |
| Copilot Studio external threat detection is configured with error behavior "Block the query" | MS.SI.13.6 | Power Platform admin center setting with no documented read API |
| Pay-as-you-go billing isn't linked to agent environments | MS.SI.13.1 | CISA hasn't published the instructions; confirm what it means |
| Restricted Content Discovery is applied to unreviewed or high-risk SharePoint sites (Restricted SharePoint Search is retiring: no new enablement after July 31, 2026) | MS.SI.9.1, 9.3, 10.7 | Needs a per-site decision; read with `Get-SPOSite` / `Start-SPORestrictedContentDiscoverabilityReport` |
| Endpoint DLP covers third-party generative AI sites; unsanctioned AI apps are blocked in Defender for Cloud Apps | MS.SI.10.4 | Rule shape not verified |
| Retention covers Enterprise AI apps and Other AI apps, not only Microsoft Copilot experiences | MS.SI.11.5 | `MT.1176` covers Copilot and `MP.AIGOV.1091` flags Copilot retention left only on a legacy 'Teams chats and Copilot interactions' policy; app identifiers for the other locations aren't documented |
| A Communication Compliance policy covers AI interactions, with reviewers and a triage schedule | MS.SI.12.1, 12.2 | Location values not verified |
| Copilot Studio agent traffic goes through Global Secure Access, with web content filtering and prompt injection protection on the baseline profile | CISA agentic (input filtering, segmentation) | Prompt policy type not documented in Graph |
| DSPM for AI is on, its recommendations are completed or dismissed on record, and reports are reviewed on a schedule; AI interactions are findable in eDiscovery | MS.SI.11.1–11.3, 11.6 | No documented API |
| A data risk assessment was completed before turning on Copilot or agents | MS.SI.9.2; AI RMF MAP 1.1 | Process |
| Agent package requests in the Microsoft 365 admin center don't wait too long | Pack review | MP.AIGOV.1072 ages admin consent requests only. Microsoft documents a package request time (`requestedDateTime`) in the `beta` Package API, but it hasn't been confirmed on a live tenant |
| Agents are red-teamed in a sandbox before production; an incident response plan covers a compromised agent; a named owner decides which actions need human approval | CISA agentic; AI RMF MEASURE 2.7, MANAGE 2.4, GOVERN 2.1 | Process |
