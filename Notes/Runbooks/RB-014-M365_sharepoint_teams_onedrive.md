# RB-014: SharePoint site permissions, external sharing, file recovery, a leaver's OneDrive and Teams file storage

A SharePoint team site where members, visitors and guests are tested separately, a folder cut off from the site's permissions, external sharing controlled at the organisation and site levels, recovery of an overwritten and deleted file, a handover of a user's OneDrive files, and a look at where Teams keeps its files. Prerequisite: [RB-012](RB-012-Group_Based_Licensing_through_scripts.md) (users get SharePoint, OneDrive and Teams from the Business Premium licensing group).

To keep the sessions separate, I used a Chrome private window for user.01 and an Edge InPrivate window for the second user. Private windows in the same browser share one sign-in, which mixed up my first test results.

## Create the team site

Signed in as a global administrator, I went to **SharePoint admin center → Active sites → Create → Team site → Standard team**. I named the site Finance Documents, set the group email to `finance-docs`, made user.01 the owner, set privacy to **Private**, added user.02 as a member and created the site.

![Finance Documents: user.01 and user.02 in the Microsoft 365 group (email addresses redacted)](images/rb-014-group-members.png)

Then under the site's **Membership → Site visitors**, I added aoife.brennan. A Microsoft 365 group has no read-only role, so read-only users are added to the site's visitors instead of the group.

![Aoife Brennan added under Site visitors (email address redacted)](images/rb-014-site-visitors.png)

To test it, I signed in as user.01, opened the site's Documents library and created a Word file, Budget 2027. Then I opened the same file as Aoife. It opened in viewing mode and couldn't be edited, which is what the site visitor role should give.

![Aoife can view Budget 2027 but not edit it](images/rb-014-visitor-view-only.png)

## Restrict a folder with unique permissions

Folders inherit the site's permissions by default. To break that, as user.01 I created a Payroll folder with a Word file, Salaries, inside it. On the folder, I went to **Manage access → Advanced settings → Stop Inheriting Permissions**. The folder starts with a copy of the site's permissions:

![Payroll after inheritance is stopped: Members, Owners and Visitors still have access](images/rb-014-payroll-before.png)

I ticked the Finance Documents Members and Visitors groups and removed their permissions, which left only the owners.

![Payroll: only Finance Documents Owners has access](images/rb-014-payroll-owners-only.png)

Signed in as user.02, a site member, the Payroll folder doesn't appear in the library at all. SharePoint hides anything the user has no permission to open, so there's no "access denied" message to report.

![user.02's view of the library: no Payroll folder (email address redacted)](images/rb-014-user02-no-payroll.png)

## Share one file from the restricted folder

As user.01, I shared Salaries with user.02 only, with the permission set to **Can't download** (view only, with no download), and sent the link by email.

![Salaries shared with user.02 as "Can't download"](images/rb-014-salaries-share.png)

user.02 could open the file from the link, with copy, download and print greyed out. The Payroll folder was still missing from their library, so sharing one file doesn't open up the folder it's in.

![user.02 has Salaries open: create a copy, download and print are greyed out](images/rb-014-salaries-cant-download.png)

## External sharing

External sharing is set at two levels, and the stricter one wins. In **SharePoint admin center → Policies → Sharing**, the organisation level was set to **Anyone**, which allows links that don't need a sign-in.

![Organisation level: SharePoint and OneDrive both set to Anyone](images/rb-014-org-sharing-anyone.png)

In **Active sites → Finance Documents → Settings → More sharing settings**, the site was set to **New and existing guests**, so guests have to sign in or enter a verification code.

![Site level: New and existing guests](images/rb-014-site-sharing-guests.png)

As user.01, I shared Budget 2027 with an external address as **Can view**. The guest was sent a code by email, and the file opened in viewing mode once it was entered.

![The guest is asked for the emailed code (address redacted)](images/rb-014-guest-code.png)

![The guest can view Budget 2027 but not edit it (guest name redacted)](images/rb-014-guest-view-only.png)

Even with the organisation set to Anyone, the link settings on this site don't offer an Anyone link, which confirms that the site's stricter setting applies.

![Link options on the site: only "People in your org" and "Only people added" (guest name redacted)](images/rb-014-no-anyone-link.png)

## Remove the guest

To remove the guest's access to everything on the site, I deleted their account in the **Entra admin center → Users**. When I tried to open the shared file again with the same address, the sign-in was refused.

![The deleted guest is refused: "We couldn't find an account with that username" (address redacted)](images/rb-014-guest-deleted-refused.png)

Deleting the guest removes their access but doesn't ban them. Sharing with the same address again creates a new guest account.

## Tighten the default link

The organisation's default sharing link was **Anyone with the link** with **Edit** permission. In **Policies → Sharing → File and folder links**, I changed the defaults to **Specific people** and **View**. This only changes what's selected when someone shares a file. They can still pick another option that the site allows.

![Default sharing link: Specific people, View](images/rb-014-default-link.png)

## Recover an overwritten and deleted file

To test recovery, I overwrote the text in Budget 2027, deleted the file, and then deleted it again from the site's recycle bin. As user.01, a site owner, I opened the **second-stage recycle bin** and restored it. The file went back to the Documents library.

The restored file still had the bad text, but its version history had survived the deletion, so I restored the version from before the edit. The restore is added as a new version (5.0) and the bad edit stays in the list (4.0), so nothing is lost.

![Version history: 4.0 is the bad edit, 5.0 is the restore](images/rb-014-version-history.png)

A deleted file stays in the two recycle bins for 93 days in total.

## Hand over a leaver's OneDrive files

As Aoife, I created a Word file, Client Handover, in OneDrive. A OneDrive is a personal SharePoint site, so an administrator can't open it until they've been made an admin of that site. In the **Microsoft 365 admin center → Active users → Aoife Brennan → OneDrive → Create link to files**, I got the link, which also gave my admin account that access.

![Aoife's OneDrive opened from the admin account](images/rb-014-onedrive-as-admin.png)

To give user.01 the access instead, I went to **SharePoint admin center → More features → User profiles → Manage User Profiles**, searched for Aoife, and picked **Manage site collection owners** from the account's menu. Under **Site Collection Administrators**, I added user.01 and removed my admin account. Aoife stays as the primary administrator.

![Site collection administrators: Aoife Brennan and user.01](images/rb-014-site-collection-owners.png)

As user.01, I opened Aoife's OneDrive with its full address, because the short address opens the signed-in user's own OneDrive. Then I used **Copy to** to put Client Handover in the Finance Documents library.

![Client Handover copied to the Finance Documents library](images/rb-014-client-handover-copied.png)

The copy matters because a leaver's OneDrive doesn't last. Without a licence it becomes read-only after 60 days and is archived after 93. If the account is deleted, the OneDrive is kept for 30 days by default. A copy only brings the latest version, so any version history has to come from the original.

## Where Teams keeps its files

As user.01, I went to [Teams](https://teams.microsoft.com) → **Create team → More create options → From group → Finance Documents**. Using the existing group connects the team to the existing site. Creating a team from scratch would make a second group and a second site.

![Create a team from the Finance Documents group](images/rb-014-team-from-group.png)

I uploaded a test file in the **General** channel, then found it in the Finance Documents site under **Documents → General**. A standard channel is a folder in the team site's library.

![The file uploaded in Teams, in the site's General folder](images/rb-014-general-folder.png)

Then I added a **private** channel named Payroll Review, uploaded a test file in its **Shared** tab and picked **Open in SharePoint**. The file wasn't in the Finance Documents site. A private channel gets its own SharePoint site, which only the channel's members can open.

![Payroll Review: the private channel's own SharePoint site](images/rb-014-private-channel-site.png)


