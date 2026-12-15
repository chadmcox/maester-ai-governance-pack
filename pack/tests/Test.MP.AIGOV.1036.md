A sponsor is the person accountable for an agent's purpose. When every sponsor has left or been disabled, nobody reviews the agent, approves its access or retires it, but it keeps working with its permissions.

A sponsor whose account state Graph doesn't return is treated as unknown, so the check skips as partial instead of passing.

#### Remediation action

Assign an active sponsor to each agent identity, or disable it. To stop this recurring, add the *Transfer agent
identity sponsorships to manager* task to your mover and leaver Lifecycle Workflows.

Reading agent identity sponsors needs `AgentIdentity.ReadWrite.All`, a write permission the pack doesn't request. See [Permissions for Agent ID reads](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#agent-id-permissions).

#### Related links

- [Owners, sponsors and managers in Microsoft Entra Agent ID](https://learn.microsoft.com/entra/agent-id/agent-owners-sponsors-managers)
- [Agent identity sponsor tasks in Lifecycle Workflows](https://learn.microsoft.com/entra/id-governance/agent-sponsor-tasks)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1036)

<!--- Results --->
%TestResult%
