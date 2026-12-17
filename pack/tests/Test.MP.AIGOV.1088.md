A Microsoft 365 Copilot license costs the same whether or not anyone uses it. Seats that sit unused for a month are the clearest cost you can recover: reassign them to people who will use them, or remove them at renewal.

#### Remediation action

1. Review the users in the result with their managers. Some may need onboarding or training, not removal.
2. In the Microsoft 365 admin center, go to **Billing** > **Licenses**, open the Microsoft 365 Copilot product, and unassign the seats you don't need. If you assign licenses with groups, remove the users from the licensing group instead.
3. Reassign the freed seats, or reduce the license count at your next renewal.
4. If the result says user names are hidden, turn off **Display concealed user, group, and site names in all reports** in **Settings** > **Org settings** > **Reports** so the check can name the users and match them to current licenses. While names are hidden, the result can give only a range of unused seats, because the usage report also keeps users whose license was removed in the last 180 days.

Change how many days count as unused with the `AIGOV.UnusedCopilotLicenseDays` pack setting (default 30).

#### Related links

- [Microsoft Copilot usage report](https://learn.microsoft.com/microsoft-365/admin/activity-reports/microsoft-365-copilot-usage)
- [getMicrosoft365CopilotUsageUserDetail (Microsoft Graph)](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/reports/copilotreportroot-getmicrosoft365copilotusageuserdetail)
- [Assign or unassign licenses for users](https://learn.microsoft.com/microsoft-365/admin/manage/assign-licenses-to-users)
- [Show user details in usage reports](https://learn.microsoft.com/microsoft-365/admin/activity-reports/activity-reports#show-user-group-or-site-details-in-usage-reports)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1088)

<!--- Results --->
%TestResult%
