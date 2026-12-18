An agent user account is a user-like identity an agent uses for a mailbox, chat or team work. Conditional Access policies that target all users don't apply to agent user accounts, and a policy that targets agent identities doesn't apply to the agent's user account. Unless a policy targets agent users, nothing can block a risky agent user or require it to run on a compliant device. This check lists enabled agent users that no enabled Conditional Access policy covers.

#### Remediation action

1. In the Microsoft Entra admin center, go to **Entra ID** > **Conditional Access** > **Policies** and select **New policy**.
2. Under **Assignments**, select **Users, agents or workload identities**, then **Agents**, and include **All agent users (Preview)**.
3. Choose the target resources and controls. Microsoft's examples block medium and high agent risk, or require a compliant device for agent user sessions started from endpoints.
4. Start in **Report-only**, review the impact, then turn the policy **On**.

Group-based inclusion and exclusion aren't supported for agent users. Exclude individual agent users only when needed, and cover them with another policy.

#### Related links

- [Secure agents that act as users with Conditional Access](https://learn.microsoft.com/entra/identity/conditional-access/policy-agent-user)
- [Target agent identities in Conditional Access policies](https://learn.microsoft.com/entra/identity/conditional-access/howto-target-agent-identities)
- [Disable agent identities in your tenant](https://learn.microsoft.com/entra/agent-id/disable-agent-identities)
- [Maester MT.1181: Conditional Access policy is present that blocks high agent risk sign-ins](https://maester.dev/docs/tests/MT.1181)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1099)

<!--- Results --->
%TestResult%
