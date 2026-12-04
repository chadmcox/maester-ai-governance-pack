An agent can be approved for a small group and later be offered to everyone, or gain a tool it didn't have. Comparing each package with what you approved makes that visible.

#### Remediation action

Review each package listed under **Agents** in the Microsoft 365 admin center. If the change is expected, update its entry in `AIGOV.AgentPackageBaseline`. If it isn't, block the package or restore its previous availability.

On the first run the check skips and prints the current values. Review them, then paste the approved entries into `maester-config.json`.

This compares version, element types, availability and deployment only. It doesn't compare instructions, knowledge sources or actions.

#### Related links

- [Manage agents in the Microsoft 365 admin center](https://learn.microsoft.com/microsoft-365/admin/manage/manage-copilot-agents-integrated-apps)
- [Package properties](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/package/resources/copilotpackage)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1073)

<!--- Results --->
%TestResult%
