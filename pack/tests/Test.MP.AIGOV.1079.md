Group membership can give an agent access to applications, SharePoint sites, Azure resources and roles without any grant showing on the agent itself.

#### Remediation action

Remove memberships the agent doesn't need. Never place an agent identity in a role-assignable group. Add approved group object IDs (not names) to `AIGOV.ApprovedAgentGroups`.

#### Related links

- [List agent identity transitive memberships](https://learn.microsoft.com/graph/api/agentidentity-list-transitivememberof?view=graph-rest-1.0)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1079)

<!--- Results --->
%TestResult%
