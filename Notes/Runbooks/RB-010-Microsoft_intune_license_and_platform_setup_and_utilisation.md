# RB-010: Intune: licensing, hybrid join, auto-enrollment, compliance, BitLocker and admin access from a compliant device

Business Premium licensing, Entra hybrid join for CL01, automatic MDM enrollment by GPO, a compliance policy and BitLocker, and a Conditional Access policy that only lets admin roles be used from a compliant device. Admin work is reached over RDP to that device. Prerequisites: [RB-007](RB-007-Connecting_Entra_Connect_to_on-prem_AD.md) (Entra Connect Sync running) and [RB-009](RB-009-Entra_for_people_MFA_CA.md) (break-glass, `LIC-EntraP2`, baseline Conditional Access, PIM).

## Business Premium trial and licensing

I activated the Business Premium trial from Microsoft 365 admin center → search → Business Premium → Activate.

Recurring billing is off, so the trial expires on 1 Jan 2027 instead of converting to a paid subscription.

![Business Premium trial: active, recurring billing off (URL and account redacted)](images/rb-010-business-premium-trial.png)

Once the trial was active, I activated the Billing Administrator and License Administrator roles in PIM, then in Microsoft 365 admin center → Billing → Licenses assigned the licence to `LIC-EntraP2`. I confirmed the assignment in Entra admin center → Groups → `LIC-EntraP2` → Licenses.

![LIC-EntraP2 licences: Microsoft 365 Business Premium and Entra ID P2 (account redacted)](images/rb-010-lic-entrap2-licences.png)

## Hybrid join for CL01

With Hybrid Identity Administrator activated, I ran Entra Connect → **Configure device options** → **Configure Microsoft Entra hybrid join** → Windows 10 or later domain-joined devices, and configured the service connection point (SCP) for `chronos.lab` with the domain's enterprise admin credentials.

![Entra Connect device options: Configure Microsoft Entra hybrid join](images/rb-010-hybrid-join-device-options.png)

![SCP configuration for chronos.lab](images/rb-010-hybrid-join-scp.png)

![Hybrid join configuration complete](images/rb-010-hybrid-join-complete.png)

I rebooted CL01, then checked Entra → Devices for CL01's join type (Microsoft Entra hybrid joined) and its Registered value.

![CL01 dsregcmd /status: AzureAdJoined YES, DomainJoined YES (device IDs redacted)](images/rb-010-cl01-dsregcmd-hybrid-joined.png)

![Entra → Devices: CL01, Microsoft Entra hybrid joined (account redacted)](images/rb-010-cl01-entra-hybrid-joined.png)

## MDM user scope

With Intune Administrator activated, I set Entra → Mobility → Microsoft Intune → **MDM user scope** to **Some**, with `LIC-EntraP2` as the group.

![MDM user scope: Some, LIC-EntraP2 (account redacted)](images/rb-010-mdm-user-scope.png)

## Automatic enrollment by GPO

On DC01, in Group Policy Management, I created a GPO linked to the Workstations OU and set Computer Configuration → Administrative Templates → Windows Components → MDM → **Enable automatic MDM enrollment using default Microsoft Entra credentials** to Enabled, with credential type **User Credential**.

![GPO linked to the Workstations OU](images/rb-010-gpo-linked-workstations.png)

![Enable automatic MDM enrollment: Enabled, User Credential](images/rb-010-gpo-auto-enrollment-user-credential.png)

On CL01 I ran `gpupdate /force`, signed out and signed back in as user.01.

## Enrolling CL01

Enrollment was blocked by the "Require MFA for all users" policy (policy 1). The full investigation is in [KB-008](../KBArticles/KB-008-Failure_in_user_enrollment_after_hybrid_join.md). The fix needed three steps.

1. Create the Microsoft Intune Enrollment service principal, which didn't exist in the tenant, so that it could be excluded from policy 1. From DC01:

   ```powershell
   Connect-MgGraph -Scopes "Application.ReadWrite.All"
   Invoke-MgGraphRequest -Method POST -Uri "v1.0/servicePrincipals" -Body @{ appId = "d4ebce55-015a-49b5-a083-c84d1797ae8c" }
   ```

   Then refresh the Entra portal and add **Microsoft Intune Enrollment** as an excluded target resource on policy 1.

2. Refresh CL01's Primary Refresh Token and force an enrollment attempt from an elevated PowerShell:

   ```powershell
   dsregcmd /refreshprt
   & "$env:windir\system32\deviceenroller.exe" /c /AutoEnrollMDM
   ```

3. Confirm the result. Check that the enrollment task exists in Task Scheduler, and that Event Viewer → DeviceManagement-Enterprise-Diagnostics-Provider → **Enrollment** has event **75** (enrollment succeeded). Then sync from Settings → Accounts → Access work or school → the Default Directory connection → Info → Sync, and confirm that the device appears in the Intune admin center.

![Task Scheduler: enrollment task created by the enrollment client](images/rb-010-cl01-enrollment-task.png)

![Intune → Windows devices: CL01, managed by Intune, Corporate, Compliant (account redacted)](images/rb-010-cl01-intune-compliant.png)

## Compliance and BitLocker policies

The `EnsureBitLockerProtection` configuration profile and the `Chronos_compliance_windows10andlater` compliance policy never reached the Entra-joined laptop. Repeated syncs didn't help, and neither did analysing `MDMDiagReport.html`. Both policies were assigned to `LIC-EntraP2`, a **user** group. The same two policies had reached CL01.

![Compliance policy device health: BitLocker and Secure Boot required (account redacted)](images/rb-010-compliance-policy-device-health.png)

![EnsureBitLockerProtection: every setting succeeded on CL01 (account redacted)](images/rb-010-bitlocker-profile-success.png)

![Intune troubleshooting: both policies targeted by User (account redacted)](images/rb-010-troubleshoot-user-targeting.png)

I created a dynamic **device** group, `DEV-Windows-Corporate`:

```
(device.deviceOSType -eq "Windows") -and (device.deviceOwnership -eq "Company")
```

I assigned both policies to it, alongside `LIC-EntraP2`. After that, both policies applied.

![The laptop's Chronos compliance settings, all compliant after the device-group assignment (account redacted)](images/rb-010-laptop-compliance-after-device-group.png)

The root cause isn't proven. Two things changed at once: the new device-group assignment, and roughly ten hours of elapsed time. So there are two candidate causes:

- **User targeting:** the user-group assignment wasn't delivering to this device.
- **Propagation lag:** managed.admin was a brand-new account, and user-targeted delivery for a new account can lag. user.01 had been in `LIC-EntraP2` for days before CL01 enrolled, so CL01 never hit that lag.

The design conclusion holds either way: settings that protect the **device** (BitLocker, compliance) go to device groups, and user settings go to user groups.

## Verifying BitLocker

A compliant result isn't proof of encryption, so I checked the laptop itself:

```powershell
manage-bde -status C:
manage-bde -protectors -get C:
```

The laptop showed Fully Encrypted with Protection On, and two protectors: **TPM** and **Numerical Password**. The Numerical Password ID matched the Key ID under Entra → Devices → DESKTOP-QUDTJHQ → BitLocker keys.

### PCR 0, 2, 4, 11 fallback

The TPM protector's PCR validation profile was **0, 2, 4, 11**. CL01's is **7, 11**, which means it uses Secure Boot for integrity validation. On the laptop, the firmware's boot log was missing an entry Windows expects (event 815). So BitLocker couldn't bind to Secure Boot (PCR 7) and fell back to the legacy profile, which uses raw firmware measurements instead of Secure Boot's signature policy.

![The laptop's BitLocker protectors: PCR validation profile 0, 2, 4, 11 (ID and recovery password redacted)](images/rb-010-laptop-pcr-0-2-4-11.png)

![Event 815: BitLocker cannot use Secure Boot because the expected TCG log separator entry is missing](images/rb-010-laptop-event-815.png)

The disk is still protected. The risk is that anything changing those measurements makes the laptop ask for its **48-digit recovery key** at the next boot: a BIOS update (PCR 0), a docking station or GPU option ROM (PCR 2), or a changed boot order or boot device (PCR 4).

Prevention: suspend BitLocker before a firmware update. Windows Update does this for its own firmware updates, but vendor BIOS tools may not.

```powershell
Suspend-BitLocker -MountPoint C: -RebootCount 1
```

The compliance policy passed Secure Boot while BitLocker couldn't use it: "Secure Boot is on" and "BitLocker relies on Secure Boot" are two different facts.

## Compliant device for admin roles

With a managed, compliant device available, I created **Require compliant device for admin roles**:

| Setting          | Value                                                                                               |
| ---------------- | --------------------------------------------------------------------------------------------------- |
| Users            | The 9 admin directory roles (the same list as "Require MFA for admin roles"), excluding break-glass |
| Target resources | All resources, excluding Microsoft Intune Enrollment                                                |
| Grant            | Require device to be marked as compliant                                                            |
| Starting state   | Report-only, to measure the blast radius first                                                      |

The policy targets **roles**, so it only applies to a sign-in while one of those roles is **active** in PIM. Admin roles on `imran-admin` are eligible, not permanent.

## Reaching the compliant device over RDP

The compliant laptop (DESKTOP-QUDTJHQ) isn't practical for continuous work, so admin work is done over RDP from the main laptop.

On DESKTOP-QUDTJHQ:

1. Settings → System → Remote Desktop → On.

2. Add the admin account to Remote Desktop Users. The Settings "Add user" dialog can't resolve Entra accounts, because it only searches local accounts and on-prem AD. So use an elevated command prompt:

   ```
   net localgroup "Remote Desktop Users" /add "AzureAD\imran-admin@<tenant>.onmicrosoft.com"
   net localgroup "Remote Desktop Users"
   ```

   This gives `imran-admin` the right to RDP, but not local admin rights on the laptop.

   ![Remote Desktop Users: AzureAD\\Imran'sAdminAccount added (UPN redacted)](images/rb-010-rdp-users-group.png)

On the main laptop:

1. `mstsc` → Show Options → Advanced → tick **Use a web account to sign in to the remote computer**.
2. General → **Save As** `admin-jumpbox.rdp`. The setting is stored in the file as `enablerdsaadauth:i:1`, so it can't be forgotten on the next connection.
3. Connect to DESKTOP-QUDTJHQ and sign in as `imran-admin`, which includes MFA.

**Why the web account and not the classic prompt:** with the classic prompt, Network Level Authentication has the **remote PC** check the credentials before it builds the session, normally by asking a domain controller using Kerberos or NTLM. DESKTOP-QUDTJHQ is Entra-joined and has no DC. Checking an Entra account between two PCs (PKU2U) only works if **both** are Entra-joined, and the main laptop isn't. So the classic prompt fails even with the correct password. With the web account, the client signs in to **Entra directly** and passes a token to the remote PC. That means MFA and Conditional Access apply to the RDP connection itself.

![Classic prompt: the logon attempt fails with correct credentials (UPN redacted)](images/rb-010-rdp-classic-prompt-fails.png)

The RDP sign-in comes from the main laptop. It has no device ID, it's neither compliant nor managed, and the browser shows as Edge 18 (the embedded web sign-in window):

![RDP sign-in: multifactor authentication, success (IDs and UPN redacted)](images/rb-010-rdp-signin-basic.png)

![RDP sign-in device info: no device ID, not compliant, not managed](images/rb-010-rdp-signin-device.png)

## Verification in report-only

| Test                                  | Device          | Role active  | Report-only result | Why                                                                     |
| ------------------------------------- | --------------- | ------------ | ------------------ | ----------------------------------------------------------------------- |
| RDP connection                        | Main laptop     | No           | Not applied        | User not matched; resource (Microsoft Remote Desktop) matched           |
| RDP connection                        | Main laptop     | Yes          | Failure            | User and resource matched; device unknown, so the grant isn't satisfied |
| Portal in Edge inside the RDP session | DESKTOP-QUDTJHQ | Yes          | Success            | Compliant, managed, Entra joined                                        |
| Break-glass in Chrome                 | Main laptop     | Permanent GA | Not applied        | Direct exclusion                                                        |

The policy covers the RDP connection itself, not just the portal:

![RDP with no active role: user not matched, Microsoft Remote Desktop matched](images/rb-010-rdp-no-role-not-matched.png)

![RDP with a role active: report-only Failure](images/rb-010-rdp-role-active-reportonly-failure.png)

![RDP with a role active: device unknown, grant not satisfied (location redacted)](images/rb-010-rdp-role-active-grant-not-satisfied.png)

The admin sign-in from inside the session comes from the compliant device:

![Inside the RDP session: compliant, managed, Entra joined (device ID redacted)](images/rb-010-insession-device-compliant.png)

![Inside the RDP session: report-only Success](images/rb-010-insession-reportonly-success.png)

Break-glass still works from an unmanaged device:

![Break-glass sign-in from Chrome on the main laptop (IDs and UPN redacted)](images/rb-010-breakglass-signin.png)

![Break-glass: not matched because of the direct exclusion](images/rb-010-breakglass-direct-exclusion.png)

## Order of operations

1. Connect over RDP **before** activating any admin role. With no active role, the policy doesn't apply to the unmanaged client.
2. Activate the role in PIM from Edge **inside** the RDP session.
3. Do all admin work inside the session.
4. Deactivate the role before disconnecting.

If a role is still active when connecting, the RDP sign-in is blocked. Recovery, in order:

1. Deactivate the role from an RDP session that's already open.
2. Sign in at DESKTOP-QUDTJHQ itself and deactivate the role there.
3. Wait for the activation to expire. Test roles were activated for 30 minutes.
4. Break-glass, as a logged emergency only.

## Enforcement

I switched the policy **On**. Before testing, I opened an RDP session and kept it open, then activated Billing Administrator inside it for 30 minutes. I then signed in to the Entra portal as `imran-admin` from Chrome on the main laptop, and the sign-in was blocked with **53000**:

![Chrome on the main laptop: "You can't get there from here" (UPN redacted)](images/rb-010-enforced-53000-block-page.png)

I investigated the block from inside the RDP session:

![Sign-in failure 53000: device not in required state (IDs redacted)](images/rb-010-enforced-53000-signin.png)

![53000 sign-in device info: not compliant, not managed](images/rb-010-enforced-device-noncompliant.png)

![Conditional Access: Require compliant device = Failure (enforced)](images/rb-010-enforced-ca-failure.png)

## Troubleshooting

- **53000 in Chrome on a compliant device:** Chrome can't pass the device identity to Entra without the **Windows Accounts** extension, so a compliant device still fails. Install the extension or use Edge.
- **RDP shows the classic password prompt and fails:** the web account option wasn't set for this connection. Use the saved `.rdp` file.
- **No prompt when reconnecting over RDP:** the client reused its Entra session silently. Look for the sign-in under **User sign-ins (non-interactive)**. Conditional Access still evaluates it.
- **"Not applied" when you expected a result:** open the policy in the sign-in's Conditional Access or Report-only tab. Each assignment shows Matched or Not matched with the reason. The usual cause is a role that was activated after the sign-in.

## Known gaps

- Every break-glass sign-in should raise an alert. Break-glass is excluded from every policy, so nothing else would notice it being used. There's no alert rule yet. The standard design is Entra sign-in logs → diagnostic setting → Log Analytics workspace → log search alert rule matching the break-glass **object ID** (a UPN can be renamed by an attacker with Global Admin) → action group. It needs an Azure subscription, which the lab doesn't have, so it was deferred on cost. A free alternative, a scheduled Graph script on DC01, was considered and dropped: it polls (delayed alerts) and fails silently if DC01 is down.
- The laptop's BitLocker is bound to PCR 0, 2, 4, 11, so a BIOS update without suspending BitLocker will trigger recovery.
- The root cause of the policy-targeting failure is unproven (user targeting vs propagation lag).
- RDP clipboard redirection is on for the jump box. I used it to move the Autopilot hash into the session ([RB-011](RB-011-Autopilot_enrollment.md)), but it also means files and text can move from the compliant admin device to the unmanaged main laptop. Turning it off in `admin-jumpbox.rdp` only changes the client. Enforcing it needs a policy on DESKTOP-QUDTJHQ itself.
