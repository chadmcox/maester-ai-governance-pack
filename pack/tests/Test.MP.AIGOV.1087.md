An owner is the person accountable for an agent or tool package: they keep it up to date, answer for what it does and retire it. When every owner has left or been disabled, the package keeps working for the users who can reach it, but nobody reviews its instructions, knowledge or tools.

Shared agents become ownerless when the user who made them is deleted. This check also counts owners whose account is disabled but not yet deleted, which the admin center doesn't show as ownerless.

An empty owner list counts only on custom and shared packages. Other tenant-built packages, such as `lob` packages, have returned no owners on a test tenant, and Microsoft doesn't document that package type, so the result names them without counting them as findings.

#### Remediation action

In the Microsoft 365 admin center, go to **Agents** > **All agents** > **Registry** and select **Agents without owners**. For each package, assign a new owner, or block or delete it if no one needs it. For MCP server and skill packages, use **Agents** > **Tools**. Add a second owner to packages that have only one.

#### Related links

- [Agents without owners in the agent registry](https://learn.microsoft.com/microsoft-agent-365/admin/agent-registry-overview#agents-without-owners)
- [Governance and lifecycle actions for agents](https://learn.microsoft.com/microsoft-agent-365/admin/agent-actions)
- [Get Copilot package details](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/copilotpackagedetail-get)
- [copilotPackage resource type](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1087)

<!--- Results --->
%TestResult%
