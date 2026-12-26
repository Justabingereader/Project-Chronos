# KB-010: External sharing blocked on one SharePoint site ("Your organization doesn't allow sharing with external recipients")

Symptom: User 01 reported that they couldn't share a file (Budget 2027) from the Finance Documents SharePoint site with an outside accountant. The same share had worked the day before, and nothing had changed on the user's side.

Environment: SharePoint Online (Business Premium trial), SharePoint admin center, host laptop (Latitude 5410, Windows 11), Chrome 159.0.8154.113 (normal and private windows), Edge InPrivate 159.0.4402.78.

Cause: External file sharing on the Finance Documents site (SharePoint admin center > Active sites > Finance Documents > Settings) was set to Existing guests. That only allows sharing with guests who already have an account in the directory. The accountant's guest account had been deleted, so they counted as a new guest and were refused.

Evidence: I reproduced the error as User 01. Adding the accountant's address in the Share dialog returned `Your organization doesn't allow sharing with external recipients.` The message is misleading, because it blames the organisation when only one site was blocked.

![User 01 blocked: "Your organization doesn't allow sharing with external recipients" (address redacted)](images/kb-010-sharing-blocked.png)

I worked from broad to narrow, starting with the organisation's sharing policy and then the site's own settings. The site was set to Existing guests.

![Finance Documents: External file sharing set to Existing guests](images/kb-010-site-existing-guests.png)

Fix: I changed External file sharing on the site from Existing guests to New and existing guests, and left the organisation's settings alone. Anyone would also have cleared the error, but it allows links that don't need a sign-in, which is more access than the ticket needed.

![Finance Documents: External file sharing set to New and existing guests](images/kb-010-site-setting-restored.png)

I retested as User 01, and the accountant was added with Can view. From the accountant's side, the emailed link opened Budget 2027 in viewing mode. Changing only the site setting fixed it, which confirms that the block was on the site and not the organisation.

![After the fix: the accountant is added as an external user with Can view (address redacted)](images/kb-010-guest-added.png)

![The accountant has Budget 2027 open in viewing mode (guest name redacted)](images/kb-010-guest-opens-file.png)



Prevention: A scheduled script could compare the external sharing setting of the Finance Documents site with an approved baseline and send a notification when it changes.
