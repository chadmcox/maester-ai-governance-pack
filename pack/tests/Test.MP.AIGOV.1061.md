An agent whose owner has left or whose account is disabled has nobody to fix its settings, review its access or answer for what it does. It keeps running with the access it had.

In GCC and GCC High the inventory leaves out some agent types, and in DoD it has none, so the check doesn't pass there: with no findings it's skipped as a partial check. Set `Environment.Cloud` to `GCC` in your Maester config for a GCC tenant.

#### Remediation action

Reassign each listed agent to an active owner. In the Microsoft 365 admin center, go to **Agents** > **All agents**, select the agent and choose **Assign new owner**, or call the Power Platform API reassign operation (needs the `CopilotStudio.AdminActions.Invoke` scope and an admin role). If the agent is no longer needed, delete it or quarantine it first.

#### Related links

- [Reassign ownership of orphaned agents with the Power Platform API](https://learn.microsoft.com/microsoft-copilot-studio/admin-api-reassign-ownership-orphaned-agent)
- [Governance and lifecycle actions for agents](https://learn.microsoft.com/microsoft-agent-365/admin/agent-actions)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1061)

<!--- Results --->
%TestResult%
