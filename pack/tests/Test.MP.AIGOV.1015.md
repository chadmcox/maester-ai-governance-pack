When a user is in more than one policy for the same service, only one applies: the one with the highest per-user limit, then the largest policy limit, then the newest. A lower per-user limit that another policy overrides gives a false sense of control: the cap you think applies does nothing for the people it overlaps with.

The check compares policies on the same group, and, by reading group members, policies on different groups that share people.

#### Remediation action

For each finding, decide which limit should apply to that audience. Then either remove the group from the
more permissive policy, lower that policy's per-user limit, or delete the policy whose cap has no effect.
Avoid combining an unlimited all-users policy with capped group policies: the caps won't apply.

#### Related links

- [How identity-based spending policies apply to users](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits#understand-how-user-or-identity-based-spending-policies-apply-to-users)
- [List assignedGroups](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/selectedgroupsspendingpolicy-list-assignedgroups)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1015)

<!--- Results --->
%TestResult%
