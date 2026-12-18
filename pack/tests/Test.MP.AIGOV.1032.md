People in a spending group get to spend Copilot credits. Disabled accounts, guests and people who haven't signed in for months shouldn't be there: they waste licences and budget, and an unused account with spending rights is a target.

#### Remediation action

Remove disabled, guest and inactive people from the policy's group, unless guests are meant to spend
credits. Assign a working Copilot license to anyone who should use a licensed service, or remove them.

Only group-scoped policies are judged. A policy of a type the Graph API doesn't document (possibly a Copilot Studio resource-based policy) has no documented groups; it's listed as not judged, and the check doesn't pass when such policies are the only ones.

#### Related links

- [Manage Copilot Credits spending policies](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits)
- [signInActivity resource type](https://learn.microsoft.com/graph/api/resources/signinactivity)
- [Manage inactive user accounts](https://learn.microsoft.com/entra/identity/monitoring-health/howto-manage-inactive-user-accounts)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1032)

<!--- Results --->
%TestResult%
