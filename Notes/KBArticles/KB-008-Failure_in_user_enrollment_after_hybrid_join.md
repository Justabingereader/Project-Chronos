# KB-008: Hybrid-joined device won't auto-enroll in Intune (event 76)

Symptom: CL01 doesn't appear under Devices in the Microsoft Intune admin center. The DeviceManagement-Enterprise-Diagnostics-Provider **Enrollment** log in Event Viewer shows event 76 (auto-enrollment failed) about every five minutes.

![Enrollment log: event 76 every five minutes](images/kb-008-event-76.png)

Environment: Local directory hosted on DC01 (Windows Server 2025 on Hyper-V), Microsoft Entra Connect Sync on DC01, hybrid-joined CL01 (Windows 11 Enterprise Evaluation), Microsoft Entra admin center, Microsoft Intune admin center (Business Premium trial assigned through LIC-EntraP2, MDM user scope LIC-EntraP2, auto-enrollment GPO on OU=Workstations with User Credential).

Cause: The non-interactive enrollment sign-in clashed with Conditional Access policy 1 (Require MFA for all users, all resources). The enrollment task runs in the background, so it can't answer an MFA prompt. Confirmed by the sign-in log and the device's AAD log. A contributing but unconfirmed cause was a stale PRT: CL01 hybrid-joined before the licence and MDM scope existed, so its token carried no MdmUrl, MdmTouUrl or MdmComplianceUrl.

Evidence: Event 76 with HRESULT 0x80004005 in the **Enrollment** channel (the Admin channel showed nothing). user.01's sign-in at 19:18 was Interrupted, with "Require MFA for all users" = Failure on its Conditional Access tab.

![user.01 sign-in at 19:18: Interrupted, MFA required (request and correlation IDs redacted)](images/kb-008-signin-interrupted.png)

![Conditional Access tab: Require MFA for all users = Failure](images/kb-008-signin-ca-failure.png)

AAD/Operational event 1098 on CL01: `interaction_required`, MFA needed for the Intune enrollment resource (`enrollment.manage-beta.microsoft...`).

![AAD event 1098: interaction_required for the enrollment resource (trace and correlation IDs redacted)](images/kb-008-aad-1098.png)

`dsregcmd /status` showed the PRT last updated at 18:08 (before the MDM scope was set) and empty MDM URLs. The failed PRT attempt at 18:47 came from a sign-in as the domain Administrator, which isn't a synced account.

![SSO state: PRT from 18:08, failed attempt as Administrator@chronos.lab (IDs redacted)](images/kb-008-stale-prt.png)

![Tenant details: MdmUrl, MdmTouUrl and MdmComplianceUrl empty (tenant ID redacted)](images/kb-008-mdmurl-empty.png)

Fix: A forced token refresh with `dsregcmd /refreshprt` in a normal (non-elevated) PowerShell window filled in the MDM URLs.

![After dsregcmd /refreshprt: MDM URLs present (tenant ID redacted)](images/kb-008-mdmurl-after-refresh.png)

The Microsoft Intune Enrollment service principal didn't exist in the tenant, so it couldn't be excluded from the policy. I created it through Microsoft Graph (`POST servicePrincipals` with appId `d4ebce55-015a-49b5-a083-c84d1797ae8c`). This needed a work account (imran-admin): the personal Microsoft account was refused with "This API is not supported for MSA accounts".

```powershell
Connect-MgGraph -Scopes "Application.ReadWrite.All"
Invoke-MgGraphRequest -Method POST -Uri "v1.0/servicePrincipals" -Body @{ appId = "d4ebce55-015a-49b5-a083-c84d1797ae8c" }
```

![Service principal created: Microsoft Intune Enrollment (IDs redacted)](images/kb-008-service-principal.png)

I then excluded Microsoft Intune Enrollment from policy 1's target resources, as a temporary mitigation until Windows Hello for Business is set up. The next attempt succeeded at 19:53 (event 75), and CL01 reported a successful sync at 19:58.

![Event 75 at 19:53: enrollment succeeded (3013 is virtual-TPM attestation noise)](images/kb-008-event-75.png)

![CL01: managed by Default Directory, sync successful (Exchange ID redacted)](images/kb-008-managed.png)

Prevention: Have the licence, MDM scope and auto-enrollment GPO in place before a device hybrid-joins, so its first token already carries the MDM URLs (the Entra-joined second laptop enrolled first time this way), and replace the Intune Enrollment exclusion with Windows Hello for Business.
