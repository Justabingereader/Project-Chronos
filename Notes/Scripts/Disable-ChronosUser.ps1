function Disable-ChronosUser {
	param (
	    [Parameter(Mandatory=$true)]
	    [string]$SamAccountName,

	    [Parameter(Mandatory=$true)]
	    [int]$TicketNumber
	)

	$UPN = $SamAccountName + "@chronos.saintshubs.com"

	$Config = Import-PowerShellDataFile -Path "C:\Scripts\chronos-config.psd1"

	Add-Type -AssemblyName System.Web
	$PlainPassword  = [System.Web.Security.Membership]::GeneratePassword(14, 3)
	$SecurePassword = ConvertTo-SecureString -String $PlainPassword -AsPlainText -Force

	$LogFolder = "C:\Logs"
	if (-not (Test-Path $LogFolder)) { New-Item -ItemType Directory -Path $LogFolder | Out-Null }

	$LogPath = "$LogFolder\OffboardingTicketsv1.csv"
	if (Test-Path $LogPath) {
		$PastRecords = Import-Csv -Path $LogPath
		if ($PastRecords.TicketNumber -contains $TicketNumber) {
			Write-Warning "Ticket $TicketNumber has already been processed. Stopping script."
			return
		}
	}

	# 1. Convert mailbox to shared BEFORE anything removes the licence.
	#    If this fails, stop: disabling first would disconnect the mailbox.
	try {
		Connect-ExchangeOnline -AppId $Config.ClientId -CertificateThumbprint $Config.Thumbprint `
			-Organization $Config.Organization -ShowBanner:$false -ErrorAction Stop
		$Mailbox = Get-Mailbox -Identity $UPN -ErrorAction SilentlyContinue
		if ($Mailbox) {
			if ($Mailbox.RecipientTypeDetails -ne "SharedMailbox") {
				Set-Mailbox -Identity $UPN -Type Shared -ErrorAction Stop
			}
			# Conversion is applied asynchronously: poll until it shows, up to 3 minutes
			$Deadline = (Get-Date).AddMinutes(3)
			do {
				$Type = (Get-Mailbox -Identity $UPN).RecipientTypeDetails
				if ($Type -eq "SharedMailbox") { break }
				Start-Sleep -Seconds 10
			} until ((Get-Date) -gt $Deadline)
			if ($Type -ne "SharedMailbox") {
				throw "$UPN is still not a SharedMailbox after 3 minutes"
			}
			$MailboxNote = "SharedMailbox"
		}
		else {
			$MailboxNote = "No mailbox"
		}
	}
	catch {
		Write-Host "Mailbox step failed. Leaver STOPPED before disable: $($_.Exception.Message)" -ForegroundColor Red
		return
	}
	finally {
		Disconnect-ExchangeOnline -Confirm:$false -ErrorAction SilentlyContinue
	}

	# 2. Disable and reset password
	try {
		Disable-ADAccount -Identity $SamAccountName -ErrorAction Stop
		Write-Host "$SamAccountName Successfully Disabled" -ForegroundColor Green
	}
	catch {
		Write-Host "$SamAccountName either doesn't exist or has already been deleted" -ForegroundColor Red
		Write-Host $_.Exception.Message -ForegroundColor Yellow
		return
	}
	try {
		Set-ADAccountPassword -Identity $SamAccountName -Reset -NewPassword $SecurePassword -ErrorAction Stop
	}
	catch {
		Write-Host "Account Password could not be verified as successfully reset, kindly check Set-ADAccountPassword cmdlet in script" -ForegroundColor Red
		Write-Host $_.Exception.Message -ForegroundColor Yellow
	}

	# 3. Strip groups, stamp description, move to Leavers
	$Groups = Get-ADPrincipalGroupMembership -Identity $SamAccountName | Where-Object { $_.Name -ne "Domain Users" }
	try {
		$GroupNote = ""
		if ($Groups) {
			$GroupNote = "Removed groups: $(($Groups.Name) -join ', '). "
			foreach ($Group in $Groups) { Remove-ADGroupMember -Identity $Group -Members $SamAccountName -Confirm:$false }
		}
		Set-ADUser -Identity $SamAccountName -Description "$GroupNote Disabled $(Get-Date -Format 'yyyy-MM-dd'), ticket $TicketNumber" -ErrorAction Stop
		Get-ADUser $SamAccountName | Move-ADObject -TargetPath "OU=Leavers,OU=Chronos,DC=chronos,DC=lab" -ErrorAction Stop
	}
	catch {
		Write-Host $_.Exception.Message -ForegroundColor Yellow
	}

	# 4. Sync, then revoke cloud sessions
	Start-Process powershell -ArgumentList '-NoProfile -Command "Import-Module ADSync; Start-ADSyncSyncCycle -PolicyType Delta | Out-Null; Start-Sleep 5; while ((Get-ADSyncScheduler).SyncCycleInProgress) { Start-Sleep 5 }"' -Wait -NoNewWindow
	# Graph and ExchangeOnlineManagement ship conflicting auth DLLs and break each
	# other in one session (either load order). Run the revoke in its own process.
	$UserUPN = (Get-ADUser -Identity $SamAccountName -Properties UserPrincipalName).UserPrincipalName
	$RevokeBlock = {
		param($ClientId, $TenantId, $Thumbprint, $User)
		try {
			Connect-MgGraph -ClientId $ClientId -TenantId $TenantId -CertificateThumbprint $Thumbprint -NoWelcome -ErrorAction Stop
			(Revoke-MgUserSignInSession -UserId $User -ErrorAction Stop).Value
		}
		catch { "FAILED: $($_.Exception.Message)" }
		finally { Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null }
	}
	$isRevoked = powershell.exe -NoProfile -Command $RevokeBlock -args $Config.ClientId, $Config.TenantId, $Config.Thumbprint, $UserUPN
	if ($isRevoked -eq $true) {
		Write-Output "User Session was successfully revoked"
	}
	else {
		Write-Warning "$isRevoked"
	}

	[PSCustomObject]@{
		Date         = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
		TicketNumber = $TicketNumber
		Username     = $SamAccountName
		RunBy        = $env:USERNAME
		Revoked      = $isRevoked
	} | Export-Csv -Path $LogPath -Append -NoTypeInformation
}
