# KB-007: Existing user gets SSPR_0029 on self-service password reset (blind fault drill 02)

Symptom: A Sales user completes both verification steps at `aka.ms/sspr`, then the reset fails with "We're sorry ... SSPR_0029: Your organisation hasn't properly set up the on-premises configuration for password reset."

![SSPR_0029 after both verification steps](images/kb-007-sspr-0029.png)

Environment: Local directory hosted on DC01 (Windows Server 2025 on Hyper-V), Microsoft Entra admin center, Microsoft Entra Connect Sync on DC01 with password writeback enabled, SSPR scoped to LIC-EntraP2, domain-joined CL01 (Windows 11 Enterprise Evaluation), osTicket on OSTICKET01.

Cause: An explicit Deny "Reset Password" permission for the Entra Connect AD DS connector account (`CHRONOS\MSOL_<id>`) on `OU=Sales,OU=Users,OU=Chronos`, inherited by every user in that OU. A Deny overrides the Allow that Connect granted at the domain root, so writeback could not reset passwords for anyone in Sales. Who added the Deny, and when, was not determined.

Evidence: I reproduced the fault at `aka.ms/sspr` as user.01 (SSPR_0029). Entra Connect still had password writeback enabled and Password reset → On-premises integration still reported the writeback client as up and running, so the channel to DC01 worked and AD itself was refusing the reset. Microsoft's SSPR_0029 guidance pointed to the connector account's permissions, protected groups and inheritance; inheritance was enabled on `OU=Users`. The PasswordResetService events on DC01 gave the root cause: event 33004, "Synchronization Engine returned an error hr=80230626 ... the management agent credentials were denied access."

```powershell
Get-WinEvent -FilterHashtable @{LogName='Application'; ProviderName='PasswordResetService'} -MaxEvents 10 |
    Format-List TimeCreated, LevelDisplayName, Id, Message
```

![DC01: PasswordResetService event 33004, hr=80230626, credentials denied access (tracking IDs and source anchor redacted)](images/kb-007-event-log.png)

The connector account's permissions on user.01 showed a Deny "Reset Password" inherited from a parent:

```powershell
dsacls "CN=User 01,OU=Sales,OU=Users,OU=Chronos,DC=chronos,DC=lab" | Select-String "MSOL"
```

![user.01: Deny Reset Password for the connector account, inherited from parent (account ID redacted)](images/kb-007-user-acl-deny.png)

Checking each parent OU found the Deny on Sales only:

```powershell
"OU=Sales,OU=Users,OU=Chronos,DC=chronos,DC=lab", "OU=Users,OU=Chronos,DC=chronos,DC=lab", "OU=Chronos,DC=chronos,DC=lab" | ForEach-Object {
    if (dsacls $_ | Select-String "Deny.*MSOL") { Write-Host "DENY FOUND ON: $_" -ForegroundColor Red }
}
```

![DENY FOUND ON: OU=Sales](images/kb-007-deny-on-sales.png)

Fix: I removed the connector account's explicit entries from the Sales OU, then confirmed the Deny was gone from user.01's permissions and retried the reset, which succeeded.

```powershell
dsacls "OU=Sales,OU=Users,OU=Chronos,DC=chronos,DC=lab" /R "CHRONOS\MSOL_<id>"
```

![dsacls /R on OU=Sales (account ID redacted)](images/kb-007-dsacls-remove.png)

![Password reset succeeds](images/kb-007-reset-success.png)

Note: `dsacls /R` removes every explicit permission the account has on that object, not just the Deny. It was safe here only because Connect's Allow permissions are inherited from the domain root rather than set on the Sales OU, and I didn't check that before running it. The narrower fix is to remove only the Deny entry (OU=Sales → Properties → Security → Advanced, select the Deny entry, Remove), or to list the account's explicit entries first and confirm the Deny is the only one.

Prevention: A scheduled check (following the ChronosStaleCheck pattern) that looks for Deny entries for the connector account on the Chronos OUs and writes a warning to the event log, with removal left to a person after review. Directory change auditing (event 5136) would show who adds an entry like this.
