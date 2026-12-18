Each channel an agent is published to is another way in. A custom website, an app or a third-party messaging channel can reach users outside your normal controls, and those channels are easier to expose by accident. The **MCP client** and **A2A client** channels (preview) expose an agent to outside apps as an MCP server or an A2A agent. Approve them only on purpose; `MP.AIGOV.1102` lists the client apps that were granted access to call agents through them.

In GCC and GCC High the inventory leaves out some agent types, and in DoD it has none, so the check doesn't pass there: with no findings it's skipped as a partial check. Set `Environment.Cloud` to `GCC` in your Maester config for a GCC tenant.

#### Remediation action

For each listed agent, confirm with the owner that the channel is needed. If it is, add the channel to the `AIGOV.ApprovedAgentChannels` setting. If not, remove it in Copilot Studio under **Channels**. To stop makers from using a channel at all, set **Agent access channels** (or a data policy for the channel's Copilot Studio connector) for the environment or environment group.

#### Related links

- [Configure data policies for agents](https://learn.microsoft.com/microsoft-copilot-studio/admin-data-loss-prevention)
- [Advanced connector policies](https://learn.microsoft.com/power-platform/admin/advanced-connector-policies)
- [Copilot Studio agent inventory](https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory)
- [Connect clients to your agent with the MCP and A2A channels](https://learn.microsoft.com/microsoft-copilot-studio/agents-experience/publication-channels-mcp-agent-to-agent)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1062)

<!--- Results --->
%TestResult%
