An agent edited directly in Production has no review step between a change and its users, and nothing to roll back to. Managed solutions are the way Microsoft's guidance keeps production changes reviewed and repeatable.

In GCC and GCC High the inventory leaves out some agent types, and in DoD it has none, so the check doesn't pass there: with no findings it's skipped as a partial check. Set `Environment.Cloud` to `GCC` in your Maester config for a GCC tenant.

With no findings, the check is skipped as a partial check when the environment of a published agent isn't listed in the inventory.

Agent Builder agents in Production with no managed solution value are listed and not judged. With no findings, any other Production agent with no value makes the check skip as a partial check.

#### Remediation action

Build and change agents in a development environment, add them to a solution, export it as managed, and import it into test and then Production, ideally through a pipeline with an approval step. Then remove the unmanaged copy from Production.

#### Related links

- [Review the manage checklist](https://learn.microsoft.com/microsoft-copilot-studio/guidance/manage-checklist)
- [Pipelines in Power Platform](https://learn.microsoft.com/power-platform/alm/pipelines)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1063)

<!--- Results --->
%TestResult%
