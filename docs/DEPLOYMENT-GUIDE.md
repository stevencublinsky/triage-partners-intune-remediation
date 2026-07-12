# Deployment Guide — Triage Partners Intune Policy Pack

> **Owner:** Principal EMS Solutions Architect  
> **Audience:** Deployment Engineers, System Engineers  
> **Date:** 2026-07-12

---

## Pre-Deployment Checklist

### Prerequisites

- [ ] Microsoft Graph PowerShell SDK v2.28.0+ installed
- [ ] Pester 5.0+ installed (for validation tests)
- [ ] Intune Administrator or Global Administrator role
- [ ] App Registration created with certificate-based auth (recommended)
- [ ] Break-Glass security group created and populated with emergency access accounts
- [ ] Named locations configured in Entra ID (`AllTrusted` for office IPs + VPN)
- [ ] Azure Key Vault deployed with Log Analytics workspace secrets (for AMA)
- [ ] Data Collection Rule (DCR) created for AMA association

### Validation Tests

Run all validation tests before any deployment:

```powershell
Invoke-Pester .\tests\ -Output Detailed
```

All tests must pass before proceeding.

---

## Deployment Sequence

### Step 1: Deploy Logging Module

Copy the logging module to the target staging directory:

```powershell
$StagingPath = "C:\IntuneStaging"
New-Item -ItemType Directory -Path $StagingPath -Force
Copy-Item .\scripts\modules\TriagePartners-LoggingStandard.psm1 $StagingPath\ -Force
```

### Step 2: Deploy Conditional Access Policy (Pilot Mode)

```powershell
.\scripts\deployment\Deploy-TriagePolicyPack.ps1 `
    -TenantId "triagepartners.onmicrosoft.com" `
    -UseInteractiveAuth `
    -BreakGlassGroupName "Break-Glass-Admins"
```

**Verify:**
- Navigate to Entra admin center > Protection > Conditional Access
- Confirm `CA-FieldTech-RiskLocation-Enforced` exists with state `Report-only`
- Verify break-glass group appears in Excluded users/groups

### Step 3: Deploy RBAC Roles

The deployment script handles both directory roles and Intune custom roles:

**Verify Directory Roles:**
```powershell
Get-MgDirectoryRoleMember -DirectoryRoleId (Get-MgDirectoryRole -Filter "displayName eq 'Intune Administrator'").Id
```

**Verify Intune Custom Role:**
```powershell
Get-MgDeviceManagementRoleDefinition -Filter "displayName eq 'Field Operations Viewer'"
```

### Step 4: Deploy Win32 Application (Microsoft 365 Apps)

1. Download Office Deployment Tool (ODT) from Microsoft
2. Create `configuration.xml` for enterprise deployment
3. Run ODT in `/download` mode to cache source files
4. Package as `.intunewin` using Microsoft Win32 Content Prep Tool
5. Upload to Intune and assign using parameters from `policies/apps/Policy6-Win32App-Remediated.json`
6. Attach `scripts/detection/Detect-TriageApp.ps1` as custom detection rule

### Step 5: Deploy Azure Monitor Agent

1. Package `scripts/monitor/Deploy-AzureMonitorAgent.ps1` as Win32 app
2. Deploy to field technician device groups as Required
3. Verify heartbeat in Log Analytics workspace (`Heartbeat` table)
4. Associate devices with Data Collection Rule via Azure Policy or manual assignment

### Step 6: Deploy Compliance Policy

Import `policies/compliance/Policy1-DeviceCompliance-Remediated.json` via Intune admin center or Graph API.

### Step 7: Configure Autopilot

Import `policies/autopilot/Policy3-Autopilot-Remediated.json` profile and deploy hash collection script from `scripts/autopilot/Get-AutopilotHash.ps1`.

---

## Post-Deployment Validation

### Smoke Tests

| Test | Command / Method | Expected Result |
|------|-----------------|-----------------|
| CA Report-Only | Entra sign-in logs > Conditional Access tab | 0 unexpected blocks for 7 days |
| App Installation | Intune > Apps > Install status | 100% success on pilot devices |
| Detection Script | Run `Detect-TriageApp.ps1` locally as SYSTEM | Exit 0, STDOUT = "Found" |
| AMA Heartbeat | Log Analytics > `Heartbeat` table | Records from all pilot devices |
| RBAC Access | Sign in as Field Ops Manager | Read-only device/compliance access only |
| Break-Glass | Sign in as break-glass from untrusted location | Successful, bypasses CA policy |

### Sign-Off Gates

| Phase | Approver | Evidence Required |
|-------|----------|-------------------|
| Pilot | IT Director | 7 days of clean sign-in logs, 100% app install success |
| Phase 1 | Field Ops Manager | 14 days of clean logs, 0 support tickets related to policy |
| Phase 2 | CFO + IT Director | Compliance audit pass, RBAC access verified |
| Phase 3 | Executive Stakeholder | Full security review, penetration test pass |

---

## Rollback Procedures

See `docs/ROLLBACK-PLAYBOOK.md` for emergency rollback procedures.
