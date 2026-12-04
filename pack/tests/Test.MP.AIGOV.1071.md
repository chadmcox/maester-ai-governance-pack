Switching an agent off doesn't remove what it was given. If someone turns it back on, or one of its credentials is used, the old access is still there.

#### Remediation action

For a blocked package, remove its users and groups and any deployment in the Microsoft 365 admin center under **Agents**. For a disabled agent identity, blueprint principal or agent user, remove app role assignments and delegated permission grants. For a disabled blueprint, delete its secrets, certificates and federated credentials. Delete the object if it is retired for good.

#### Related links

- [Manage agents in the Microsoft 365 admin center](https://learn.microsoft.com/microsoft-365/admin/manage/manage-copilot-agents-integrated-apps)
- [Agent identity blueprints](https://learn.microsoft.com/entra/agent-id/identity-platform/agent-blueprint)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1071)

<!--- Results --->
%TestResult%
