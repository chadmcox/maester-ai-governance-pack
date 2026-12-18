Custom security attributes are how Conditional Access tells agent identities apart at scale. Without one, such as an approval status or a sensitivity tier, a policy can target only all agent identities, single object IDs or blueprints. A new or unvetted agent identity then gets the same access as one you have reviewed, and a rogue one isn't caught by a classification-based policy. This lists the enabled agent identities that carry no attribute, once at least one agent identity in the tenant shows that attributes can be read.

#### Remediation action

Define an attribute set for agents (for example `AgentAttributes` with an `AgentApprovalStatus` attribute) and assign a value to every agent identity listed. Make tagging a step in how new agents are provisioned. Then use the attribute in a Conditional Access policy, for example one that blocks all agent identities except those marked as approved. To count only one attribute set, set `AIGOV.AgentAttributeSet` in `maester-config.json`.

The account that runs Maester needs `CustomSecAttributeAssignment.Read.All`. A signed-in user also needs the Attribute Assignment Reader role. Global Administrator doesn't have it by default. Without it, attributes look empty and this test skips.

#### Related links

- [Zero Trust Assessment: Custom security attributes for agent identities are present](https://learn.microsoft.com/security/zero-trust/assessment/ai-pillar)
- [agentIdentity resource type](https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-1.0)
- [Manage custom security attribute assignments using Microsoft Graph](https://learn.microsoft.com/graph/custom-security-attributes-examples)
- [Add or deactivate custom security attributes in Microsoft Entra ID](https://learn.microsoft.com/entra/fundamentals/custom-security-attributes-add)
- [Secure autonomous agents with Conditional Access](https://learn.microsoft.com/entra/identity/conditional-access/policy-autonomous-agents#allow-only-specific-agents-to-access-resources)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1097)

<!--- Results --->
%TestResult%
