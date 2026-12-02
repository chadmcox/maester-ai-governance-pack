Application-type resource-specific permissions let an app act in a team or chat without a signed-in user. A custom app that asks for them can read or change content with no person involved.

#### Remediation action

For each listed app, open its manifest and review `authorization.permissions.resourceSpecific`. Remove application-type permissions the app doesn't need, or replace them with delegated ones. If you can't justify them, block or remove the app in the Teams admin center under **Teams apps** > **Manage apps**.

#### Related links

- [Resource-specific consent for Teams apps](https://learn.microsoft.com/microsoftteams/platform/graph-api/rsc/resource-specific-consent)
- [Manage apps in the Teams admin center](https://learn.microsoft.com/microsoftteams/manage-apps)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1069)

<!--- Results --->
%TestResult%
