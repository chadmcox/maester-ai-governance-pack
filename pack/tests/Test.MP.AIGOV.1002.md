You blocked this package for a reason, but a pending request means a user is still waiting for it and an admin could still approve it by mistake. Clearing the request closes the loop so a blocked agent can't be let back in through the request queue.

The check reads the pending request queue twice: once for agents, and once filtered to `AgentConnectors` for tool-only MCP server packages.

#### Remediation action

Cancel or deny the pending request for every blocked package found, and confirm with the requester
why they were still able to request an install that was already blocked.

#### Related links

- [List Copilot packages](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackages-list)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1002)

<!--- Results --->
%TestResult%
