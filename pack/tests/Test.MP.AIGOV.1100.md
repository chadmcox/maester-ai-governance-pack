Microsoft classifies each agent package in the Copilot catalog. The Agent 365 registry describes unmanaged agents as created or managed outside Agent 365, without its risk protection and observability. An unmanaged agent that every user can reach, or that is deployed to everyone, puts that gap in front of the whole organization. This check lists the packages classified as `Unmanaged` that are available or deployed tenant-wide.

#### Remediation action

For each package listed:

1. In the Microsoft 365 admin center, go to **Agents** > **All agents** > **Registry** and open the agent.
2. Confirm who owns it and whether it is still needed.
3. Limit availability and deployment to a reviewed group, or block it.
4. Where the platform supports it, bring the agent under Agent 365 management so it gets risk protection and observability.

`MP.AIGOV.1007` lists every tenant-wide custom or external package. Start with the ones this check lists.

#### Related links

- [copilotPackage resource type](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage)
- [Manage agent registry in Microsoft 365 admin center](https://learn.microsoft.com/microsoft-agent-365/admin/agent-registry-overview#agent-registry-summary)
- [List packages](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1100)

<!--- Results --->
%TestResult%
