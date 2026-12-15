Older Copilot Studio agents run as ordinary service principals. They don't get the sponsors, lifecycle controls, agent-specific Conditional Access and ID Protection that Microsoft Entra Agent ID gives newer agents, so they're easy to forget and harder to govern.

#### Remediation action

Retire unused agents. Microsoft says it is migrating Copilot Studio agents that use an app registration to
Agent ID automatically. To migrate one sooner, use the recommendation in the Power Platform admin center
(**Actions** > **Recommendations**) or the Power Platform agent identity migration API (preview). Keep an owner
on each one until it has moved.

#### Related links

- [Migrate Copilot Studio agents to Microsoft Entra Agent ID](https://learn.microsoft.com/microsoft-copilot-studio/govern-migrate-api-entra-agent-identity)
- [List servicePrincipals](https://learn.microsoft.com/graph/api/serviceprincipal-list?view=graph-rest-1.0)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1005)

<!--- Results --->
%TestResult%
