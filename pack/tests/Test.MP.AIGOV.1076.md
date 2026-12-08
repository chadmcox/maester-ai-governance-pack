Every agent identity of a blueprint can be impersonated with the blueprint's credential. The more agents share it, the more one leak reaches.

#### Remediation action

Split blueprints by owner, environment and data sensitivity. Raise `AIGOV.MaxAgentIdentitiesPerBlueprint` only with a recorded reason.

#### Related links

- [Agent identity blueprints](https://learn.microsoft.com/entra/agent-id/agent-blueprint)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1076)

<!--- Results --->
%TestResult%
