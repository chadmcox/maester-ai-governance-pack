A published Copilot Studio agent with authentication set to **No authentication** answers anyone who can reach one of its channels. If it has tools or knowledge connected, it can expose data or act without knowing who is asking.

#### Remediation action

In Copilot Studio, open the agent, then **Settings** > **Security** > **Authentication**, and select **Authenticate with Microsoft** (or manual authentication with an OAuth 2.0 provider). Publish the agent again, because the inventory shows the published version. Where public access is intended, keep the agent free of tools and knowledge that return internal data, and record the exception.

#### Related links

- [Configure user authentication in Copilot Studio](https://learn.microsoft.com/microsoft-copilot-studio/configuration-end-user-authentication)
- [Copilot Studio agent inventory](https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory)
- [Power Platform inventory API](https://learn.microsoft.com/power-platform/admin/inventory-api)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1057)

<!--- Results --->
%TestResult%
