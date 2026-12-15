The default environment is open to every licensed user, and an unmanaged environment doesn't get Power Platform's governance controls such as sharing limits and usage insights. Agents that run there are the hardest to govern.

In GCC and GCC High the inventory leaves out some agent types, and in DoD it has none, so the check doesn't pass there: with no findings it's skipped as a partial check. Set `Environment.Cloud` to `GCC` in your Maester config for a GCC tenant.

#### Remediation action

Move production agents to a dedicated environment, turn on **Managed Environments** for it, and put it in an environment group that carries your rules (sharing limits, data policies, maker welcome content). Keep the default environment for personal productivity only, and set up a data policy that blocks risky connectors there.

#### Related links

- [Managed Environments overview](https://learn.microsoft.com/power-platform/admin/managed-environment-overview)
- [Environment groups](https://learn.microsoft.com/power-platform/admin/environment-groups)
- [Secure the default environment](https://learn.microsoft.com/power-platform/guidance/adoption/secure-default-environment)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1060)

<!--- Results --->
%TestResult%
