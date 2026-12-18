A spending policy that isn't enabled, has no per-user limit, or points at a deleted group doesn't control what you think it does. Copilot credit spend can then go to the wrong people or have no limit at all.

#### Remediation action

In the Microsoft 365 admin center, go to **Copilot > Cost management > Configuration** and edit the policy:
prefer a security group (**Identity > Specific groups**), link a group that exists, pick a billing
method, and set a per-user limit that fits how much people use. Recreate any policy whose status isn't
enabled after fixing its group.

Give access to targeted groups and grow it by adding groups as they prove value, rather than opening it to
everyone at once. Make a per-user limit standard on every policy, through a small set of tiers (for example
Light, Standard and Power, each with a set per-user allowance). Handle people who need more through an
approved exception tier with a request-and-approve process, instead of raising the limit for everyone.

A policy of a type the Graph API doesn't document (possibly a Copilot Studio resource-based policy) is judged only on its status; the group, per-user and billing-method rules don't apply to it.

#### Related links

- [Add an identity-based spending policy](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits#add-identity-based-spending-policy)
- [List spendingPolicies](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/spendingpolicy-list)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1025)
- [New rule (Dec 16, 2026)](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-spending-checks-work.md#mp-aigov-1025-per-user-cap)

<!--- Results --->
%TestResult%
