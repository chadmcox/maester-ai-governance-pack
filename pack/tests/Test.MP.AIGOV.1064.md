Rules such as sharing limits, connector policies and maker content are applied at scale through environment groups. An environment outside any group has to be configured by hand and drifts from your standard.

In GCC and GCC High the inventory leaves out some agent types, and in DoD it has none, so the check doesn't pass there: with no findings it's skipped as a partial check. Set `Environment.Cloud` to `GCC` in your Maester config for a GCC tenant.

With no findings, the check is skipped as a partial check when the environment of a published agent isn't listed in the inventory.

#### Remediation action

In the Power Platform admin center, create environment groups that match your zones (for example one for personal developer environments and one for team or production environments), set their rules, and move each environment into the right group. Use environment routing so new personal environments land in a governed group.

#### Related links

- [Environment groups](https://learn.microsoft.com/power-platform/admin/environment-groups)
- [Environment routing](https://learn.microsoft.com/power-platform/admin/default-environment-routing)
- [Implement a zoned governance strategy](https://learn.microsoft.com/microsoft-copilot-studio/guidance/sec-gov-phase2)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1064)

<!--- Results --->
%TestResult%
