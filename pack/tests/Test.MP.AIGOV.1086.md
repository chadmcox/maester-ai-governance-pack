Microsoft Entra health monitoring raises an alert when agent sign-in failures rise sharply. Behind it there may be an expired or deleted agent credential, a broken federated trust, a Conditional Access change that now blocks agents, or someone trying to sign in as an agent. An active alert means it hasn't cleared. Nobody may be looking at it.

The check skips when no health alert of any type was returned. Microsoft only raises alerts for tenants with a non-trial Microsoft Entra ID P1 or P2 license and at least 100 monthly active users, so an empty list proves nothing.

#### Remediation action

In the Microsoft Entra admin center, open **Entra ID** > **Monitoring & health** > **Health** > **Health Monitoring**, and select **Agent ID autonomous sign-ins** or **Agent ID interactive sign-ins**. Note the time of the rise and the affected applications. Then open **Agents** > **Sign-in logs** > **Service principal sign-ins**, filter **Status** to **Failure** for that time, and read the error codes. Check whether the failing agents share a blueprint, and look in the audit log for recent credential, trust, permission or Conditional Access changes.

#### Related links

- [Investigate Agent ID autonomous sign-ins](https://learn.microsoft.com/entra/identity/monitoring-health/scenario-health-agent-id-autonomous-sign-ins)
- [Investigate Agent ID interactive sign-ins](https://learn.microsoft.com/entra/identity/monitoring-health/scenario-health-agent-id-interactive-sign-ins)
- [List alerts (health monitoring, beta)](https://learn.microsoft.com/graph/api/healthmonitoring-healthmonitoringroot-list-alerts?view=graph-rest-beta)
- [Maester MT.1284: High-risk agents should be remediated](https://maester.dev/docs/tests/MT.1284)
- [Maester MT.1285: Medium-risk agents should be remediated](https://maester.dev/docs/tests/MT.1285)
- [How this check works](https://github.com/chadmcox/maester-ai-governance-pack/blob/main/docs/how-checks-work.md#mp-aigov-1086)

<!--- Results --->
%TestResult%
