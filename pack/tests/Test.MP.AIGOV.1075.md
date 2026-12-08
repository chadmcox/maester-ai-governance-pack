Anyone who can get a token from a trusted issuer with a matching subject can act as the blueprint. An unknown issuer or a stale subject is a sign-in path nobody is watching.

#### Remediation action

Remove credentials with unknown issuers or subjects for workloads that no longer exist. Add the ones you approve to `AIGOV.ApprovedBlueprintFederatedCredentials`.

#### Related links

- [Workload identity federation](https://learn.microsoft.com/entra/workload-id/workload-identity-federation)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1075)

<!--- Results --->
%TestResult%
