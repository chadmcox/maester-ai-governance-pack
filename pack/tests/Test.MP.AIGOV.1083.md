An ACS guardrail is a set of rules someone can edit. Without an Azure Policy that ties it to a baseline, a person with write access to the Foundry account can remove a control from a guardrail and nothing flags it. The ACS baseline policies either add your baseline to every ACS guardrail automatically, or block and report guardrails that don't meet it.

#### Remediation action

In Azure Policy, assign **[Preview]: Microsoft Foundry Guardrails should automatically enforce an ACS policy baseline** (or the **...satisfy an ACS policy baseline without automatic changes** policy) at the subscription or a management group above it (a resource group or account scope covers only those accounts). Point it at the baseline guardrail by its full resource ID. Start with **Audit**, review what it reports, then move to **Deny**. Don't use `DoNotEnforce`, a Disabled effect, or exclusions that remove the account.

#### Related links

- [Azure Policy built-in definitions for Foundry Tools](https://learn.microsoft.com/azure/ai-services/policy-reference#foundry-tools)
- [Azure Policy assignment structure](https://learn.microsoft.com/azure/governance/policy/concepts/assignment-structure)
- [MCSB v2: Artificial Intelligence Security](https://learn.microsoft.com/security/benchmark/azure/mcsb-v2-artificial-intelligence-security)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1083)

<!--- Results --->
%TestResult%
