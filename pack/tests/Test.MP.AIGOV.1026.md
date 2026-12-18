Budget alerts are how you find out a spending policy is close to its limit before users are blocked or costs climb. An alert with no working recipients, or only one person, can easily go unseen, and a single threshold gives only one warning.

#### Remediation action

Edit the policy in **Copilot > Cost management > Configuration**, turn on an email alert with thresholds at
50%, 80% and 100% of the policy limit, and add at least two active owners as recipients. Replace recipients
who have left. Change the levels with the `AIGOV.SpendingAlertPercentages` pack setting.

A policy of a type the Graph API doesn't document (possibly a Copilot Studio resource-based policy) is judged when it returns the property this check needs, and listed as not judged otherwise. A missing alert setting on such a policy isn't read as "no alert".

#### Related links

- [Manage Copilot Credits spending policies](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits)
- [Cost management API overview](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/overview)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1026)
- [New rule (Dec 16, 2026)](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-spending-checks-work.md#mp-aigov-1026-alert-levels)

<!--- Results --->
%TestResult%
