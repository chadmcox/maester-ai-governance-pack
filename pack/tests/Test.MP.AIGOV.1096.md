A Client ID Metadata Document (CIMD) client identifies itself with the HTTPS URL of a public JSON document instead of an app registration. Under the default consent policy, any user can sign in to a CIMD client, and that creates an agent identity in your tenant. Anyone can publish a CIMD document. Controlling a URL doesn't make a client trustworthy, so an unreviewed CIMD client is a consent-phishing risk. Microsoft Entra has no tenant-managed allowlist or blocklist for CIMD URLs, so this check compares each enabled CIMD-backed agent identity with the list you keep in `AIGOV.ApprovedCimdClientUrls`.

The check skips and lists the enabled CIMD-backed agent identities when the approved list is empty. Disabled ones are shown for information only. CIMD support is in preview.

#### Remediation action

In the Microsoft Entra admin center, open **Entra ID** > **Agents** > **Agent identities** and add the filter **Has Client ID Metadata Document**. For each identity in the result, review its owners, sponsors, granted permissions and sign-in logs, and ask who uses the client.

- If you trust the client, add its exact CIMD URL to `AIGOV.ApprovedCimdClientUrls` in `maester-config.json`.
- If you don't, disable or delete the agent identity and revoke its consent grants.

To stop users adding new CIMD clients, block user consent to unverified apps: Entra treats CIMD clients as unverified. Either turn off user consent, or assign a user consent policy that allows only apps from verified publishers. Then add each approved client yourself, before users connect. These settings don't remove existing identities or grants.

#### Related links

- [Manage CIMD clients in Microsoft Entra ID (preview)](https://learn.microsoft.com/entra/agent-id/manage-client-id-metadata-document-clients)
- [Client ID Metadata Documents in Microsoft Entra ID (preview)](https://learn.microsoft.com/entra/agent-id/client-id-metadata-documents)
- [agentIdentity resource type (beta)](https://learn.microsoft.com/graph/api/resources/agentidentity?view=graph-rest-beta)
- [Configure how users consent to applications](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-user-consent)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1096)

<!--- Results --->
%TestResult%
