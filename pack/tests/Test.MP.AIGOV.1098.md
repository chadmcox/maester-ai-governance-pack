Agent identities that nobody reconfirms, that lose their sponsors or that stop being used can keep their access indefinitely. Microsoft Entra agent identity lifecycle policies find these identities, notify their sponsors and then disable or delete them. A policy does this only when it is enabled, its scope includes the agent identity, and it has at least one enabled rule. This check reads your agent identity lifecycle policies and fails when none of them does that for all agent identities.

#### Remediation action

1. In the Microsoft Entra admin center, go to **ID Governance** > **Lifecycle Workflows** > **Lifecycle Policies** > **Agent ID**.
2. Turn on the **Default Agent Identity Inactivity Lifecycle Policy** (no license is required), or create a policy with periodic reconfirmation, a minimum sponsor requirement or inactivity monitoring.
3. Set the scope to all agent identities. Exclude only the agents that need it, such as seasonal agents.
4. Make sure at least one rule is enabled, and choose a policy action and grace period.

#### Related links

- [Entra Agent ID lifecycle policies](https://learn.microsoft.com/entra/id-governance/agent-lifecycle-policies)
- [Microsoft Entra Agent ID default inactivity policy](https://learn.microsoft.com/entra/id-governance/agent-default-inactivity-policy)
- [List lifecyclePolicies](https://learn.microsoft.com/graph/api/identitygovernance-lifecycleworkflowscontainer-list-lifecyclepolicies?view=graph-rest-1.0)
- [agentIdentityLifecyclePolicy resource type](https://learn.microsoft.com/graph/api/resources/identitygovernance-agentidentitylifecyclepolicy?view=graph-rest-1.0)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1098)

<!--- Results --->
%TestResult%
