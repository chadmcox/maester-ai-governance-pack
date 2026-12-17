The AI administration roles can change every Copilot setting, approve agents and manage agent identities. Held permanently or by many people, they're a prime target: one compromised account can change Copilot for the whole organization. A role that no one holds, active or eligible, has no accountable operator for that part of the AI control plane.

Only Microsoft Entra directory role assignments are read. Workload-native administrators, such as Microsoft Purview role groups, Microsoft Defender custom roles and Power Platform admins, are outside this check.

#### Remediation action

Make each AI administration role eligible in Privileged Identity Management with approval and MFA on activation,
remove permanent active assignments, remove guests and apps, and keep the number of holders small. Make sure each
role has at least one eligible or active holder. Eligible users and members of role-holding groups count as holders;
a group with no members doesn't.

#### Related links

- [AI Administrator role](https://learn.microsoft.com/entra/identity/role-based-access-control/permissions-reference#ai-administrator)
- [Control access to sensitive roles with PIM (agent prerequisites)](https://learn.microsoft.com/microsoft-365/copilot/agent-essentials/agent-prerequisites#control-access-to-sensitive-roles-with-privileged-identity-management)
- [Zero Trust assessment: AI administrative roles have assigned principals](https://learn.microsoft.com/security/zero-trust/assessment/ai-pillar)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1034)

<!--- Results --->
%TestResult%
