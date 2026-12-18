The group behind a spending policy decides who can spend Copilot credits. Without at least two owners and a description, nobody is clearly accountable for its membership, and people get added or kept with no record of why.

#### Remediation action

Add at least the configured minimum number of owners to the group, and give it a description that
explains why it exists and what spending policy depends on it.

Only group-scoped policies are judged. A policy of a type the Graph API doesn't document (possibly a Copilot Studio resource-based policy) has no documented groups; it's listed as not judged, and the check doesn't pass when such policies are the only ones.

#### Related links

- [List assignedGroups](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/selectedgroupsspendingpolicy-list-assignedgroups)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1014)

<!--- Results --->
%TestResult%
