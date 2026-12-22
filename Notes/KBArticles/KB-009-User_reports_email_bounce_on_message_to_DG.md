# KB-009: Email to a distribution group bounces with 550 5.7.124 (sender restriction)

Symptom: Aoife Brennan reported that her emails to the Finance Team distribution group (finance-team@) bounced straight back. Sending to the group had worked two days earlier.

Environment: Local directory hosted on DC01 (Windows Server 2025 on Hyper-V), Microsoft Entra Connect Sync on DC01, hybrid-joined CL01 (Windows 11 Enterprise Evaluation), Exchange Online (Business Premium trial), Exchange admin center and Microsoft Purview reached over RDP from the compliant admin device (Windows 11 Enterprise Evaluation).

Cause: Delivery management on the Finance Team distribution group (Exchange admin center > Groups > Distribution list > Finance Team > Settings > Delivery management) had User 02 as the only specified sender. Every other sender, members included, was refused.

Evidence: I reproduced the bounce with a test message from Aoife. A message trace on that message showed Not delivered with `550 5.7.124 RESOLVER.RST.RestrictedToGroupPermission; not authorized to send to the distribution list because the distribution list is set up to accept mail from list members only, or specific recipients only`.

![Message trace: 550 5.7.124 RestrictedToGroupPermission (addresses redacted)](images/kb-009-trace-5-7-124.png)

The group's delivery management settings had User 02 as the only specified sender.

![Delivery management: User 02 is the only specified sender](images/kb-009-delivery-management.png)

To confirm the cause before changing anything, I tested from the two members. Outlook on the web blocked User 01 before sending ("You don't have permission to send to Finance Team"), while User 02's message was delivered.

![User 01 blocked: "You don't have permission to send to Finance Team"](images/kb-009-user01-blocked.png)

![User 02's test message delivered to the group](images/kb-009-user02-delivered.png)

Fix: I removed User 02 from Specified senders and left the list empty, so anyone inside the organisation can send to the group again (the default). I retested from Aoife, User 01 and User 02, and all three messages were delivered to both members.

![After the fix: Aoife's message delivered to Finance Team](images/kb-009-aoife-after-fix.png)

Who made the change: unknown. Search-UnifiedAuditLog failed with BadRequest, and the Purview Audit page showed that activity wasn't being recorded. `Get-AdminAuditLogConfig` confirmed that UnifiedAuditLogIngestionEnabled was False, so the tenant never logged the change and it can't be attributed.

![UnifiedAuditLogIngestionEnabled: False](images/kb-009-audit-ingestion-false.png)

![Purview Audit: activity not being recorded](images/kb-009-purview-not-recording.png)

Prevention: Turn on audit recording when a tenant is onboarded, before an incident needs it. It isn't retroactive, and without it a configuration change has no actor. As a detective control, a scheduled script could compare each distribution group's accepted-senders list with an approved baseline and flag any difference.
