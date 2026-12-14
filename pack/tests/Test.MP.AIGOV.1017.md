Agent identities sign in and reach your data like users and apps do. Without a Conditional Access policy that covers them, you can't block risky agents, limit where they connect from or require stronger controls, so a compromised agent keeps its access.

#### Remediation action

Create at least one enabled Conditional Access policy that includes **All agent identities** with no
include filter and no agent risk condition, and that targets **All resources**; exclude approved agents if you need to. Policies that use
an ID list, an include filter or agent risk can sit alongside it. Move report-only agent policies to
enabled once you've confirmed they work as intended.

#### Related links

- [Target agent identities in Microsoft Entra Conditional Access policies](https://learn.microsoft.com/entra/identity/conditional-access/howto-target-agent-identities)
- [conditionalAccessClientApplications resource type](https://learn.microsoft.com/graph/api/resources/conditionalaccessclientapplications?view=graph-rest-beta)
- [conditionalAccessConditionSet resource type](https://learn.microsoft.com/graph/api/resources/conditionalaccessconditionset?view=graph-rest-beta)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1017)

<!--- Results --->
%TestResult%
