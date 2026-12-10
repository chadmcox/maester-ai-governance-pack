An agent that calls tools can be steered two ways: a tool result that carries hidden instructions (indirect prompt injection), or a request it was talked into sending to a tool. An ACS guardrail only stops either one if its manifest binds a policy to the `pre_tool_call` and `post_tool_call` intervention points. A guardrail that checks only user input and final output lets both through.

#### Remediation action

In the Foundry portal, open the guardrail the agent uses. Add a policy to the **Tool call** intervention point (`pre_tool_call`) and the **Tool response** intervention point (`post_tool_call`), then apply the guardrail to the agent. If you manage guardrails as code, add both bindings under `intervention_points` in the ACS manifest. Test with a known injection string in a tool result before relying on it.

#### Related links

- [Guardrails and controls overview](https://learn.microsoft.com/azure/foundry/guardrails/guardrails-overview)
- [Intervention points and controls](https://learn.microsoft.com/azure/foundry/guardrails/intervention-points)
- [MCSB v2: Artificial Intelligence Security](https://learn.microsoft.com/security/benchmark/azure/mcsb-v2-artificial-intelligence-security)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1074)

<!--- Results --->
%TestResult%
