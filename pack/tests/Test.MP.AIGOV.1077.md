An inheritable scope reaches every agent identity of the blueprint, including ones created later.

#### Remediation action

Remove the scope from the blueprint's inheritable permissions and grant it only to the agent identities that need it. Record approved exceptions in `AIGOV.ApprovedInheritableScopes`.

#### Related links

- [Inheritable permissions](https://learn.microsoft.com/entra/agent-id/concept-inheritable-permissions)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1077)

<!--- Results --->
%TestResult%
