A spending policy nobody uses still needs review and hides who actually has access. A limit set far above what people use makes budgets hard to read and forecasts meaningless.

#### Remediation action

1. For an idle policy, retire it, or reach out to the assigned users with enablement.
2. For a policy listed as not judged, check its groups' use in the Cost management dashboard. The usage report leaves out groups with no represented usage, and a missing row isn't proof of zero use.
3. For an oversized limit, set the policy limit to about twice the expected monthly use, then review spend against limits every month and resize to the trend.
4. Review spend against limits monthly by tier and business unit, in **Copilot > Cost management > Consumption** in the Microsoft 365 admin center.

Change the window and the allowed ratio with the `AIGOV.SpendingUsageDays` and `AIGOV.MaxLimitToUseRatio` pack settings.

Only group-scoped policies are judged. A policy of a type the Graph API doesn't document (possibly a Copilot Studio resource-based policy) has no documented groups; it's listed as not judged, and the check doesn't pass when such policies are the only ones.

#### Related links

- [Monitor Copilot Credit spending](https://learn.microsoft.com/copilot/implement/usage-based-billing-copilot-credits-monitor-spending)
- [Cost management usage reports](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/usage-reports-overview)
- [List group usage records](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/costmanagementgroupusagerecord-list)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-spending-checks-work.md#mp-aigov-1095)

<!--- Results --->
%TestResult%
