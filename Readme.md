# Project Chronos

A hybrid IT support lab: on-premises Active Directory synced to a Microsoft Entra tenant, with Intune-managed devices. It's run like an MSP customer, so every fault is diagnosed from evidence, logged as a ticket and closed with a knowledge-base article.

## Environment

| Component | Detail |
| --- | --- |
| Host | Windows 11, Hyper-V, Internal switch `Chronos-Lab` with NAT (gateway `10.20.0.254`) |
| DC01 | Windows Server 2025: AD DS, DNS, DHCP, `10.20.0.1` |
| CL01 | Windows 11 Enterprise: DHCP client, joined to `chronos.lab`, Microsoft Entra hybrid joined and enrolled in Intune by GPO |
| OSTICKET01 | Ubuntu Server 24.04: Apache, MariaDB, PHP 8.4, osTicket v1.18.4, `10.20.0.5`, reachable at `osticket.chronos.lab` |
| Domain | `chronos.lab` |
| Entra tenant | Hybrid sync (Password Hash Sync) from `OU=Chronos`; Entra ID P2 trial; Conditional Access baseline (MFA for all users and admins, legacy authentication blocked); SSPR with password writeback; PIM (just-in-time admin roles); Identity Protection risk policies; Intune (Business Premium): compliance policy, BitLocker, compliant device required for admin roles, Autopilot user-driven Entra join, MFA required to register or join devices; Exchange Online with group-based licensing by OU (dynamic group), app-only certificate access from DC01, a shared mailbox with Full Access and Send As, a distribution group and an outbound disclaimer transport rule; SharePoint Online team site with organisation and site level sharing controls, connected to Teams |

- [IP plan and topology](Design/ip-plan-and-topology.md)
- [OU design](Design/OU-Design.md)

## Status

| Phase | Scope | Status |
| --- | --- | --- |
| 0 | Local foundation: network, DC, DNS, DHCP, OUs, client, osTicket | Done |
| 1 | Tenant, hybrid sync, joiner/mover/leaver | Done |
| 2 | Entra for people: MFA, Conditional Access, SSPR, PIM, Identity Protection | Done |
| 3 | Intune on a hybrid-joined VM and an Entra-joined laptop | Done |
| 4 | Microsoft 365 admin: group-based licensing, Exchange Online (shared mailboxes, distribution groups, mail flow rules, message trace), SharePoint, OneDrive and Teams (permissions, external sharing, recovery) | Done |
| — | Blind fault drills | Run throughout |

## Runbooks

- [RB-001: Build the lab network](Notes/Runbooks/RB-001-build_lab_network.md)
- [RB-002: Set up the domain controller](Notes/Runbooks/RB-002-Setting_up_domain_server.md)
- [RB-003: Firewall rule for gateway pings](Notes/Runbooks/RB-003-Setting_up_firewall_rule_for_gateway.md)
- [RB-004: Set up DHCP](Notes/Runbooks/RB-004_Setting_up_DHCP.md)
- [RB-005: Build the OUs](Notes/Runbooks/RB-005-Building_OUs.md)
- [RB-006: Set up the LAMP stack and osTicket](Notes/Runbooks/RB-006-Setting_up_LAMP_stack_for_osTicket.md)
- [RB-007: Connect on-prem AD to Entra with Connect Sync](Notes/Runbooks/RB-007-Connecting_Entra_Connect_to_on-prem_AD.md)
- [RB-008: Joiner, mover and leaver scripts with Entra session revocation](Notes/Runbooks/RB-008-Modifying_AD_users_through_scripts_and_pushing_to_Entra.md)
- [RB-009: Break-glass, P2 licensing, Conditional Access, SSPR with writeback, PIM and Identity Protection](Notes/Runbooks/RB-009-Entra_for_people_MFA_CA.md)
- [RB-010: Intune licensing, hybrid join, auto-enrollment, compliance, BitLocker and admin access from a compliant device](Notes/Runbooks/RB-010-Microsoft_intune_license_and_platform_setup_and_utilisation.md)
- [RB-011: Autopilot hardware hash import, dynamic device group, user-driven Entra join and MFA on join](Notes/Runbooks/RB-011-Autopilot_enrollment.md)
- [RB-012: Group-based licensing by OU, shared mailboxes for leavers and app-only Exchange from DC01](Notes/Runbooks/RB-012-Group_Based_Licensing_through_scripts.md)
- [RB-013: Shared mailbox permissions, distribution groups, mail flow rules and message trace](Notes/Runbooks/RB-013-M365_admin_sharedmailbox_distributionflow_messagetrace_and_mailflow.md)
- [RB-014: SharePoint permissions, external sharing, file recovery, a leaver's OneDrive and Teams file storage](Notes/Runbooks/RB-014-M365_sharepoint_teams_onedrive.md)

## Knowledge-base articles

- [KB-001: Default gateway not answering pings](Notes/KBArticles/KB-001-default_gateway_not_answering.md)
- [KB-002: nslookup shows "Server: UnKnown" with a timeout](Notes/KBArticles/KB-002-DNS_server-_not_resolving_DNS_server_name.md)
- [KB-003: VM fails to start with 0x8007000E](Notes/KBArticles/KB-003-Troubleshooting_VM_startup_due_to_memory_insufficiency.md)
- [KB-004: osTicket returns HTTP 500 after submitting the setup page](Notes/KBArticles/KB-004-Troubleshooting_osTicket_HTTP-Error-500_after_setup_submit.md)
- [KB-005: Synced user shows an onmicrosoft.com UPN after a restore](Notes/KBArticles/KB-005-Troubleshooting_AD_User_Showing_Entra_default_domain.md)
- [KB-006: New user in AD can't sign in to Microsoft 365 (blind fault drill 01)](Notes/KBArticles/KB-006-New_user_with_AD_access_unable_to_sign_in_to_Microsoft365.md)
- [KB-007: Existing user gets SSPR_0029 on self-service password reset (blind fault drill 02)](Notes/KBArticles/KB-007-Existing_user-receiving_SSPR_0029_on_self_service_password_reset.md)
- [KB-008: Hybrid-joined device won't auto-enroll in Intune (event 76)](Notes/KBArticles/KB-008-Failure_in_user_enrollment_after_hybrid_join.md)
- [KB-009: Email to a distribution group bounces with 550 5.7.124 (blind fault drill)](Notes/KBArticles/KB-009-User_reports_email_bounce_on_message_to_DG.md)
- [KB-010: External sharing blocked on one SharePoint site (blind fault drill)](Notes/KBArticles/KB-010-User_cannot_share_files_in_sharepoint.md)

## Scripts

- [chronos-roles.psd1](Notes/Scripts/chronos-roles.psd1): departments, their birthright groups and user OUs; read by every script
- [New-ChronosADUser.ps1](Notes/Scripts/New-ChronosADUser.ps1): joiner (creates the user in the department OU, sets the UPN, adds the birthright groups, syncs)
- [Disable-ChronosUser.ps1](Notes/Scripts/Disable-ChronosUser.ps1): leaver (converts the mailbox to shared and waits for the conversion, then disables, resets the password, records and removes groups, moves to Leavers, syncs, revokes Entra sessions through Graph in a separate PowerShell process, logs the ticket)
- [Move-ChronosADUser.ps1](Notes/Scripts/Move-ChronosADUser.ps1): mover (moves requested access into a time-bound shadow group, swaps birthright groups, moves the OU, syncs, revokes sessions, logs BEFORE/AFTER)
- [Remove-ExpiredShadowGroups.ps1](Notes/Scripts/Remove-ExpiredShadowGroups.ps1): daily cleanup of expired shadow groups, run by a gMSA scoped to the Transition OU
- [Test-StaleShadowGroups.ps1](Notes/Scripts/Test-StaleShadowGroups.ps1): daily check that writes a warning to the Application log for any expired or invalidly dated shadow group
