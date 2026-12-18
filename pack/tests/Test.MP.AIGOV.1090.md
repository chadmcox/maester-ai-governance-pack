Pay-as-you-go usage for Copilot Credits and Power Platform is billed to an Azure subscription after the fact. Without an Azure budget that alerts someone, a runaway agent or a spike in use shows up only on the invoice. A budget doesn't stop spending, but it tells the cost owner in time to act.

#### Remediation action

1. In the Azure portal, open **Cost Management** > **Budgets** for the subscription or resource group in the result.
2. Create a monthly budget that matches what the business unit expects to spend.
3. Add alert conditions, such as 50, 80 and 100 percent of actual cost, and send them to the cost owner's email address or an action group.
4. To stop an agent when it reaches a limit, also set a monthly limit with **Stop usage** on the agent in the Power Platform admin center. A budget only alerts.
5. If a Microsoft 365 resource-based spending policy manages an environment's Copilot Studio spending, linked Power Platform billing plans no longer apply to it. Add the environment's ID or name to the `AIGOV.M365ManagedSpendingEnvironments` pack setting (`*` for an **All environments** policy), and set the policy's monthly limit, per-agent limit and alerts in the Microsoft 365 admin center.

Decide on purpose how prepaid credits and pay-as-you-go work together. Prepaid Copilot Credits are used first, and pay-as-you-go takes over when they run out, so finance should forecast pay-as-you-go as a variable cost. Raising a spending policy's limit doesn't add prepaid credits: when they run out, buy more or turn on pay-as-you-go, or users are blocked.

#### Related links

- [Manage costs for agents powered by the Microsoft Copilot harness](https://learn.microsoft.com/power-platform/admin/manage-usage-microsoft-copilot-harness)
- [Create and manage Azure budgets](https://learn.microsoft.com/azure/cost-management-billing/costs/tutorial-acm-create-budgets)
- [View pay-as-you-go usage and billing information](https://learn.microsoft.com/power-platform/admin/pay-as-you-go-usage-costs)
- [Manage Copilot Studio costs in the Microsoft 365 admin center](https://learn.microsoft.com/copilot/implement/usage-based-billing-manage-copilot-studio-costs)
- [costManagementBillingInstrument (Microsoft Graph)](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/cost-management/resources/costmanagementbillinginstrument)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1090)

<!--- Results --->
%TestResult%
