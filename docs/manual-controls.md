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
