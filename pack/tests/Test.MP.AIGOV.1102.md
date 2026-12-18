The **MCP client** and **A2A client** channels (preview) expose a published Copilot Studio agent to apps outside Copilot Studio, such as IDEs, developer tools and other agents. A client app that holds the `MCS.InvokeAsMCP` or `MCS.InvokeAsA2A` permission can send requests to your agents on behalf of each user who signs in to it. Copilot Studio still checks that the user has access to the agent, but what the client does with the answers is outside your agent's control. Only client apps you've reviewed should hold these grants.

#### Remediation action

1. Review each client app in the result: who owns it, which users signed in to it, and why it needs to call your agents.
2. Add the app IDs you approve to the `AIGOV.ApprovedAgentProtocolClients` setting.
3. For the rest, in the Microsoft Entra admin center go to **Enterprise applications**, open the client app, and revoke its permissions under **Permissions**, or delete the app.
4. To stop users from consenting to new client apps on their own, review your user consent settings.

#### Related links

- [Connect clients to your agent with the MCP and A2A channels](https://learn.microsoft.com/microsoft-copilot-studio/agents-experience/publication-channels-mcp-agent-to-agent)
- [List oauth2PermissionGrants](https://learn.microsoft.com/graph/api/oauth2permissiongrant-list?view=graph-rest-1.0)
- [Configure how users consent to applications](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-user-consent)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1102)

<!--- Results --->
%TestResult%
