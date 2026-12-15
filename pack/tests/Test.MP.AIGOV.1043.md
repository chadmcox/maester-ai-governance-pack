Copilot DLP is what stops Copilot from processing sensitive prompts and labeled content. If an enforced policy leaves these protections off, sensitive data can still go into Copilot or come back in its answers.

#### Remediation action

Add the missing rules to an enforced Copilot DLP policy in the Microsoft Purview portal, test them in simulation,
then turn them on. If a policy covers only a pilot group or administrative unit, widen its Copilot location to all
users and groups.

#### Related links

- [DLP for Microsoft 365 Copilot, Copilot Chat and Cowork](https://learn.microsoft.com/purview/dlp-microsoft365-copilot-location-learn-about)
- [New-DlpComplianceRule](https://learn.microsoft.com/powershell/module/exchangepowershell/new-dlpcompliancerule)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1043)

<!--- Results --->
%TestResult%
