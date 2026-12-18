# How the spending policy practice checks work

Companion to [how-checks-work.md](how-checks-work.md) for the spending policy practices added on Dec 16, 2026. It covers
the two new checks and the rules added to two existing ones. Which practice each check covers, and which practices stay
manual, is in [manual-controls.md](manual-controls.md#copilot-spending-policy-practices-rec).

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

Skips as not authorized on a 403, and with an error when no day can be read. Skips as partial when a day or a policy's groups can't be read, or a policy's group has no row in the report, and nothing else is found, and when the report returns no rows on any day, because no use and missing data can't then be told apart (Microsoft: a `503 sourceUnavailable` must not be read as zero use). All-users policies can't be tied to a group and are counted, not judged.

**Why:** idle policies still need review, and a limit far above real use makes budgets hard to read and forecasts meaningless. Start at about twice expected monthly use and adjust monthly (this pack's recommendation from field experience; see [manual controls](manual-controls.md#copilot-spending-policy-practices-rec)).

**Permissions:** `CopilotCostManagement-Policy.Read.All`, `CopilotCostManagement-Assignment.Read.All` and `CopilotCostManagement-UserData.Read.All` (or `CopilotCostManagement.Read.All`) for the group usage report ([usage reports overview](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/usage-reports-overview)).

**Limits**

- The window is up to 31 one-day calls, each paged at 100 groups.
- Use by people in more than one policy's group counts toward each group.
- **Maester core overlap:** none (see the search under `MP.AIGOV.1088`).
