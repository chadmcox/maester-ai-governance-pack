Spending policies use groups to decide who can spend Copilot credits. Microsoft 365 groups, nested groups or empty groups can include the wrong people or nobody, so the policy may not cover who you intend.

#### Remediation action

Link a security group to the policy, add people to it directly rather than through nested groups, and
retire policies whose group is empty.

Only group-scoped policies are judged. A policy of a type the Graph API doesn't document (possibly a Copilot Studio resource-based policy) has no documented groups; it's listed as not judged, and the check doesn't pass when such policies are the only ones.

#### Related links

- [Add an identity-based spending policy](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits#add-identity-based-spending-policy)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1027)

<!--- Results --->
%TestResult%
