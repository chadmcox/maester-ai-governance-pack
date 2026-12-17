Access that nobody reviews tends to stay. The AI administration roles can change Copilot and agents for the whole organization, and the groups that agents, tools and spending policies are assigned to decide who gets them.

When the tenant has agent identities, at least one access package assignment policy should target all agent identities. Without one, every permission an agent gets is granted directly, with no request, approval, expiry or review. A policy for all service principals doesn't count here.

#### Remediation action

For each listed role, create an access review in **Privileged Identity Management** > **Microsoft Entra roles** > **Access reviews**. For each listed group, create an access review in **ID Governance** > **Access reviews**. Make it recurring, name accountable reviewers, and apply the decisions.

For **All agent identities**, create an access package in **ID Governance** > **Entitlement management** > **Access packages**. On the **Requests** tab, under **Who can get access**, choose **For users, service principals, and agent identities in your directory**, then **All agents**. Set approvers and an expiry.

#### Related links

- [Create access reviews of Microsoft Entra roles in PIM](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-create-roles-and-resource-roles-review)
- [Create access reviews of groups](https://learn.microsoft.com/entra/id-governance/create-access-review)
- [Access packages for agent identities](https://learn.microsoft.com/entra/agent-id/agent-access-packages)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1070)

<!--- Results --->
%TestResult%
