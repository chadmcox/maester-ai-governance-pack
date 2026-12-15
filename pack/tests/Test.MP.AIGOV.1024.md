Older Copilot Studio agents with no owner or no recent sign-in are the easiest to forget. They keep their access with nobody responsible for them, which is the kind of identity attackers look for.

#### Remediation action

Retire unused ones. Give the rest an owner. Microsoft says it is migrating Copilot Studio agents that use an
app registration to Agent ID automatically; to migrate one sooner, use the recommendation in the Power Platform
admin center (**Actions** > **Recommendations**) or the Power Platform agent identity migration API (preview).

#### Related links

- [Migrate Copilot Studio agents to Microsoft Entra Agent ID](https://learn.microsoft.com/microsoft-copilot-studio/govern-migrate-api-entra-agent-identity)
- [Agent identities, service principals and applications](https://learn.microsoft.com/entra/agent-id/agent-service-principals)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1024)

<!--- Results --->
%TestResult%
