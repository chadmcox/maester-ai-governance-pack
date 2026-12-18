A handful of standard spending tiers is easier to govern, forecast and charge back than one policy per team or pilot. Generic names hide who a policy is for, pilots that never end keep spending, and agent or developer services mixed into a productivity policy can't be tracked or capped on their own. With **Auto-apply new services** on, which is the default, Microsoft adds newly supported services and agents to a policy, so users can reach and spend on them before anyone reviews them.

#### Remediation action

1. In the Microsoft 365 admin center, go to **Copilot > Cost management > Configuration**.
2. Consolidate one-off and pilot policies into a few standard tiers, such as Light, Standard and Power, each with a set per-user allowance. Above about 10 to 15 policies, consolidate.
3. Name every policy by purpose, tier, allowance and owner, for example **Cowork Standard 20K Finance**. Policy names allow only letters, digits and spaces.
4. Close pilots on their end date: move their users to a standard tier, or disable the policy.
5. Put agent and developer services (such as `code`) in policies of their own, separate from productivity services. Copilot Studio isn't a service in an identity-based policy: govern it with a resource-based policy for its environments or agents, which keeps it separate by design. Such a policy isn't failed for having no services.
6. Review every service a policy governs. Add the ones you approve to the `AIGOV.ApprovedSpendingServices` setting, turn the rest off in the policy, and turn off **Auto-apply new services** on policies whose services should be reviewed first.

Change the limits with the `AIGOV.MaxSpendingPolicies`, `AIGOV.SpendingPolicyNamePatterns`, `AIGOV.MaxPilotPolicyDays`, `AIGOV.SeparateSpendingServices` and `AIGOV.ApprovedSpendingServices` pack settings.

#### Related links

- [Manage Copilot Credits spending policies](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-credits)
- [spendingPolicy resource type](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicy)
- [spendingPolicyServiceSetting resource type](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/spendingpolicyservicesetting)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-spending-checks-work.md#mp-aigov-1094)

<!--- Results --->
%TestResult%
