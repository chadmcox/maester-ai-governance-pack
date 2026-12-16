Copilot Studio agents spend Copilot Credits while makers build and test them, not only after they're published. When an environment has no allocation, or can keep drawing from the tenant's unallocated capacity, one busy or looping agent can use up credits that other environments depend on. Microsoft recommends giving each environment a defined allocation and turning off the tenant-pool draw.

#### Remediation action

1. In the Power Platform admin center, go to **Licensing** > **Copilot Studio** and select **Manage Copilot Credits**.
2. Select the environment from the result and enter the number of credits it should get under **Allocate capacity**.
3. Under **Capacity overages**, clear **Draw from the available capacity in my tenant**. If the environment must keep running when its allocation runs out, connect a pay-as-you-go billing plan with an Azure budget instead (see MP.AIGOV.1090).
4. If an environment group rule controls the draw setting, change the rule for the group.
5. If an environment is allowed to draw from the tenant pool on purpose, add its ID or name to the `AIGOV.ApprovedTenantPoolEnvironments` pack setting.

#### Related links

- [Govern Copilot Credit consumption](https://learn.microsoft.com/microsoft-copilot-studio/guidance/govern-credit-consumption)
- [Manage Copilot Credits and capacity for Copilot Studio](https://learn.microsoft.com/power-platform/admin/manage-copilot-studio-copilot-credits-capacity)
- [Manage Copilot Credit allocations programmatically](https://learn.microsoft.com/power-platform/admin/programmability-tutorial-manage-copilot-credit-allocations)
- [List Allocations By Environment (Power Platform API)](https://learn.microsoft.com/rest/api/power-platform/licensing/allocations-by-environment/list-allocations-by-environment)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1089)

<!--- Results --->
%TestResult%
