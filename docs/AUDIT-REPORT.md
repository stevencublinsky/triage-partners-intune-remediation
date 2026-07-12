# Triage Partners Intune Policy Pack — Compliance Audit Report

> **Auditor:** Principal EMS Solutions Architect  
> **Date:** 2026-07-12  
> **Scope:** 7 Intune Policies | 400 Users | Field Technician Mobile Fleet

---

## Executive Summary

The Triage Partners policy pack presents a foundational Intune architecture but contains **critical security and operational vulnerabilities** that will cause production failures, expose secrets, and create compliance gaps at scale. The pack relies on deprecated PowerShell modules, deprecated agents, malformed RBAC JSON, invalid WinGet identifiers, and non-existent Log Analytics tables.

---

## Risk Matrix

| ID | Finding | Severity | Policy |
|----|---------|----------|--------|
| F-01 | Hardcoded Log Analytics Workspace Key in PowerShell script | **Critical** | Policy 7 |
| F-02 | Malformed RBAC Custom Role JSON (mixed Azure AD Graph + Intune) | **Critical** | Policy 4 |
| F-03 | Deprecated AzureAD PowerShell module (`Connect-AzureAD`) | **Critical** | Policy 4 |
| F-04 | Deprecated Microsoft Monitoring Agent (MMA) | **Critical** | Policy 7 |
| F-05 | Invalid WinGet Package Identifiers | **Critical** | Policy 6 |
| F-06 | Conditional Access logic flaw — excludes compliant devices | **Critical** | Policy 2 |
| F-07 | Non-existent Log Analytics KQL tables | **Critical** | Policy 7 |
| F-08 | No detection scripts or return code mapping for Win32 | **Critical** | Policy 6 |
| F-09 | Weak device compliance: `deviceDefault` password, 15min lock | **Warning** | Policy 1 |
| F-10 | Autopilot `deviceUsageType: shared` for field techs | **Warning** | Policy 3 |
| F-11 | Public network access on Log Analytics workspace | **Warning** | Policy 7 |
| F-12 | No process conflict detection in installation logic | **Warning** | Policy 6 |
| F-13 | No 32-bit/64-bit registry redirection awareness | **Warning** | All |
| F-14 | No enterprise logging standard | **Warning** | All |
| F-15 | No network state checking before large downloads | **Warning** | Policy 3, 7 |
| F-16 | Autopilot hash script lacks error handling and logging | **Warning** | Policy 3 |
| F-17 | Remote Assistance ticket lifetime 8 hours | **Informational** | Policy 5 |
| F-18 | Hardcoded support contact in Autopilot error message | **Informational** | Policy 3 |

---

## Detailed Findings

### F-01 / F-04 / F-07: Policy 7 — Azure Monitor Integration (Critical)

**Finding:** The Azure Monitor integration is architecturally unsound for a 2026 production environment:
- **MMA Deprecation:** Deploys legacy Microsoft Monitoring Agent (`MMASetup-AMD64.exe`). Microsoft deprecated MMA in favor of **Azure Monitor Agent (AMA)**.
- **Secret Exposure:** Workspace Key is hardcoded in the PowerShell script. Intune scripts are readable by local administrators via the IME cache (`C:\Program Files (x86)\Microsoft Intune Management Extension\Policies\Scripts`).
- **Invalid KQL Schema:** Queries reference `IntuneDeviceComplianceOrg`, `IntuneAuditLogs`, and `IntuneDevices` — these are **not native Log Analytics tables**. Intune diagnostic data is sent to `IntuneOperationalLogs` or must be queried via Microsoft Graph.

**Remediation:** Replace with AMA deployed as Win32 app, using Azure AD identity + Data Collection Rule (DCR) association. No secrets in code.

### F-02 / F-03: Policy 4 — RBAC Role Assignments (Critical)

**Finding:**
- **Deprecated Module:** Uses `Connect-AzureAD` and `Get-AzureADDirectoryRole`. The AzureAD module is deprecated.
- **Malformed Custom Role JSON:** The `Field Operations Viewer` role attempts to combine Azure AD Graph permissions (`microsoft.directory/...`) with Intune RBAC permissions (`microsoft.intune/...`) in a single JSON payload. These are **separate systems** with different endpoints.

**Remediation:** Migrate to Microsoft Graph PowerShell SDK. Separate Azure AD Directory Roles from Intune Custom Roles with correct `resourceActions` schema.

### F-06: Policy 2 — Conditional Access (Critical)

**Finding:** The location-based Conditional Access policy contains a dangerous logic flaw:
```json
"deviceStates": {
  "includeStates": ["All"],
  "excludeStates": ["domainJoined", "compliant"]
}
```
Exclusion states are evaluated with **OR** logic. A stolen, compliant device accessing from a high-risk country is **not subject to this policy** and could evade controls.

**Remediation:** Replace `deviceStates` with `deviceFilter` using rule-based filtering. Compliant devices remain in scope for risky-location enforcement.

### F-05 / F-08: Policy 6 — Standard App Deployment (Critical)

**Finding:**
- `Microsoft.Office365ProPlus` is **not** a valid WinG

**Remediation:** Repackage ODT as Win32 app with custom `configuration.xml`, proper detection script, and return code mapping.

---

## Remediation Status

| Finding | Status | Artifact |
|---------|--------|----------|
| F-01 | Resolved | `scripts/monitor/Deploy-AzureMonitorAgent.ps1` |
| F-02 | Resolved | `policies/rbac/Policy4-IntuneCustomRole-Remediated.json` |
| F-03 | Resolved | `scripts/deployment/Deploy-TriagePolicyPack.ps1` |
| F-04 | Resolved | `scripts/monitor/Deploy-AzureMonitorAgent.ps1` |
| F-05 | Resolved | `policies/apps/Policy6-Win32App-Remediated.json` |
| F-06 | Resolved | `policies/conditional-access/Policy2-ConditionalAccess-Remediated.json` |
| F-07 | Resolved | `scripts/monitor/Deploy-AzureMonitorAgent.ps1` |
| F-08 | Resolved | `scripts/detection/Detect-TriageApp.ps1` |
| F-09 | Resolved | `policies/compliance/Policy1-DeviceCompliance-Remediated.json` |
| F-10 | Resolved | `policies/autopilot/Policy3-Autopilot-Remediated.json` |
| F-11 | Documented | Add Private Link in production (manual step) |
| F-12 | Resolved | `scripts/install/Install-TriageApp.ps1` |
| F-13 | Resolved | `scripts/detection/Detect-TriageApp.ps1` |
| F-14 | Resolved | `scripts/modules/TriagePartners-LoggingStandard.psm1` |
| F-15 | Resolved | `scripts/monitor/Deploy-AzureMonitorAgent.ps1` |
| F-16 | Resolved | `scripts/autopilot/Get-AutopilotHash.ps1` |
| F-17 | Acknowledged | Reduce to 4 hours per enterprise baseline |
| F-18 | Acknowledged | Move to centralized config store |
