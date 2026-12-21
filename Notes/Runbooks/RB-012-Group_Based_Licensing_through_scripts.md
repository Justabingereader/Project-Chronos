# RB-012: Group-based licensing, shared mailboxes for leavers and app-only Exchange from DC01

A dynamic user group that licenses users by their on-prem OU, a leaver flow that converts the mailbox to shared before the account is disabled, and certificate-based app-only authentication so the leaver script on DC01 can manage Exchange Online. Prerequisites: [RB-008](RB-008-Modifying_AD_users_through_scripts_and_pushing_to_Entra.md) (joiner and leaver scripts) and [RB-010](RB-010-Microsoft_intune_license_and_platform_setup_and_utilisation.md) (licensing, and the compliant device for admin roles, reached over RDP).

## Designing the licensing group

The build started with the design flow of the script. The existing licensing group, `LIC-EntraP2`, is a cloud group, so DC01 couldn't reach it, and a new query was needed to enable the flow. That group was already licensing an existing set of users, and attaching two different licences to the same dynamic group doesn't give the flexibility required at scale.

![Before: User 01's licences inherited from LIC-EntraP2 (URL and account redacted)](images/rb-012-lic-entrap2-inherited-before.png)

So I created a new dynamic user group, `GroupLicense-Management`, with this rule. It hardcodes the target paths:

```
(user.onPremisesDistinguishedName -contains "OU=Finance,OU=Users,OU=Chronos,DC=chronos,DC=lab")
-or
(user.onPremisesDistinguishedName -contains "OU=Sales,OU=Users,OU=Chronos,DC=chronos,DC=lab")
-or
(user.onPremisesDistinguishedName -contains "OU=IT,OU=Users,OU=Chronos,DC=chronos,DC=lab")
```

I chose this attribute because the existing joiner script assigns a new user to a target path, and the leaver script moves the user out of it. That makes it a reliable way of changing a user's licence based on their real-time on-prem status.

![GroupLicense-Management rule syntax (URL and account redacted)](images/rb-012-dynamic-group-rule.png)

![GroupLicense-Management: 4 members (URL, account and email addresses redacted)](images/rb-012-dynamic-group-members.png)

## Assigning Business Premium to the group

I activated the Global Administrator role under PIM in the RDP session on the compliant device, which satisfies the policy requiring a compliant device for admin roles. Then in the **Microsoft 365 admin center → Billing → Licenses → Microsoft 365 Business Premium → Assign licenses**, I assigned the Business Premium licence to the `GroupLicense-Management` dynamic user group.

![Assigning Business Premium to GroupLicense-Management (URL redacted)](images/rb-012-assign-bp-to-group.png)

## Removing Business Premium from LIC-EntraP2

With both groups assigning Business Premium, users got the licence through two paths. I removed Business Premium from `LIC-EntraP2`, so that group now assigns Entra ID P2 only and Business Premium comes from `GroupLicense-Management` alone (5 of 25 assigned).

![LIC-EntraP2 now assigns Entra ID P2 only (URL and account redacted)](images/rb-012-lic-entrap2-p2-only.png)

![Business Premium: 5/25 assigned (URL redacted)](images/rb-012-bp-5-of-25.png)

## Leaver order: shared mailbox before disable

The leaver script order was decided as convert to shared mailbox, then disable. The reverse order would disable the user, which moves them out of the target path, so they no longer satisfy the `GroupLicense-Management` rule. That unlicenses them and deactivates their mailbox completely, potentially resulting in severe data loss.

## Testing the joiner

I created a new test user, `jane.smith`, through the joiner script, and confirmed the new user's mailbox in the Exchange admin center (**https://admin.cloud.microsoft/exchange#/mailboxes**).

![Jane Smith: Business Premium inherited from GroupLicense-Management (URL and account redacted)](images/rb-012-joiner-jane-licences.png)

![Exchange admin center: Jane Smith has a UserMailbox (email addresses redacted)](images/rb-012-joiner-jane-mailbox.png)

## Testing the shared mailbox flow by hand

To test the shared mailbox flow, I installed the ExchangeOnlineManagement module in the RDP session. DC01 doesn't qualify as a compliant device, so it fails the policy requiring a compliant device for admin roles and can't make changes to or read from the mailbox. In a PowerShell session in the RDP session I ran:

```powershell
Install-Module ExchangeOnlineManagement -Scope CurrentUser
Connect-ExchangeOnline -UserPrincipalName imran-admin@<tenant>.onmicrosoft.com

Set-Mailbox -Identity jane.smith@<domain> -Type Shared
Get-Mailbox jane.smith@<domain> | Select RecipientTypeDetails
```

It returned `SharedMailbox`, and I confirmed the same in the Exchange admin center.

The first attempt to connect failed because running scripts was disabled on that machine, so the module couldn't load. Setting `Set-ExecutionPolicy RemoteSigned -Scope CurrentUser` fixed it.

![Connect-ExchangeOnline fails until the execution policy allows the module to load (paths and UPN redacted)](images/rb-012-exo-module-blocked.png)

![Get-Mailbox returns SharedMailbox for Jane Smith (domain redacted)](images/rb-012-rdp-jane-shared.png)

Then I ran the leaver script on `jane.smith`. Entra → Users showed her as disabled, while Exchange Online still kept her as a SharedMailbox.

![After the leaver: Jane Smith is a SharedMailbox (email addresses redacted)](images/rb-012-leaver-jane-shared-eac.png)

Her licence assignments were gone as well, since the leaver moves her out of the licensed OUs.

![After the leaver: Jane Smith has no licence assignments (URL and account redacted)](images/rb-012-leaver-jane-no-licence.png)

## App-only Exchange access from DC01

To close the gap of DC01 being unable to reach Exchange from PowerShell, I decided to use certificate-based app-only authentication. On DC01 I created a certificate:

```powershell
$cert = New-SelfSignedCertificate -Subject "CN=Chronos-Automation" `
  -CertStoreLocation Cert:\LocalMachine\My -KeySpec Signature `
  -KeyExportPolicy NonExportable -NotAfter (Get-Date).AddYears(1)
Export-Certificate -Cert $cert -FilePath C:\Scripts\Chronos-Automation.cer
$cert.Thumbprint
```

![DC01: Chronos-Automation certificate created and the public .cer exported (thumbprint redacted)](images/rb-012-cert-created.png)

I copied the .cer to the RDP session through the clipboard. Then under **Entra → App registrations → New registration**, I created a new app, Chronos-Automation, with the default configuration. Under the new app's **Certificates & secrets**, I uploaded the Chronos-Automation certificate and confirmed that the thumbprint matched the one returned in DC01's PowerShell session.

![Certificate uploaded to Chronos-Automation (thumbprint, certificate ID, URL and account redacted)](images/rb-012-cert-uploaded.png)

To let the app manage mailboxes, I went to **Chronos-Automation → API permissions → Add a permission → APIs my organization uses**, searched for Office 365 Exchange Online, picked **Application permissions → Exchange.ManageAsApp**, added it and granted admin consent. Then I added **Microsoft Graph → Application permissions → User.RevokeSessions.All** and granted admin consent for it, since the leaver script's Graph session revocation depends on it.

![Chronos-Automation API permissions: Exchange.ManageAsApp and User.RevokeSessions.All granted (URL and account redacted)](images/rb-012-api-permissions-final.png)

Then I went to **Entra → Roles & admins → Exchange Recipient Administrator → Add assignments**, selected the Chronos-Automation application, and made the assignment Active, since applications can't use PIM.

![Exchange Recipient Administrator assigned to Chronos-Automation as Active (URL and account redacted)](images/rb-012-recipient-admin-active.png)

To test it, I ran this in PowerShell on DC01:

```powershell
Install-Module ExchangeOnlineManagement -Scope AllUsers
Connect-ExchangeOnline -AppId <app ID> `
  -CertificateThumbprint <thumbprint> `
  -Organization <tenant>.onmicrosoft.com
Get-Mailbox jane.smith@<domain> | Select RecipientTypeDetails
```

It returned `SharedMailbox`, confirming that DC01 can manage Exchange Online through app-only certificate authentication.

![DC01: app-only connection to Exchange Online, Get-Mailbox returns SharedMailbox (thumbprint, organization and domain redacted)](images/rb-012-dc01-app-only-exchange.png)

## Adding the mailbox step to the leaver script

The last step was to connect the mailbox flow to the rest of the existing leaver script, in the order decided during the design. When I tested the flow by hand, I ran the commands one after another. The conversion to shared is asynchronous, so in the script the leaver polls the mailbox type for up to 3 minutes and only disables the account once it shows SharedMailbox. If it never does, the leaver stops before disabling.

![The leaver stopping before disable because the mailbox isn't shared yet (domain redacted)](images/rb-012-leaver-stopped-not-shared.png)

I also found that Exchange and Graph can't run in the same PowerShell session, whichever module loads first. To fix this, the Graph session revocation was given its own PowerShell session.

![Graph loaded after Exchange: RefreshCacheAsync has no implementation](images/rb-012-graph-exo-clash-refreshcache.png)

![Exchange loaded after Graph: IDX12729, the leaver stops before disable](images/rb-012-graph-exo-clash-idx12729.png)

![Graph on its own in a separate session: Revoke-MgUserSignInSession returns True (domain redacted)](images/rb-012-graph-revoke-separate-session.png)

## End-to-end test

Then I ran the full flow end to end: creating a user through the joiner script, then running the leaver to convert the mailbox to shared, disable the account and revoke the user's current sessions. This validated the full flow.

![Joiner: test users created in the Finance OU (temporary passwords and domain redacted)](images/rb-012-joiner-test-users.png)

![Leaver run on pipeline.flow: disabled and sessions revoked](images/rb-012-leaver-success-revoked.png)

![Exchange admin center: Pipeline Flow and Test Pipeline are SharedMailboxes (email addresses redacted)](images/rb-012-leaver-shared-eac.png)

![Entra: Pipeline Flow's account disabled (UPN, object ID, URL and account redacted)](images/rb-012-leaver-pipeline-disabled.png)
