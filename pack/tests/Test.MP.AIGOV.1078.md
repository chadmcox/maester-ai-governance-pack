A permission granted to a blueprint principal can flow to every agent identity of that blueprint.

#### Remediation action

Remove grants that not every child agent needs, and grant those per agent identity. Add the rest to `AIGOV.ApprovedBlueprintPrincipalGrants` as `blueprint app ID|resource app ID|permission`.

#### Related links

- [Inheritable permissions](https://learn.microsoft.com/entra/agent-id/concept-inheritable-permissions)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1078)

<!--- Results --->
%TestResult%
