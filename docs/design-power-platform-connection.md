# Design note: Power Platform governance that Resource Graph doesn't hold

**Status:** proposal. Nothing here is built. Checked Dec 4, 2026 against Microsoft Learn and the Maester 3.0.0
source. Confidence: high on what Resource Graph lists; medium on "no documented read", which is an absence in the
pages checked.

## Recommendation

Keep data (DLP) policies and tenant isolation as manual checks. Don't build a new connection for them: no
documented REST read was found for one to call. The one related control the pack can already reach, with the
same sign-in as `MP.AIGOV.1066`, is **advanced connector policies**. Build that only after a live sample.

## What each source holds (from Microsoft documentation)

| Item | Resource Graph (`PowerPlatformResources`) | Documented `api.powerplatform.com` read | Result |
|---|---|---|---|
| Data (DLP) policies, including environments with none | No | None found | Manual |
| Custom connectors not covered by a data policy | Connector use per agent, but no policies | None found for the policy side | Manual |
| Tenant isolation on or off | No | None found | Manual |
| Advanced connector policies | No | Yes: `GET /governance/ruleBasedPolicies?api-version=2024-10-01` | Candidate |
| Agent environments that aren't managed | Yes: `isManaged` | Not needed | Built: `MP.AIGOV.1060` |
| Package catalog count against inventory count | Inventory side only; the catalog is Microsoft Graph | Not needed | No new connection needed; not built |

What was checked:

- The [inventory schema](https://learn.microsoft.com/power-platform/admin/inventory-schema) lists the resource
  types in the table: apps, flows, agents, Power Pages sites, connectors, environments and environment groups. It
  lists no policy type and no tenant setting.
- The [permission reference](https://learn.microsoft.com/power-platform/admin/programmability-permission-reference)
  lists no data policy or tenant isolation permission.
- The [`pac governance` commands](https://learn.microsoft.com/power-platform/developer/cli/reference/governance)
  and the [Power Platform for Admins V2 actions](https://learn.microsoft.com/connectors/powerplatformadminv2/)
  cover rule-based policies, rule sets and cross-tenant connection reports. None reads a classic data policy or
  the tenant isolation setting. A cross-tenant connection report lists connections, not the setting, and
  generating one is a write, which this pack doesn't do.
- Microsoft documents PowerShell cmdlets for both:
  [`Get-AdminDlpPolicy`](https://learn.microsoft.com/powershell/module/microsoft.powerapps.administration.powershell/get-admindlppolicy)
  and [`Get-PowerAppTenantIsolationPolicy`](https://learn.microsoft.com/powershell/module/microsoft.powerapps.administration.powershell/get-powerapptenantisolationpolicy).
  The module [requires Windows PowerShell 5.x](https://learn.microsoft.com/power-platform/admin/powerapps-powershell);
  Maester 3.0 requires PowerShell 7.4 or later.
- Connector records in Resource Graph aren't available in GCC, GCC High or DoD
  ([inventory](https://learn.microsoft.com/power-platform/admin/power-platform-inventory)). Whether custom
  connectors appear among them is unconfirmed.

## Options, ranked (recommendation)

| Rank | Option | Tradeoff |
|---|---|---|
| 1 | Keep the manual checks; use ScubaGear for the SCuBA Power Platform baseline | No effort or new access, but no result in the Maester report |
| 2 | Check advanced connector policies over `api.powerplatform.com` | Automated, but they apply to [certified connectors only](https://learn.microsoft.com/power-platform/admin/advanced-connector-policies) and say nothing about classic data policies |
| 3 | Run the cmdlets in Windows PowerShell, export to a file, and let a test read the export | Covers data policies and tenant isolation, but results go stale and you run a second job |
| 4 | Call the admin center's backend (`api.bap.microsoft.com`) directly | Ruled out: no Microsoft REST reference was found, so it fails this pack's evidence rule |

## If option 2 is built

- **Authentication:** `Get-AzAccessToken -ResourceUrl 'https://api.powerplatform.com'`, as in 1066. GET only.
  Skip on 401, 403 and 404.
- **Authorization:** the permission reference lists none for rule-based policies, so the least-privileged
  permission is **unconfirmed**. The API uses delegated permissions; a service principal needs a
  [Power Platform RBAC role](https://learn.microsoft.com/power-platform/admin/programmability-authentication-v2).
- **Scale:** one tenant list plus assignment lookups. Paging behavior hasn't been checked.
- **Maintenance:** Microsoft marks the matching CLI commands as preview.

## Does Maester block a separate connection?

No block was found. Maester 3.0 lets a pack declare its own connector in `maester-pack.json` (`Connectors`, with
a connect and a test function, optionally opt-in), named `<Code>.<Name>`, for example `AIGOV.PowerPlatform`. Tests
that declare that service skip when it isn't connected. This comes from reading the source; it hasn't been tried.
It isn't needed for option 2, which reuses the Azure sign-in as 1066 does.

## Before you deploy (option 2)

| Area | Detail |
|---|---|
| Prerequisites | Azure sign-in in Maester; outbound access to `api.powerplatform.com` (already declared by the pack) |
| Permissions | Unconfirmed; record what a live run needed |
| Security | Read-only GET calls |
| Governance | A pass would mean an advanced connector policy exists, not that classic data policies are right |
| Known limits | Certified connectors only; no custom or HTTP connectors |

## Open questions

1. Which delegated permission or RBAC role reads rule-based policies?
2. Does the list response page?
3. Is there a tenant with advanced connector policies to sample?
4. Do custom connectors appear in the Resource Graph connector records?
5. Which catalog package types correspond to inventory agents, so the two counts compare like with like?
