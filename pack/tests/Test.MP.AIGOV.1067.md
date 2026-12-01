An agent without its own active Microsoft Entra identity can't be covered by Conditional Access, sponsors, access reviews or sign-in log review for that agent alone. The Five Eyes guidance on agentic AI treats a verified identity per agent as a baseline.

#### Remediation action

For each listed agent, open it in Copilot Studio and confirm it has an Entra agent identity (Microsoft Entra Agent ID). Re-enable an identity that was disabled by mistake, or republish the agent so a new identity is created. Retire agents you no longer use.

#### Related links

- [What is Microsoft Entra Agent ID?](https://learn.microsoft.com/entra/agent-id/identity-platform/what-is-agent-id)
- [Careful Adoption of Agentic AI Services (CISA, NSA and partners)](https://www.cisa.gov/resources-tools/resources/careful-adoption-agentic-ai-services)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1067)

<!--- Results --->
%TestResult%
