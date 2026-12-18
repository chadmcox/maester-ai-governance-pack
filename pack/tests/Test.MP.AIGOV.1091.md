Beginning Jan 15, 2027, Microsoft Purview treats legacy 'Teams chats and Copilot interactions' retention policies as Teams-only. Microsoft 365 Copilot interactions, including ones already retained, are no longer retained or deleted by them. The PowerShell output doesn't change, so a tenant that relies on such a policy can lose Copilot retention without noticing.

#### Remediation action

Create a retention policy for the **Microsoft Copilot experiences** location in the Microsoft Purview portal
(**Data Lifecycle Management** > **Policies** > **Retention policies**), with the same retention settings as the
legacy policy. In PowerShell you can instead add `User:M365Copilot` to an existing app retention policy
(`Set-AppRetentionCompliancePolicy`). Then make the legacy policy Teams-only:
`Set-RetentionCompliancePolicy -Identity '<policy name>' -Applications 'User:TeamsChatUserInteractions'`.
Retention policies for Microsoft Copilot experiences need pay-as-you-go billing to be set up, though Microsoft 365
Copilot interactions aren't charged.

#### Related links

- [Separate an existing 'Teams chats and Copilot interactions' policy](https://learn.microsoft.com/purview/create-retention-policies)
- [Learn about retention for Copilot & AI apps](https://learn.microsoft.com/purview/retention-policies-copilot)
- [PowerShell cmdlets for retention policies](https://learn.microsoft.com/purview/retention-cmdlets)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1091)

<!--- Results --->
%TestResult%
