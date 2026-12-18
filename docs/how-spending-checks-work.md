# How the spending policy practice checks work

Companion to [how-checks-work.md](how-checks-work.md) for the spending policy practices added on Dec 16, 2026. It covers
the two new checks and the rules added to two existing ones, and how the spending checks treat Copilot Studio
resource-based policies (Dec 18, 2026). Which practice each check covers, and which practices stay
manual, is in [manual-controls.md](manual-controls.md#copilot-spending-policy-practices-rec).

## Copilot Studio spending (resource-based policies)

**Added Dec 18, 2026.** Microsoft now lets admins manage Copilot Studio spending in the Microsoft 365 admin center
(**Copilot** > **Cost Management**) with a *resource-based* spending policy
([Manage Copilot Studio costs in the Microsoft 365 admin center](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-studio-costs)).
In short:

- **Scope.** Policy scope **Resources**: **Specific resource** covers agents you pick; **Resource collection** covers
  the environments you pick, or **All environments**, which also takes in environments created later. Learn
  recommends starting with specific environments.
- **Limits.** A monthly limit or no limit, an optional per-agent limit, alert thresholds and recipients, and an
  optional billing-method override.
- **Power Platform settings stop applying.** For an environment or agent a resource-based policy covers, its Power
  Platform admin center capacity allocations and linked billing plans no longer apply; the Microsoft 365 policy takes
  precedence. Remove the environment or delete the policy and the Power Platform settings apply again on their own.
- **Precedence.** A resource-based policy wins over a user's identity-based policy. When several policies of the same
  type apply, the one with the highest per-agent or per-user limit applies; limits aren't added together, and an agent
  that reaches its limit doesn't fall back to the user's identity-based policy.
- **Not covered.** AI Builder features and their credits. Learn says not to move environments or agents that use AI
  Builder to these policies.
- **No conversion.** An identity-based policy can't be turned into a resource-based one; create a new policy.

**What the pack can read.** The Graph (beta) Cost Management API documents only two concrete
[spendingPolicy](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicy)
types, `allUsersSpendingPolicy` and `selectedGroupsSpendingPolicy`, both identity-based. The list is polymorphic by
`@odata.type`. Resource-based policies aren't documented in the API: there's no type, no environment or agent list
and no per-agent limit property. So the pack can't tell which environments a resource-based policy covers, or what
its limits and alerts are. Those stay [manual controls](manual-controls.md#copilot-studio-resource-based-spending-policies-rec).

**Policies of an undocumented type.** Every check that reads the spending policy list uses the shared helper
`Get-AIGovSpendingPolicyKind`. A policy whose `@odata.type` is neither documented type is treated as a possible
resource-based policy:

- Rules about users and groups (per-user cap, linked groups, group owners, overlapping audiences, idle groups, group
  members) don't judge it and don't count it as covering anyone: `MP.AIGOV.1014`, `1015`, `1025` (except its status
  rule), `1027`, `1032` and `1095`.
- Rules that apply to any policy still judge it when the property they need is returned: the period limit
  (`MP.AIGOV.1013`), status (`1025`), alerts (`1026`), names, sprawl, pilots and services (`1094`) and pay-as-you-go
  billing (`1090`). When the property is missing, the result lists the policy as "not judged: policy type ... isn't
  documented in the Graph API (possibly a Copilot Studio resource-based policy)".
- A check never passes when such policies are the only ones it could have judged: it skips as partial.

**The setting.** `AIGOV.M365ManagedSpendingEnvironments` (default empty) lists environment IDs or display names,
wildcards allowed (the same matching as `AIGOV.ApprovedTenantPoolEnvironments`), whose Copilot Studio spending a
resource-based policy manages. The single value `*` means you have an **All environments** policy.

**How `MP.AIGOV.1089` and `MP.AIGOV.1090` treat environments**

| Situation | `MP.AIGOV.1089` (tenant-pool draw) | `MP.AIGOV.1090` (Azure budget on pay-as-you-go) |
| --- | --- | --- |
| Environment in the setting | Not judged by Power Platform allocations; listed as managed in the Microsoft 365 admin center, with a reminder to confirm the policy has a monthly limit, a per-agent limit and alerts | A Power Platform billing policy whose linked environments are all in the setting isn't judged and is listed. One that still bills other environments is judged |
| Setting is `*` | Skips (Custom): no environment is judged by Power Platform settings | Power Platform billing policies aren't read; spending policies are still judged, and a clean result skips (Custom) instead of passing |
| Every environment with agents is in the setting | Skips (Custom) | Skips (Custom) when no other billing target was judged |
| Spending policy list holds an undocumented type | Names it as a possible resource-based policy. Findings stay findings, with a note that such a policy might cover them and that covered environments belong in the setting | The same note next to Power Platform findings |
| Spending policy list can't be read | Current behaviour, plus one sentence that Power Platform settings don't apply to environments a resource-based policy covers | The same |

`MP.AIGOV.1090` reads the environments linked to each enabled Power Platform billing policy
([List Billing Policy Environments](https://learn.microsoft.com/rest/api/power-platform/licensing/billing-policy-environment/list-billing-policy-environments))
only when the setting is set. That API returns environment IDs; names in the setting are matched through the Power
Platform inventory in Azure Resource Graph when it can be read, and otherwise only IDs match (the result says so).

**Why the pack keeps Copilot Studio apart.** This pack's FinOps practice is to keep agent and developer services in
their own policies, separate from productivity policies, so their cost can be tracked and capped on its own. Copilot
Studio isn't governed through a `serviceId` in an identity-based policy: a resource-based policy governs it by
environment or agent. A resource-based policy therefore meets "keep Copilot Studio in its own policy" by design, and
`MP.AIGOV.1094` doesn't fail one for having no `serviceSettings`.

**Limits.** Unit tested only. A live run should confirm what `@odata.type` a resource-based policy returns from
`GET /beta/copilot/costManagement/spendingPolicies` (if it's listed at all), and whether it returns its environments.

<a id="mp-aigov-1025-per-user-cap"></a>

## MP.AIGOV.1025: new rule for per-user limits

| Severity | Condition |
| --- | --- |
| Medium | An enabled group-scoped policy has no per-user limit. |

**Changed Dec 16, 2026:** an enabled group-scoped policy with no per-user limit now fails Medium. A per-user cap should be standard on every tier: it stops one person or agent from using the whole policy limit, and capped policies haven't been seen to use less per person. Before, only an all-users policy with no per-user limit was reported. Unit tested only.

The other rules are in [how-checks-work.md](how-checks-work.md#mp-aigov-1025).

<a id="mp-aigov-1026-alert-levels"></a>

## MP.AIGOV.1026: new rule for alert levels

| Severity | Condition |
| --- | --- |
| Low | The thresholds miss a level in `AIGOV.SpendingAlertPercentages` (default 50, 80 and 100 percent of the period limit). |

**Changed Dec 16, 2026:** alerts should warn in steps before users are blocked. A [percentage threshold](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/percentagecostmanagementalertthreshold) (`value` 1 to 100) is compared directly, within one percentage point. A threshold in credits (`absoluteCostManagementAlertThreshold`) is converted with the policy's `periodLimit`; one that can't be converted (no period limit) leaves the check partial instead of failing. An empty setting turns the rule off. Unit tested only; a live run should confirm the threshold `@odata.type` values.

The other rules are in [how-checks-work.md](how-checks-work.md#mp-aigov-1026).

<a id="mp-aigov-1094"></a>

## MP.AIGOV.1094: Spending policies should be a small set of named tiers that keep agent services separate

> [!NOTE]
> **Not yet validated** against a live tenant. Unit-tested only (Pester, mocked data). A live run should confirm the service IDs returned by `serviceSettings` for agent and developer services; only `cowork`, `code` and `workIQ` are confirmed in Microsoft's documentation or earlier runs.

**Reads**

| What | Call | Documentation |
|---|---|---|
| Spending policies | `GET /beta/copilot/costManagement/spendingPolicies` (`displayName`, `status`, `createdDateTime`) | [spendingPolicy](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicy) |
| Services each enabled policy governs | `GET /beta/copilot/costManagement/spendingPolicies/{id}/serviceSettings` (`serviceId`, `state`) | [spendingPolicyServiceSetting](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicyservicesetting) |

**Rules**

| Severity | Condition |
| --- | --- |
| Medium | An enabled policy governs a service in `AIGOV.SeparateSpendingServices` (default `code`) together with any other enabled service. |
| Medium | An enabled policy governs a service whose ID matches no entry in `AIGOV.ApprovedSpendingServices` (default `cowork`, `workIQ` and `code`; wildcards allowed; empty turns the rule off). |
| Low | There are more than `AIGOV.MaxSpendingPolicies` policies (default 15). Disabled policies count: they still need review. |
| Low | A policy name is generic or a placeholder: the shared unclear-name rule (`Test-AIGovUnclearName`) or `AIGOV.PlaceholderNamePatterns`. |
| Low | `AIGOV.SpendingPolicyNamePatterns` is set and a name matches none of its patterns. |
| Low | An enabled policy whose name contains pilot, trial, POC or proof of concept was created more than `AIGOV.MaxPilotPolicyDays` ago (default 90; 0 turns this off). |

A policy whose services or creation date can't be read, or that returns no enabled service, leaves the check partial: it never passes.

**Changed Dec 18, 2026 (issue #66):** the services each enabled policy governs (`serviceSettings` with `state` `enabled`) are now compared with an approved list. Microsoft says that with **Auto-apply new services** on, which is the default, newly supported services and agents are added to the policy as they become available, and that when it's off, admins must review and add them ([Managing AI experiences enabled by usage-based billing](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits#select-agents-and-services)). The services a policy covers are the ones its users can access and spend credits on. The toggle has no read API, but a service it added shows up in `serviceSettings`, so this rule finds the effect: any enabled service you haven't approved. The default list holds the three service IDs confirmed in Microsoft's documentation or earlier live runs; Microsoft's list of [services managed by usage-based billing](https://learn.microsoft.com/copilot/plan/usage-based-billing-overview-copilot-credits#services-managed-by-usage-based-billing) is longer, but their service IDs aren't documented, so a tenant that uses others adds them after review. `serviceSettings` is now read when either `AIGOV.SeparateSpendingServices` or `AIGOV.ApprovedSpendingServices` is set. Unit tested only.

**Changed Dec 18, 2026:** a policy whose `@odata.type` isn't one of the two documented identity-based types (possibly a Copilot Studio resource-based policy) is still judged by every rule whose property it returns. When it returns no enabled service, no creation date or no name, that rule is listed as not judged for it instead of failing or making the check partial. A resource-based policy with no `serviceSettings` isn't failed by `AIGOV.ApprovedSpendingServices` or `AIGOV.SeparateSpendingServices`: Copilot Studio is governed by environment or agent in a resource-based policy, not by a `serviceId`, so such a policy already keeps it apart from productivity policies. When undocumented types are the only policies and nothing is found, the check skips as partial. See [Copilot Studio spending](#copilot-studio-spending-resource-based-policies). Unit tested only.

The check declares no fixed severity: a result takes its highest finding (issue #174, see [Shared rules used by several checks](how-checks-work.md#shared-rules-used-by-several-checks)).

**Why:** a few standard tiers are easier to govern, forecast and charge back than one policy per team or pilot, and agent and developer services in their own policy can be tracked and capped on their own (this pack's recommendation from field experience; see [manual controls](manual-controls.md#copilot-spending-policy-practices-rec)). Microsoft allows only letters, digits and spaces in a policy name, 10 to 64 characters ([spendingPolicy](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicy)), so a convention such as **Cowork Standard 20K Finance** fits and one with dashes doesn't.

**Permissions:** `CopilotCostManagement-Policy.Read.All`.

**Limits**

- **Auto-apply new services** has no read API, so the toggle stays a manual control; the approved-services rule finds services it added.
- Only names recognize a pilot. A pilot named like a tier isn't found.
- **Maester core overlap:** none (see the search under `MP.AIGOV.1088`).

<a id="mp-aigov-1095"></a>

## MP.AIGOV.1095: Spending policies should be in use, with limits sized to actual use

> [!NOTE]
> **Partly validated** against a live tenant. A live run ([#167](https://github.com/chadmcox/maester-ai-governance-pack/issues/167)) showed that the group usage report lists only groups with represented usage, so a missing group is treated as unknown, not idle. The `unit` returned on `periodLimit` and an explicit zero-use row are still unconfirmed live.

**Reads**

| What | Call | Documentation |
|---|---|---|
| Enabled group-scoped spending policies | `GET /beta/copilot/costManagement/spendingPolicies` (`status`, `periodLimit`, `createdDateTime`) | [spendingPolicy](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicy) |
| Groups linked to each policy | `GET .../spendingPolicies/{id}/microsoft.graph.selectedGroupsSpendingPolicy/assignedGroups` | [List assignedGroups](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/selectedgroupsspendingpolicy-list-assignedgroups) |
| Daily Copilot Credit use per group | `GET /beta/copilot/costManagement/usageReports/groupUsageRecords?startDate={day}&endDate={day+1}&$top=100`, one call per completed UTC day in `AIGOV.SpendingUsageDays` (default 30), following every `@odata.nextLink` | [List group usage records](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/costmanagementgroupusagerecord-list) |

**Rules**

| Severity | Condition |
| --- | --- |
| Low | Every one of the policy's groups has rows in the report, and they total zero Copilot Credits in the window. Policies created during the window aren't judged yet. |
| Low | The policy's period limit is more than `AIGOV.MaxLimitToUseRatio` (default 3) times its groups' use, scaled to 30 days. 0 turns this off. |
| Not judged | At least one of the policy's groups has no row in the report for the window. The policy is named in the result. |

The group report counts all Copilot Credits the group's members used, not only use under this policy, so the group figure is never below the policy's own use. Both rules are therefore conservative. Limits and use are compared only when both are in credits.

The report leaves out groups with no represented usage: a keyed read for such a group returns `404 usageDataUnavailable`, and Microsoft says that isn't proof of zero consumption. A group with no row is therefore unknown, not zero. A policy with such a group is neither called idle nor judged oversized (its unknown use could raise the total); it's named, and the check is partial when nothing else is found. Check those policies in the Cost management dashboard.

**Changed Dec 18, 2026:** enabled policies whose `@odata.type` isn't one of the two documented types (possibly Copilot Studio resource-based policies) have no documented groups. They aren't judged and are listed; when they're the only enabled policies, the check skips as partial instead of passing. See [Copilot Studio spending](#copilot-studio-spending-resource-based-policies). Unit tested only.

Skips as not authorized on a 403, and with an error when no day can be read. Skips as partial when a day or a policy's groups can't be read, or a policy's group has no row in the report, and nothing else is found, and when the report returns no rows on any day, because no use and missing data can't then be told apart (Microsoft: a `503 sourceUnavailable` must not be read as zero use). All-users policies can't be tied to a group and are counted, not judged.

**Why:** idle policies still need review, and a limit far above real use makes budgets hard to read and forecasts meaningless. Start at about twice expected monthly use and adjust monthly (this pack's recommendation from field experience; see [manual controls](manual-controls.md#copilot-spending-policy-practices-rec)).

**Permissions:** `CopilotCostManagement-Policy.Read.All`, `CopilotCostManagement-Assignment.Read.All` and `CopilotCostManagement-UserData.Read.All` (or `CopilotCostManagement.Read.All`) for the group usage report ([usage reports overview](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/usage-reports-overview)).

**Limits**

- The window is up to 31 one-day calls, each paged at 100 groups.
- Use by people in more than one policy's group counts toward each group.
- **Maester core overlap:** none (see the search under `MP.AIGOV.1088`).
