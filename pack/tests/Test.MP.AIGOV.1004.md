An agent identity with one sponsor and no owners depends on a single person. A group sponsor isn't flagged, because all its members have sponsor rights. If that person leaves or their account is disabled, nobody with a formal role is left to answer for the agent, fix it or retire it, and it keeps its access in the meantime.

#### Remediation action

Add at least a second sponsor, or assign an owner, to every flagged object so no single person's
departure leaves it unaccounted for.

Reading agent identity sponsors needs `AgentIdentity.ReadWrite.All`, a write permission the pack doesn't request. See [Permissions for Agent ID reads](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#agent-id-permissions).

#### Related links

- [List agentIdentityBlueprint sponsors](https://learn.microsoft.com/graph/api/agentidentityblueprint-list-sponsors?view=graph-rest-1.0)
- [List servicePrincipal owners](https://learn.microsoft.com/graph/api/serviceprincipal-list-owners?view=graph-rest-1.0)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1004)

<!--- Results --->
%TestResult%
