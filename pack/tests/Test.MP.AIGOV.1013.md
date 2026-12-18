A spending policy with no overall ceiling can't stop runaway costs. A misconfigured agent, an automation loop or heavy use can run up Copilot credit charges with nothing to cap them until the bill arrives.

#### Remediation action

Set a numeric `periodLimit` on the policy, sized to the tenant's actual budget for that audience,
instead of leaving it unlimited. Size it to forecast use, not the worst case: start at about twice the
expected monthly use and adjust it each month. `MP.AIGOV.1095` reports limits far above what a policy's
groups use.

A policy of a type the Graph API doesn't document (possibly a Copilot Studio resource-based policy) is judged when it returns the property this check needs, and listed as not judged otherwise.

#### Related links

- [List spendingPolicies](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/spendingpolicy-list)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1013)

<!--- Results --->
%TestResult%
