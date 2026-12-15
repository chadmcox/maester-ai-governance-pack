In a Foundry project, a developer can create hosted container agents, attach any tool and connect any MCP server unless something limits it. These Azure Policy built-ins limit which agent kinds can be created and which tool types, MCP endpoints and connectors an agent may use. Without one assigned, the only control is trust in each developer.

#### Remediation action

In Azure Policy, assign one or more of **[Preview]: Microsoft Foundry agents should only use allowed agent kinds**, **...should not use denied agent kinds** and **Microsoft Foundry agents and toolboxes should only use approved tools** at the subscription or a management group. Assign at the Foundry account scope where you can: Microsoft notes that each assignment can evaluate only a limited number of agents. Start with **Audit**, fill in the allowed or denied values (an empty denied list restricts nothing), review the report, then move to **Deny**. Policy changes can take up to 30 minutes to apply.

#### Related links

- [Govern agent kinds and hosted agent container images](https://learn.microsoft.com/azure/foundry/how-to/agent-deployment-policy)
- [Govern tools in Microsoft Foundry](https://learn.microsoft.com/azure/foundry/control-plane/govern-tools)
- [Azure Policy built-in definitions for Foundry Tools](https://learn.microsoft.com/azure/ai-services/policy-reference#foundry-tools)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1084)

<!--- Results --->
%TestResult%
