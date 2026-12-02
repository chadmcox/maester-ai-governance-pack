An agent edited directly in Production has no review step between a change and its users, and nothing to roll back to. Managed solutions are the way Microsoft's guidance keeps production changes reviewed and repeatable.

#### Remediation action

Build and change agents in a development environment, add them to a solution, export it as managed, and import it into test and then Production, ideally through a pipeline with an approval step. Then remove the unmanaged copy from Production.

#### Related links

- [Review the manage checklist](https://learn.microsoft.com/microsoft-copilot-studio/guidance/manage-checklist)
- [Pipelines in Power Platform](https://learn.microsoft.com/power-platform/alm/pipelines)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1063)

<!--- Results --->
%TestResult%
