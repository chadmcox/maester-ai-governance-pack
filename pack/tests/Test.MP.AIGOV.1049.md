An agentic user (an agent with its own user identity) that can share content externally can send your organization's files outside with a single action, whether it was tricked by a prompt or misconfigured. Blocking external sharing for agentic users closes that path for data loss. It doesn't cover sharing an agent does as a signed-in person. Microsoft lists a Microsoft Agent 365 or Microsoft 365 E7 license for this setting.

#### Remediation action

Run this in SharePoint Online PowerShell as a SharePoint Administrator:

```powershell
Set-SPOTenant -RestrictExternalSharingForAgents $true
```

#### Related links

- [Set-SPOTenant (RestrictExternalSharingForAgents)](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/set-spotenant?view=sharepoint-ps)
- [Restrict external sharing for agentic users](https://learn.microsoft.com/sharepoint/agentic-users-governance-restrict-share-external-agentic-users)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1049)

<!--- Results --->
%TestResult%
