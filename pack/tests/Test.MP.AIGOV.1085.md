An agent identity that nobody has attested to, or that otherwise fails your lifecycle policy, is a standing credential with no one vouching for it. Microsoft Entra marks it non-compliant, but it keeps working until the policy disables it. This lists the ones that are non-compliant and still enabled, so you can decide before an agent nobody owns keeps acting on its own.

#### Remediation action

For each agent identity listed, confirm with its sponsor that it is still needed. If it is, attest it (the `attest` API, or your lifecycle process) and fix the reason shown, for example a missing sponsor. If it isn't, disable it, then delete it after your retention period. Check your agent identity lifecycle policy: its grace period and enforcement action decide how long a non-compliant identity keeps working.

#### Related links

- [agentIdentity resource type (beta)](https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-beta)
- [agentIdentity: attest](https://learn.microsoft.com/graph/api/agentidentity-attest?view=graph-rest-1.0)
- [agentIdentityLifecyclePolicy resource type](https://learn.microsoft.com/graph/api/resources/identitygovernance-agentidentitylifecyclepolicy?view=graph-rest-1.0)
- [Maester MT.1205: Agent ID blueprints should have sponsors](https://maester.dev/docs/tests/MT.1205)
- [Maester MT.1206: Agent identities should have recent sign-in activity](https://maester.dev/docs/tests/MT.1206)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1085)

<!--- Results --->
%TestResult%
