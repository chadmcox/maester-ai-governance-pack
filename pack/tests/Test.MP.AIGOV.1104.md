A hosted agent deployed from a container runs whatever image its definition names. Without a policy that approves images, anyone who can deploy a hosted agent in a Foundry project can run any image from any registry they can reach, and a mutable tag can change what runs without changing the reference. The built-in Azure Policy for allowed container images limits hosted agents to the images and registries you approve.

#### Remediation action

In Azure Policy, assign **[Preview]: Microsoft Foundry hosted agents should only use allowed container images** (`d0d9ac6c-628b-46c1-a177-eb22b12ce588`) at the subscription, a management group or the Foundry account. Fill **Allowed Container Images** with full image references or narrow patterns, such as `contoso.azurecr.io/agents/*`; prefer digests when you approve one specific image. Start with **Audit**, review the results, then move to **Deny**. If you don't use container-based hosted agents, assign it with an empty list: it then rejects every container image. A deny list of blocked images doesn't count, because it lets every other image through.

#### Related links

- [Govern agent kinds and hosted agent container images](https://learn.microsoft.com/azure/foundry/how-to/agent-deployment-policy)
- [Azure Policy built-in definitions for Foundry Tools](https://learn.microsoft.com/azure/ai-services/policy-reference#foundry-tools)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1104)

<!--- Results --->
%TestResult%
