Project tool controls decide which tools agents in a Microsoft Foundry project can use when they run. With the default action set to **Deny**, only the tools in the project's allow list run; everything else is blocked, including inline tools and agent versions saved before the change. When a project has no tool controls, Microsoft says the feature doesn't restrict its runtime tool use, so any agent in the project can call any tool or MCP server it's configured with. An Azure Policy that checks tools when an agent is saved (`MP.AIGOV.1084`) doesn't change what already-saved agents can run.

#### Remediation action

1. List the tools and MCP servers each project's agents and toolboxes need. For an MCP server, use its exact URL or the narrowest pattern (one `*` at most), or its connector ID.
2. Test the allow list in a test project first: tool controls have no audit mode, and a missing entry blocks that tool.
3. Set the project's `toolControls` with `defaultAction` set to `Deny` and `allowedTools` set to that list, with the REST API or Terraform as shown in Microsoft's guide. Read the project first and keep any existing entries you still need.
4. Replace an MCP entry whose host is only `*` with the servers you actually use.
5. Allow a few minutes for the change to take effect, then check that agents can still use the tools they need.

#### Related links

- [Govern tools in Microsoft Foundry](https://learn.microsoft.com/azure/foundry/control-plane/govern-tools)
- [Microsoft.CognitiveServices accounts/projects template reference](https://learn.microsoft.com/azure/templates/microsoft.cognitiveservices/accounts/projects)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1103)

<!--- Results --->
%TestResult%
