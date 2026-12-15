When a Copilot Studio agent's tool uses the maker's connection, every user who talks to the agent acts with the maker's access. A user who cannot open a SharePoint site or a database can still read it through the agent.

In GCC and GCC High the inventory leaves out some agent types, and in DoD it has none, so the check doesn't pass there: with no findings it's skipped as a partial check. Set `Environment.Cloud` to `GCC` in your Maester config for a GCC tenant.

An operation is listed when `connectionIdSharedByMaker` is set or `connectionProvider` is anything other than `User` or `End user`. With no findings, the check is skipped as a partial check when an enabled operation has neither value, or when the inventory lists fewer operations than `capabilitiesCounts` says are configured.

#### Remediation action

For each listed agent, open **Tools**, select the connector operation and change **Authentication** to **User credentials** so each user signs in with their own access. Where a shared connection is needed, use a dedicated service account with the least access the agent needs, and keep a record of who approved it. Managed environments can also limit who can share connections.

#### Related links

- [Copilot Studio agent inventory: connector properties](https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory#connector-properties)
- [Configure end-user authentication for connector tools](https://learn.microsoft.com/microsoft-copilot-studio/advanced-connectors)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1059)

<!--- Results --->
%TestResult%
