# Triage Partners — Intune Policy Pack Remediation

> **Classification:** INTERNAL — DEPLOYMENT READY  
> **Architect:** Principal EMS Solutions Architect  
> **Date:** 2026-07-12  
> **Review Cycle:** Quarterly

---

## Overview

This repository contains the complete, production-grade remediation of the **Triage Partners Intune Policy Configuration Pack**. The original policy pack contained critical security and operational vulnerabilities that would cause production failures, expose secrets, and create compliance gaps at scale.

This remediation addresses **7 Critical**, **5 Warning**, and **3 Informational** findings with corrected JSON schemas, modernized PowerShell modules, architecture-aware detection scripts, and a full deployment orchestration framework.

---

## Critical Findings Resolved

| ID | Finding | Resolution |
|----|---------|------------|
| F-01 | Hardcoded Log Analytics Workspace Key | Azure Monitor Agent (AMA) + DCR; Managed Identity auth |
| F-02 | Malformed RBAC Custom Role JSON | Separated Azure AD Directory Roles from Intune Custom Roles |
| F-03 | Deprecated AzureAD PowerShell Module | Migrated to `Microsoft.Graph` SDK v2.x |
| F-04 | Deprecated Microsoft Monitoring Agent (MMA) | Replaced with Azure Monitor Agent (AMA) |
| F-05 | Invalid WinGet Package Identifiers | ODT repackaged as Win32 with proper detection |
| F-06 | Conditional Access Logic Flaw | Rebuilt with `deviceFilter` rule-based filtering |
| F-07 | Non-existent Log Analytics KQL Tables | Corrected to `Heartbeat`, `IntuneOperationalLogs`, DCR tables |

---

## Repository Structure

```
triage-partners-intune-remediation/
├── README.md                          # This file
├── docs/
│   ├── AUDIT-REPORT.md               # Full compliance audit findings
│   ├── DEPLOYMENT-GUIDE.md           # Step-by-step deployment procedures
│   └── ROLLBACK-PLAYBOOK.md          # Emergency rollback procedures
├── policies/
│   ├── conditional-access/
│   │   ├── Policy2-ConditionalAccess-Remediated.json
│   │   └── Policy2-SchemaValidation.ps1
│   ├── rbac/
│   │   ├── Policy4-IntuneCustomRole-Remediated.json
│   │   ├── Policy4-DirectoryRoles-Remediated.ps1
│   │   └── Policy4-SchemaValidation.ps1
│   ├── compliance/
│   │   └── Policy1-DeviceCompliance-Remediated.json
│   ├── autopilot/
│   │   └── Policy3-Autopilot-Remediated.json
│   └── apps/
│       ├── Policy6-Win32App-Remediated.json
│       └── Policy6-WinGet-Corrections.json
├── scripts/
│   ├── modules/
│   │   └── TriagePartners-LoggingStandard.psm1
│   ├── deployment/
│   │   └── Deploy-TriagePolicyPack.ps1
│   ├── detection/
│   │   └── Detect-TriageApp.ps1
│   ├── install/
│   │   └── Install-TriageApp.ps1
│   ├── monitor/
│   │   └── Deploy-AzureMonitorAgent.ps1
│   └── autopilot/
│       └── Get-AutopilotHash.ps1
├── tests/
│   ├── Test-LoggingStandard.ps1
│   ├── Test-DetectionScript.ps1
│   ├── Test-ConditionalAccessJSON.ps1
│   ├── Test-RBACJSON.ps1
│   └── Test-Idempotency.ps1
├── .github/
│   └── workflows/
│       └── validate-policies.yml     # CI: JSON schema validation
└── .gitignore
```

---

## Quick Start

### Prerequisites

- Microsoft Graph PowerShell SDK v2.28.0+
- Intune Administrator or Global Administrator role
- App Registration with certificate-based auth (recommended) or interactive OAuth
- Break-Glass security group created before deployment

### Install Dependencies

```powershell
Install-Module Microsoft.Graph -Scope AllUsers -Force
Install-Module Pester -Force  # For test execution
```

### Deploy

```powershell
# Interactive (initial setup)
.\scripts\deployment\Deploy-TriagePolicyPack.ps1 `
    -TenantId "triagepartners.onmicrosoft.com" `
    -UseInteractiveAuth `
    -BreakGlassGroupName "Break-Glass-Admins"

# Certificate-based (CI/CD pipeline)
.\scripts\deployment\Deploy-TriagePolicyPack.ps1 `
    -TenantId "triagepartners.onmicrosoft.com" `
    -ClientId "YOUR-APP-ID" `
    -CertificateThumbprint "CERT-THUMBPRINT" `
    -BreakGlassGroupName "Break-Glass-Admins"
```

### Run Validation Tests

```powershell
Invoke-Pester .\tests\ -Output Detailed
```

---

## Deployment Phases

| Phase | Group Size | CA State | Approval Gate | Monitoring |
|-------|-----------|----------|---------------|------------|
| **Pilot** | 10 devices | Report-Only | IT Director | 7 days |
| **Phase 1** | 100 devices | Enabled | Field Ops Manager | 14 days |
| **Phase 2** | 250 devices | Enabled | CFO + IT Director | 14 days |
| **Phase 3** | 400 devices | Enabled | Executive stakeholder | 30 days |

---

## Security Posture

| Secret Type | Original | Remediated |
|-------------|----------|------------|
| Log Analytics Key | Hardcoded in script | **Eliminated** — AMA + Managed Identity |
| Azure AD Credentials | `Connect-AzureAD` | **Certificate-based OAuth** |
| Break-Glass Group ID | Hardcoded in JSON | **Dynamic resolution at deploy time** |
| App Client Secret | N/A | **Not needed** — Certificate auth only |

---

## License

Internal Use Only — Triage Partners
