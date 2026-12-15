# RB-011: Autopilot: hardware hash import, dynamic device group, user-driven Entra join and MFA on join

Windows Autopilot for a new Hyper-V VM, AutopilotTest: capturing the hardware hash, importing it into Intune, a dynamic device group on the ZTDId, a user-driven Microsoft Entra joined deployment profile, compliance, and a Conditional Access policy that requires MFA to register or join devices. Prerequisite: [RB-010](RB-010-Microsoft_intune_license_and_platform_setup_and_utilisation.md) (licensing, MDM user scope, the compliance policy and the compliant device for admin roles, reached over RDP).

## Building the VM

To implement and verify Autopilot enrollment through Intune, I created a new Hyper-V VM, AutopilotTest:

| Setting | Value |
| --- | --- |
| Generation | 2 |
| vCPUs | 2 |
| RAM | 4 GB |
| Disk | 64 GB, dynamically expanding |
| Network | The host laptop's Default Switch, for internet access |
| Install media | Windows 11 ISO |
| Security | Secure Boot on with the **Microsoft Windows** template, then TPM enabled |

## Capturing the hardware hash

I started AutopilotTest, and at the OOBE username sign-in page I pressed **Shift + F10** to open a shell, started PowerShell and ran:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned
Install-Script -Name Get-WindowsAutopilotInfo -Force
Get-WindowsAutopilotInfo -Online
```

This opened a sign-in prompt. Signing in as user.01 was blocked with "You can't get there from here" (53000). The sign-in log (Microsoft Graph Command Line Tools, status **Interrupted**) showed two policies failing on the Conditional Access tab:

| Policy | Result | Why |
| --- | --- | --- |
| Require MFA for all users | Failure | MFA not done yet. This one could have been satisfied by completing MFA |
| Chronos Device Compliance | Failure | Require compliant device. The VM wasn't registered, so it had no compliance state in Entra |

Every other policy, including the admin-role and register/join policies, was Not applied. The hard block came from **Chronos Device Compliance**, and it can't be satisfied. The device had no Entra or Intune identity, so there was nothing to evaluate for compliance, and this sign-in can't create one. The device never reaches a compliant state before the sign-in, and the sign-in never succeeds until the device is compliant: a chicken-and-egg situation. That's why the hash goes out by file and import instead.

![-Online sign-in from the VM blocked: the device must meet the compliance policy (UPN redacted)](images/rb-011-autopilot-online-blocked.png)

To get the device hash into a file instead, I ran:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned
Get-WindowsAutopilotInfo -OutputFile C:\hash.csv
```

This stored the hash on AutopilotTest's C: drive.

## Moving the hash to the host

Windows Firewall blocks inbound SMB on a public network, so in an administrator PowerShell session on the host laptop I created a rule that only allows TCP 445 from AutopilotTest's IP:

```powershell
New-NetFirewallRule -DisplayName "Autopilot hash drop" -Direction Inbound -Protocol TCP -LocalPort 445 -RemoteAddress <VM IP> -Action Allow -Profile Public
```

![Firewall rule: inbound TCP 445 from the VM only (VM IP redacted)](images/rb-011-autopilot-firewall-rule.png)

On the host's C: drive I created an `AutopilotDrop` folder and shared it (right-click → Properties → Sharing → Advanced Sharing). My default account (a Microsoft account) failed to authenticate from the VM, so I created a local account for the transfer:

```powershell
New-LocalUser -Name hashdrop -Password (Read-Host -AsSecureString)
Grant-SmbShareAccess -Name AutopilotDrop -AccountName hashdrop -AccessRight Change -Force
icacls C:\AutopilotDrop /grant "hashdrop:(OI)(CI)M"
```

Then I gave the new account Change permission on the share and removed Read for Everyone.

![hashdrop created and granted Change on the share. Unquoted, PowerShell reads (OI) as a command, so the icacls grant needs quotes (host account redacted)](images/rb-011-autopilot-hashdrop-user.png)

In AutopilotTest I mapped the share as `hashdrop`, entered the password, and copied the hash across:

```
net use \\<host IP>\AutopilotDrop /user:<host>\hashdrop
copy C:\hash.csv \\<host IP>\AutopilotDrop\
```

![The share mapped as hashdrop and hash.csv copied to the host (IPs redacted)](images/rb-011-autopilot-hash-copied.png)

There was one more problem: my admin workstation is now the managed, compliant device, not the host laptop. So I used the RDP clipboard to copy the file into the RDP session on the compliant device (see the clipboard item in [RB-010 Known gaps](RB-010-Microsoft_intune_license_and_platform_setup_and_utilisation.md#known-gaps)).

Then I cleaned up the resources I no longer needed:

1. `Remove-NetFirewallRule -DisplayName "Autopilot hash drop"`
2. `Remove-SmbShare -Name AutopilotDrop`
3. `Remove-LocalUser -Name hashdrop`
4. In AutopilotTest: `net use * /delete`

## Importing the device and assigning a profile

In Edge inside the RDP session, I went to Entra → PIM, activated Intune Administrator, then went to **Intune admin center → Devices → Windows → Enrollment → Windows Autopilot → Devices → Import** and picked the CSV.

![Importing hash.csv: 1 row formatted correctly (account and URL redacted)](images/rb-011-autopilot-import-csv.png)

![AutopilotTest imported, profile not yet assigned (serial number redacted)](images/rb-011-autopilot-device-imported.png)

Then I built a dynamic device group, `DEV-Autopilot`, with this rule in the dynamic query's Edit box. It matches devices by the physical IDs that the imported hash gives them:

```
(device.devicePhysicalIds -any (_ -startsWith "[ZTDId]"))
```

![DEV-Autopilot rule syntax (account and URL redacted)](images/rb-011-autopilot-dynamic-group-rule.png)

I verified that AutopilotTest was in the dynamic device group, then created the deployment profile and assigned it to the group.

![DEV-Autopilot: AutopilotTest is the one member (device name and URL redacted)](images/rb-011-autopilot-dynamic-group-member.png)

![Chronos_Device_Enrollment: user-driven, Microsoft Entra joined (account and URL redacted)](images/rb-011-autopilot-profile-overview.png)

![Chronos_Device_Enrollment: name template CHR-%RAND:5%, assigned to DEV-Autopilot (account and URL redacted)](images/rb-011-autopilot-profile-assigned.png)

Then I went to **Windows Autopilot → Devices** in the Intune admin center and confirmed that the profile status showed Assigned.

![AutopilotTest's registry after the profile arrived: CloudAssignedTenantDomain set (tenant domain and IDs redacted)](images/rb-011-autopilot-registry-profile.png)

## Testing enrollment

The next step was to test the workflow by signing in to AutopilotTest with existing credentials (user.01), which confirmed that enrollment worked. However, the sign-in logs showed single-factor authentication for that sign-in.

![user.01's join sign-in: single-factor authentication (IDs and UPN redacted)](images/rb-011-autopilot-join-signin-single-factor.png)

![Authentication details: password, validated by Password Hash Sync (account and URL redacted)](images/rb-011-autopilot-join-signin-password-phs.png)

To fix that, I first confirmed that **Require multifactor authentication to register or join devices** (Entra → Devices → Device settings) was set to No. Then I created a Conditional Access policy, **Register or join users**, that requires MFA for every user who registers or joins a device:

| Setting | Value |
| --- | --- |
| Target resources | User actions → **Register or join devices** |
| Users | All users, excluding break-glass |
| Grant | Require multifactor authentication |
| Starting state | Report-only |

## Compliance

The newly enrolled device, CHR-89549, was at first non-compliant because Defender security intelligence wasn't up to date.

![CHR-89549: Defender security intelligence not up to date (account and URL redacted)](images/rb-011-autopilot-defender-noncompliant.png)

I updated it from **Windows Security → Virus & threat protection → Protection updates → Check for updates**, then synced from **Settings → Accounts → Access work or school → your account → Info → Sync** on AutopilotTest. The compliance state then showed Compliant.

![Defender security intelligence updated on AutopilotTest](images/rb-011-autopilot-defender-updated.png)

![Intune → Windows devices: CHR-89549 compliant (account and URL redacted)](images/rb-011-autopilot-chr-compliant.png)

## Testing MFA on join

Next I tested the MFA-on-join policy by reverting AutopilotTest to its checkpoint and signing in as user.01 again. The Report-only tab of that sign-in showed **User action required**, meaning MFA would have been required if the policy had been On. I then switched the policy On.

![Report-only: "Register or join users" would have required MFA (account and URL redacted)](images/rb-011-autopilot-mfa-join-reportonly.png)

## Troubleshooting

- **A blocked sign-in doesn't show in the sign-in logs:** filter by the **Correlation ID** from the block page's More details, or by the user. Filtering by the Request ID didn't find it. A blocked sign-in shows the status Interrupted, and the Conditional Access tab shows which policy failed.

## Known gaps

- The second run didn't get the Autopilot profile. After I reverted AutopilotTest to its checkpoint for the MFA-on-join test, the Autopilot registry key was empty, and the device did a plain Entra join as user.01. It came out named AUTOPILOTTEST instead of CHR-%RAND:5%, and the existing device record was reused rather than duplicated. The suspected cause is the VM's clock, which was about 8 hours behind after the restore. That's unproven.

  ![Second run: Autopilot registry values empty, but user.01 signed in and AzureAdJoined YES](images/rb-011-autopilot-second-run-no-profile.png)
