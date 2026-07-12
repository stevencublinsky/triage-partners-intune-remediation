# Rollback Playbook — Triage Partners Intune Policy Pack

> **Owner:** Principal EMS Solutions Architect  
> **Classification:** INTERNAL — EMERGENCY USE ONLY  
> **Date:** 2026-07-12

---

## Emergency Contact

| Role | Contact | Escalation |
|------|---------|------------|
| IT Director | itdirector@triagepartners.com | Primary decision authority |
| System Engineer | sysengineer@triagepartners.com | Technical execution |
| Field Ops Manager | fieldops@triagepartners.com | Business impact assessment |

---

## Rollback Triggers

| Severity | Trigger | Action | SLA |
|----------|---------|--------|-----|
| **P1-Critical** | Break-glass account blocked by CA | Disable CA policy immediately | 15 minutes |
| **P1-Critical** | >20% devices fail app install | Full uninstall + halt deployment | 30 minutes |
| **P2-High** | >30% devices marked non-compliant | Investigate compliance policy | 4 hours |
| **P2-High** | Detection script false-positive | Patch detection + redeploy | 4 hours |
| **P3-Medium** | AMA heartbeat missing on >50% devices | Reinstall AMA package | 24 hours |
| **P3-Medium** | Sign-in frequency too aggressive | Adjust CA session controls | 24 hours |

---

## Rollback Procedures

### Procedure 1: Disable Conditional Access Policy

```powershell
# Connect with emergency credentials
Connect-MgGraph -Scopes "Policy.ReadWrite.ConditionalAccess"

# Disable the policy (do NOT delete — preserve for forensic analysis)
$Policy = Get-MgIdentityConditionalAccessPolicy -Filter "displayName eq 'CA-FieldTech-RiskLocation-Enforced'"
Update-MgIdentityConditionalAccessPolicy -ConditionalAccessPolicyId $Policy.Id `
    -BodyParameter @{ state = "disabled" }

# Verify
Get-MgIdentityConditionalAccessPolicy -ConditionalAccessPolicyId $Policy.Id | Select-Object DisplayName, State
```

### Procedure 2: Uninstall Win32 Application

```powershell
# In Intune Admin Center:
# Apps > [Your App] > Properties > Assignments
# Add target group to Uninstall section
# Set deadline to ASAP

# Verify uninstall on affected device
Get-Content "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneManagementExtension.log" | 
    Select-String "Uninstall"

# Confirm detection returns not-installed
& "C:\IntuneStaging\Detect-TriageApp.ps1"
$LASTEXITCODE  # Expected: 1
```

### Procedure 3: Revert RBAC Role Assignments

```powershell
Connect-MgGraph -Scopes "RoleManagement.ReadWrite.Directory"

# Remove specific assignment
$Role = Get-MgDirectoryRole -Filter "displayName eq 'Intune Administrator'"
$User = Get-MgUser -Filter "userPrincipalName eq 'itdirector@triagepartners.com'"
Remove-MgDirectoryRoleMemberByRef -DirectoryRoleId $Role.Id -DirectoryObjectId $User.Id

# Verify
Get-MgDirectoryRoleMember -DirectoryRoleId $Role.Id | ForEach-Object { Get-MgUser -UserId $_.Id }
```

### Procedure 4: Emergency Compliance Policy Override

```powershell
# Create emergency compliance policy that marks all devices compliant
# This is a temporary measure while investigating the root cause

$EmergencyPolicy = @{
    displayName = "EMERGENCY-All-Compliant-Override"
    passwordRequired = $false
    deviceThreatProtectionEnabled = $false
    osMinimumVersion = "10.0.19041"
}

New-MgDeviceManagementDeviceCompliancePolicy -BodyParameter $EmergencyPolicy

# Assign to all devices as Required
# After root cause is fixed, delete this emergency policy
```

### Procedure 5: AMA Agent Removal

```powershell
# Uninstall Azure Monitor Agent
$Uninstall = Get-WmiObject -Class Win32_Product | Where-Object { $_.Name -like "*Azure Monitor Agent*" }
if ($Uninstall) {
    msiexec /x $Uninstall.IdentifyingNumber /qn /norestart
}

# Clean up DCR association
# Remove-AzDataCollectionRuleAssociation (requires Az.Monitor module)
```

---

## Post-Rollback Checklist

- [ ] All affected users can sign in successfully
- [ ] Break-glass accounts verified functional
- [ ] App uninstalled from all affected devices (verify via detection script)
- [ ] Intune Management Extension logs collected and archived
- [ ] Incident ticket created with timeline and root cause analysis
- [ ] Stakeholder notification sent within 1 hour of P1 trigger
- [ ] Retrospective scheduled within 48 hours

---

## Forensic Log Collection

```powershell
# Collect all relevant logs from affected device
$LogSources = @(
    "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneManagementExtension.log"
    "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\TriagePartners_Policy.log"
    "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\TriagePartners_Detection.log"
    "C:\Windows\Logs\WindowsUpdate\"
    "C:\Windows\Temp\"
)

$ArchivePath = "C:\IntuneIncidentLogs\$(Get-Date -Format 'yyyyMMdd-HHmmss').zip"
Compress-Archive -Path $LogSources -DestinationPath $ArchivePath -Force
```
