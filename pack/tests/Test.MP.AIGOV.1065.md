An agent that answers from the public web can repeat content you don't control, and what users type is sent out to a search service. For an internal agent that is meant to answer only from company content, that is usually unintended.

In GCC and GCC High the inventory leaves out some agent types, and in DoD it has none, so the check doesn't pass there: with no findings it's skipped as a partial check. Set `Environment.Cloud` to `GCC` in your Maester config for a GCC tenant.

With no findings, an unapproved published agent with no web search value makes the check skip as a partial check.

#### Remediation action

For each listed agent, open **Knowledge** in Copilot Studio and turn off **Web search** unless the agent is meant to use it. If it is meant to, add its **Agent ID** from the result to `AIGOV.ApprovedWebSearchAgents` in `maester-config.json`. To stop the capability for a whole environment, an administrator can turn off the public data source (Bing) for it in the Power Platform admin center.

#### Related links

- [Copilot Studio agent inventory](https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory)
- [Implement a zoned governance strategy](https://learn.microsoft.com/microsoft-copilot-studio/guidance/sec-gov-phase2)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1065)

<!--- Results --->
%TestResult%
