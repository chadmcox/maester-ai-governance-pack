People who can't get an app or agent approved look for another way. A consent request that sits for weeks also means nobody is working the intake queue. By default this check allows 14 days.

#### Remediation action

In the Microsoft Entra admin center, open **Enterprise apps** > **Admin consent requests**. For each request listed, review the permissions it asks for, then approve, deny or block it. Make sure the workflow's reviewers are current. To change the limit, set `AIGOV.MaxPendingRequestDays`.

This check covers requests for every app, not only agents. Review agent package requests separately in the Microsoft 365 admin center.

#### Related links

- [Configure the admin consent workflow](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-admin-consent-workflow)
- [Review admin consent requests](https://learn.microsoft.com/entra/identity/enterprise-apps/review-admin-consent-requests)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1072)

<!--- Results --->
%TestResult%
