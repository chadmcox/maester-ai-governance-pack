# Manual controls for Copilot Studio and agent governance

These practices matter but Maester can't measure them from configuration, or the setting has no API Maester can read. Review them on a schedule (for example quarterly) and keep a note of who checked and when. Source labels: **MS** is Microsoft documentation, **Industry** is a published framework, **Rec** is my recommendation.

## Environment and data controls (MS)

| Practice | Why it isn't a test | Where to check |
|---|---|---|
| Data policies and advanced connector policies block risky connectors and knowledge sources | Data policies: no read through Resource Graph or `api.powerplatform.com` was found. Advanced connector policies: a read is documented, no check is built yet ([design note](design-power-platform-connection.md)) | Power Platform admin center > Policies > [Data policies](https://learn.microsoft.com/power-platform/admin/wp-data-loss-prevention) |
| Managed Environment sharing limits for agents | Not in the inventory | [Managed Environments](https://learn.microsoft.com/power-platform/admin/managed-environment-overview) |
| Environment access by Entra security group, not open to everyone | Needs Dataverse access per environment | Environment settings |
| Three-stage ALM (dev, test, production) with pipelines | 1063 only checks the result in Production | [Copilot Studio guidance](https://learn.microsoft.com/microsoft-copilot-studio/guidance/manage-checklist) |
| Network isolation (IP firewall, virtual network) for sensitive environments | Not in the inventory | Environment settings |
| Secrets in Key Vault, not in agent definitions | Can't inspect agent content | Maker review |
| Application Insights telemetry for production agents, preferably environment-level export (preview, managed environments only) | No documented API reads the export setting | Agent settings, or Power Platform admin center data export ([telemetry overview](https://learn.microsoft.com/microsoft-copilot-studio/telemetry-overview)) |

## Copilot cost controls (MS)

`MP.AIGOV.1088`–`1090` check licenses, environment caps and Azure budgets. These parts of Microsoft's guidance have no read API:

| Practice | Why it isn't a test | Where to check |
|---|---|---|
| A monthly limit with **Stop usage** on agents in exploration and test environments | No documented API reads agent limits; entitlement insight returns consumption only | Power Platform admin center > Licensing > Copilot Studio > Manage Agents ([guidance](https://learn.microsoft.com/microsoft-copilot-studio/guidance/govern-credit-consumption#apply-agent-level-limits)) |
| Every environment classified as exploration, test or production, with an accountable cost owner | Business context, not configuration | Your environment register |
| Only Power Platform admins can allocate add-on capacity | The tenant setting read hasn't been confirmed | Power Platform admin center > Settings > Tenant settings > Add-on capacity assignments ([Capacity add-ons](https://learn.microsoft.com/power-platform/admin/capacity-add-on#control-who-can-allocate-add-on-capacity)) |
| Monthly showback of Copilot Credit use by group and agent | A process, not a setting | Microsoft 365 admin center > Copilot > Cost Management > Consumption ([Monitor Copilot Credit spending](https://learn.microsoft.com/copilot/implement/usage-based-billing-copilot-credits-monitor-spending)) |

## Copilot spending policy practices (Rec)

FinOps practices for Microsoft 365 Copilot spending policies, from field experience with customer tenants. Each row says
which check covers it. Where the API can't show it, the row is a manual control: review it monthly and record who checked.

**Scope and structure**

| Practice | Covered by | Notes |
|---|---|---|
| Give access to targeted groups, not everyone at once, and grow by adding groups as they prove value. Group-targeted policies have seen about three times the use per person of all-users ones | `MP.AIGOV.1025` (all-users policy with no per-user cap, High), `MP.AIGOV.1027` (security groups) | Manual: whether access grew in steps. An all-users policy with a cap isn't failed, because Microsoft tells admins to activate the default one |
| Use a small set of standard tiers (for example Light, Standard and Power, each with a set per-user allowance) | `MP.AIGOV.1094` (more than `AIGOV.MaxSpendingPolicies`), `MP.AIGOV.1015` (overlapping tiers) | Manual: that the tiers and allowances are written down |
| Map policies to security groups and cost centers, for showback or chargeback | `MP.AIGOV.1014`, `MP.AIGOV.1027` (owned, described security groups) | Manual: no API holds a cost center. Record it in the group description |
| Name policies by purpose, tier, allowance and owner | `MP.AIGOV.1094` (generic names; your convention in `AIGOV.SpendingPolicyNamePatterns`) | Names allow only letters, digits and spaces (10 to 64 characters), so use **Cowork Standard 20K Finance**, not dashes |
| Consolidate past about 10 to 15 policies | `MP.AIGOV.1094` (`AIGOV.MaxSpendingPolicies`, default 15) | |

**Services covered**

| Practice | Covered by | Notes |
|---|---|---|
| Decide which services each policy covers; don't just accept the defaults | Manual | `serviceSettings` shows each service's state, not whether someone chose it |
| Turn off **Auto-apply new services** on governed tiers, so new services and agents are reviewed first | Manual | On by default (MC1470425). No API returns the setting. Admin center > Copilot > Cost management > Configuration, per policy |
| Keep agent and developer services (code tools; Copilot Studio environments in resource policies) in their own policies | `MP.AIGOV.1094` (`AIGOV.SeparateSpendingServices`, default `code`) | Resource policies have no API; see the manual checks in the README |

**Limits and budgets**

| Practice | Covered by | Notes |
|---|---|---|
| Set a per-user cap as standard practice. Capped policies haven't been seen to use less per person, so caps protect without slowing adoption | `MP.AIGOV.1025` (no per-user limit), `MP.AIGOV.1013` (no period limit) | |
| Size limits to forecast use, not worst case: start at about twice expected monthly use and adjust monthly | `MP.AIGOV.1095` (limit above `AIGOV.MaxLimitToUseRatio` times use, default 3) | |
| Alert at 50%, 80% and 100% of each policy limit | `MP.AIGOV.1026` (`AIGOV.SpendingAlertPercentages`), `MP.AIGOV.1090` (Azure budget alerts for pay-as-you-go) | |
| Run an exception ("approved power user") tier with a request-and-approve process, instead of raising limits for everyone | Manual | Consider an access package for the exception tier's group, so membership is requested, approved and reviewed (`MP.AIGOV.1070` checks access reviews on agent groups) |

**Payment model**

| Practice | Covered by | Notes |
|---|---|---|
| Decide on purpose how prepaid credits and pay-as-you-go work together. Prepaid is used first and pay-as-you-go takes over; forecast pay-as-you-go as a variable cost | `MP.AIGOV.1025` (billing method not set), `MP.AIGOV.1090` (Azure budget on pay-as-you-go) | Manual: the forecast |
| Raising a policy limit doesn't add prepaid credits. When they run out, buy more or turn on pay-as-you-go to avoid blocked users | Manual | Watch prepaid balance in Cost management > Consumption |

**Hygiene and operations**

| Practice | Covered by | Notes |
|---|---|---|
| Review idle policies monthly; retire them or enable their users | `MP.AIGOV.1095` (no use by the policy's groups in `AIGOV.SpendingUsageDays`) | All-users policies can't be tied to a group's use, and a group missing from the usage report is unknown, not idle; review both in the dashboard |
| Close pilots on a set end date | `MP.AIGOV.1094` (pilot, trial or POC older than `AIGOV.MaxPilotPolicyDays`) | Only names that say pilot, trial or POC are recognized |
| Give each policy an owner and keep a change log | `MP.AIGOV.1014` (group owners), `MP.AIGOV.1026` (alert recipients) | Manual: the admin center keeps no audit log of spending policy changes. `lastModifiedBy` and `lastModifiedDateTime` show only the latest change |
| Review spend against limits monthly by tier and business unit, and resize to the trend | `MP.AIGOV.1095` (one point in time) | Manual: the monthly review itself |

**By maturity**

| Stage | What good looks like | Checks to watch |
|---|---|---|
| Early | One targeted policy, a per-user cap, services chosen on purpose, alerts on | `1025`, `1013`, `1026` |
| Scaling | Pilots consolidated into standard tiers, plus an exception process | `1094`, `1015`, `1095` |
| Mature | Chargeback by cost center, monthly forecast-versus-actual reviews, quarterly resizing of tiers | `1095` plus the manual rows above |

## Kill switch and incident response (Industry)

NIST, CISA and NSA published ten voluntary practices for rogue-agent incidents on Oct 16, 2026, and the six-agency
*Careful Adoption of Agentic AI Services* guidance (Apr 30, 2026) asks for the ability to stop an agent quickly.
Confirm at least once a quarter:

1. Someone is named who can quarantine or disable an agent, and they hold the admin role for it.
2. You have run a quarantine and a reassign of an orphaned agent on a test agent (MS: [orphaned agent API](https://learn.microsoft.com/microsoft-copilot-studio/admin-api-reassign-ownership-orphaned-agent)).
3. Purview audit and Entra sign-in logs for agent identities are on and kept long enough to investigate (see the audit retention check).
4. The incident runbook says how to find what an agent touched, using its identity as the key.

## OWASP ASI06 to ASI08 (Industry)

Memory and context poisoning, insecure agent-to-agent communication, and cascading failures show up in design and
behavior, not in configuration. Cover them in a design review of each agent that has write access or talks to other
agents, and record the result next to the agent's owner.
