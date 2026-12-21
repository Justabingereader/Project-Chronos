# RB-013: Shared mailbox permissions, distribution groups, mail flow rules and message trace

A Finance shared mailbox where Full Access and Send As are tested separately, a Finance Team distribution group whose address had to be moved off the tenant's default domain, an outbound disclaimer applied as a mail flow (transport) rule, and a message trace that shows all of it from Exchange's side. Prerequisite: [RB-012](RB-012-Group_Based_Licensing_through_scripts.md) (users get their mailbox from the Business Premium licensing group, and DC01 connects to Exchange Online with app-only certificate authentication).

## Shared mailbox: Full Access without Send As

In the **Exchange admin center → Recipients → Mailboxes → Add a shared mailbox**, I created a shared mailbox named Finance with the address `finance@<domain>`.

![Add a shared mailbox: Finance (URL, domain and email addresses redacted)](images/rb-013-add-shared-mailbox.png)

Then under the mailbox's **Delegation** tab, I gave user.01 **Read and manage (Full Access)** without the **Send as** permission.

![Finance delegation: Full Access (1), Send as (0) (URL and email addresses redacted)](images/rb-013-finance-delegation-before.png)

I tested the workflow by sending an email from the Finance shared mailbox in user.01's Outlook on the web. It failed, because Full Access lets user.01 open and read the mailbox but not send from it.

![Outlook on the web: "You don't have permission to send messages from this mailbox" (URL and domain redacted)](images/rb-013-sendas-denied.png)

## Adding Send As

In **Exchange admin center → Recipients → Mailboxes → Finance → Delegation → Send as → Edit**, I added user.01. The change didn't take effect straight away: sends kept failing for about 45 minutes, so I confirmed that the permission had saved by running this in a new PowerShell session on DC01:

```powershell
$c = Import-PowerShellDataFile C:\Scripts\chronos-config.psd1
Connect-ExchangeOnline -AppId $c.ClientId -CertificateThumbprint $c.Thumbprint -Organization $c.Organization -ShowBanner:$false
Get-RecipientPermission finance | Select Trustee, AccessRights
```

user.01 showed `SendAs`, so the permission was in place and the delay was propagation, not configuration.

![DC01: Get-RecipientPermission shows SendAs for user.01 (domain redacted)](images/rb-013-get-recipientpermission.png)

Once the permission propagated, I verified the workflow by sending a mail from the Finance mailbox as user.01 to user.02. The item sits in Finance's Sent Items, and user.02's inbox shows the sender as Finance only, with nothing pointing back to user.01. That's the difference between Send As and Send on Behalf, which would show "user.01 on behalf of Finance".

![Finance Sent Items: the test mail sent as Finance (URL and domain redacted)](images/rb-013-sendas-sent-items.png)

![user.02's inbox: the mail is from Finance (URL and domain redacted)](images/rb-013-user02-from-finance.png)

## Distribution group

The next task was creating a distribution group. In **Recipients → Groups → Add a group → Distribution**, I named it Finance Team with the address `finance-team@<domain>`, set the owner to Managed Admin, added user.01 and user.02 as members, and left the other settings at their defaults. The owner and member pickers only list recipients (objects with a mailbox), so imran-admin, which has no licence and so no mailbox, couldn't be picked as the owner.

![Add a group: Distribution selected (URL redacted)](images/rb-013-dl-group-type.png)

![Finance Team is created (URL redacted)](images/rb-013-dl-created.png)

I first tested it from an account that had no licence, so it had no mailbox. Outlook on the web failed with `OwaUserHasNoMailboxAndNoLicenseAssigned`, so I switched to a user who has the Business Premium licence and isn't a member of the group, aoife.brennan.

![Outlook on the web: OwaUserHasNoMailboxAndNoLicenseAssigned for an unlicensed account (URL and IDs redacted)](images/rb-013-owa-no-licence.png)

The first mail from Aoife to `finance-team@<domain>` bounced with 550 5.1.10 (recipient not found).

![NDR 550 5.1.10: finance-team wasn't found (URL and domain redacted)](images/rb-013-dl-ndr.png)

To check the group's address, I ran this in the same Exchange Online session on DC01:

```powershell
Get-DistributionGroup "Finance Team" | fl PrimarySmtpAddress,EmailAddresses
```

It showed the group was using the tenant's default `onmicrosoft.com` domain rather than `<domain>`. Groups created in the cloud get the tenant's default domain, while synced users get theirs from AD. I switched the primary address to the lab's domain:

```powershell
Set-DistributionGroup "Finance Team" -PrimarySmtpAddress finance-team@<domain>
```

The `onmicrosoft.com` address stays on as a secondary.

![DC01: Finance Team's address moved from the onmicrosoft.com domain to the lab's domain (tenant, domain and member object IDs redacted)](images/rb-013-dl-address-fix.png)

Then I sent a new message from Aoife's mailbox to `finance-team@<domain>` and confirmed that every member received it. In their inboxes the To line shows Finance Team, not the members, because Exchange expands the group during delivery.

![user.01's inbox: the mail from Aoife, addressed to Finance Team (URL and domain redacted)](images/rb-013-dl-delivered-user01.png)

## Mail flow rule: external disclaimer

The next task was a mail flow rule. In **Mail flow → Rules → Add a rule → Apply disclaimers**, I created a rule named External Disclaimer:

- **Apply this rule if:** the recipient is located outside the organization (`NotInOrganization`)
- **Do the following:** append the disclaimer `This email is from Chronos Lab. If you received it in error, delete it.`, with a fallback action of **Wrap**

![External Disclaimer: rule conditions (URL redacted)](images/rb-013-rule-conditions.png)

New rules are saved disabled, so I enabled it from the Rules list.

![External Disclaimer enabled (URL redacted)](images/rb-013-rule-enabled.png)

To test it, I sent one mail from Aoife to both user.01 and my personal mailbox. Only the external copy got the disclaimer. Exchange evaluates recipient conditions per recipient, so it splits (bifurcates) the message and only changes the external copy.

![External copy: the disclaimer is appended (sender domain redacted)](images/rb-013-disclaimer-gmail.png)

![Internal copy in user.01's inbox: no disclaimer (URL and domain redacted)](images/rb-013-no-disclaimer-internal.png)

## Message trace

The last task was a message trace of everything Aoife had sent in the past 24 hours. In the **EAC → Mail flow → Message trace → Start a trace**, I set Senders to Aoife and the time range to the last day, then opened each result.

![Message trace results for Aoife's mail over the last day (recipient addresses redacted)](images/rb-013-trace-results.png)

The results show every step of this runbook:

| Time | Recipient | Status | What it shows |
| --- | --- | --- | --- |
| 3:05 PM | finance-team@ | Failed | The bounce while the group still had the onmicrosoft.com address |
| 3:08 PM | finance-team@ | Expanded | The group being expanded to its members |
| 3:08 PM | user.01, user.02 | Delivered | One delivery per member |
| 4:19 PM | external mailbox | Delivered | The disclaimer test, external copy |
| 4:19 PM | user.01 | Delivered | The disclaimer test, internal copy |

Opening the two 4:19 PM results shows the bifurcation from the mail flow rule. The external copy has two **Transport rule** events (External Disclaimer) followed by **Send external**. The internal copy goes Receive → Submit → Transfer → Deliver with no rule event.

![External copy: Transport rule events, then Send external (URL redacted)](images/rb-013-trace-external-events.png)

![Internal copy: Receive, Submit, Transfer, Deliver, no rule event (URL redacted)](images/rb-013-trace-internal-events.png)

This is the workflow for any "my email didn't arrive" ticket: trace first, then read the events.
