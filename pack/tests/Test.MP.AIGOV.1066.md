Copilot governance settings decide whether features such as computer use or cross-region data movement are available in an environment. If they drift from what you decided, features you didn't approve are on.

#### Remediation action

In the Power Platform admin center, open the environment (or its environment group) and change the setting listed to the required value, or change the baseline in the `AIGOV.CopilotSettingBaseline` pack setting if the current value is the one you accept. Settings are returned by the Copilot Settings API; setting names come from its `settingName` field.

#### Related links

- [Copilot Settings (Power Platform API)](https://learn.microsoft.com/rest/api/power-platform/copilotgovernance/copilot-settings)
- [Configure data movement across geographic locations for generative AI](https://learn.microsoft.com/microsoft-copilot-studio/manage-data-movement-outside-us)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1066)

<!--- Results --->
%TestResult%
