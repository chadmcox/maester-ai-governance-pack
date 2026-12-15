An agent shared with the entire tenant is available to every user, so whatever its tools and knowledge can reach is available to all of them. Makers can do this on their own unless an administrator limits it.

In GCC and GCC High the inventory leaves out some agent types, and in DoD it has none, so the check doesn't pass there: with no findings it's skipped as a partial check. Set `Environment.Cloud` to `GCC` in your Maester config for a GCC tenant.

With no findings, a published agent with no tenant-wide sharing value makes the check skip as a partial check.

#### Remediation action

Ask the owner whether tenant-wide use is intended. If not, share the agent with the specific security groups that need it. To stop makers from sharing agents with everyone, set the sharing limits for the environment in the Power Platform admin center (for managed environments, **Governance** > **Sharing** controls).

#### Related links

- [Copilot Studio agent inventory](https://learn.microsoft.com/microsoft-copilot-studio/admin-agent-inventory)
- [Share agents with other users](https://learn.microsoft.com/microsoft-copilot-studio/admin-share-bots)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1058)

<!--- Results --->
%TestResult%
