# HelpdeskAD: the everyday Active Directory tasks of an L1/L2 service desk, with checks and a log line for the ticket.
Import-Module ActiveDirectory

function Get-UserStatus {
  <# .SYNOPSIS What to check first when a user "can't log in". #>
  param([Parameter(Mandatory)] [string] $Identity)
  $u = Get-ADUser $Identity -Properties Enabled, LockedOut, BadLogonCount, LastBadPasswordAttempt, PasswordLastSet,
        PasswordExpired, 'msDS-UserPasswordExpiryTimeComputed', LastLogonDate, AccountExpirationDate, MemberOf, Department
  [pscustomobject]@{
    User            = $u.SamAccountName
    Department      = $u.Department
    Enabled         = $u.Enabled
    LockedOut       = $u.LockedOut
    BadLogonCount   = $u.BadLogonCount
    LastBadPassword = $u.LastBadPasswordAttempt
    PasswordLastSet = $u.PasswordLastSet
    PasswordExpired = $u.PasswordExpired
    PasswordExpires = if ($u.'msDS-UserPasswordExpiryTimeComputed' -in 0, 9223372036854775807) { 'never' } else { [datetime]::FromFileTime($u.'msDS-UserPasswordExpiryTimeComputed') }
    AccountExpires  = $u.AccountExpirationDate
    LastLogon       = $u.LastLogonDate
    Groups          = ($u.MemberOf | ForEach-Object { ($_ -split ',')[0] -replace '^CN=' }) -join ', '
  }
}

function Unlock-UserAccount {
  param([Parameter(Mandatory)] [string] $Identity, [Parameter(Mandatory)] [string] $Ticket)
  $before = Get-ADUser $Identity -Properties LockedOut
  if (-not $before.LockedOut) { Write-Warning "$Identity is not locked. Check password, expiry or disabled state instead."; return }
  # Find where the lockout came from (PDC emulator logs event 4740 with the caller computer)
  $pdc = (Get-ADDomain).PDCEmulator
  $src = Get-WinEvent -ComputerName $pdc -FilterHashtable @{ LogName = 'Security'; Id = 4740 } -MaxEvents 50 -ErrorAction SilentlyContinue |
         Where-Object { $_.Properties[0].Value -eq $before.SamAccountName } | Select-Object -First 1
  Unlock-ADAccount $Identity
  [pscustomobject]@{ Ticket = $Ticket; User = $Identity; Action = 'Unlocked'; LockoutSource = $src.Properties[1].Value; Time = Get-Date }
}

function Reset-UserPassword {
  <# .SYNOPSIS Reset after identity verification; user must change it at next logon. #>
  param([Parameter(Mandatory)] [string] $Identity, [Parameter(Mandatory)] [string] $Ticket,
        [Parameter(Mandatory)] [securestring] $TemporaryPassword)
  Set-ADAccountPassword $Identity -Reset -NewPassword $TemporaryPassword
  Set-ADUser $Identity -ChangePasswordAtLogon $true
  Unlock-ADAccount $Identity -ErrorAction SilentlyContinue
  [pscustomobject]@{ Ticket = $Ticket; User = $Identity; Action = 'Password reset, change at next logon'; Time = Get-Date }
}

function New-Starter {
  <# .SYNOPSIS Onboarding: account like a colleague's (same groups), manager, change password at first logon. #>
  param([Parameter(Mandatory)] [string] $FirstName, [Parameter(Mandatory)] [string] $LastName,
        [Parameter(Mandatory)] [string] $CopyGroupsFrom, [Parameter(Mandatory)] [string] $Ticket,
        [Parameter(Mandatory)] [securestring] $InitialPassword)
  $tpl = Get-ADUser $CopyGroupsFrom -Properties Department, Title, Manager, MemberOf
  $sam = "$FirstName.$LastName".ToLower()
  $ou  = ($tpl.DistinguishedName -split ',', 2)[1]
  New-ADUser -Name "$FirstName $LastName" -GivenName $FirstName -Surname $LastName -SamAccountName $sam `
    -UserPrincipalName "$sam@lab.local" -Department $tpl.Department -Title $tpl.Title -Manager $tpl.Manager `
    -Path $ou -AccountPassword $InitialPassword -ChangePasswordAtLogon $true -Enabled $true
  $tpl.MemberOf | ForEach-Object { Add-ADGroupMember $_ -Members $sam }
  Get-UserStatus $sam | Select-Object User, Department, Enabled, Groups
}

function Remove-Leaver {
  <# .SYNOPSIS Offboarding: disable, strip groups (saved in the description), move to Disabled Users. Never delete on day one. #>
  param([Parameter(Mandatory)] [string] $Identity, [Parameter(Mandatory)] [string] $Ticket)
  $u = Get-ADUser $Identity -Properties MemberOf
  $groups = $u.MemberOf | ForEach-Object { ($_ -split ',')[0] -replace '^CN=' }
  Disable-ADAccount $Identity
  Set-ADUser $Identity -Description ("Left {0:yyyy-MM-dd} ({1}). Groups were: {2}" -f (Get-Date), $Ticket, ($groups -join '; '))
  $u.MemberOf | ForEach-Object { Remove-ADGroupMember $_ -Members $Identity -Confirm:$false }
  $dis = Get-ADOrganizationalUnit -Filter "Name -eq 'Disabled Users'"
  Move-ADObject $u.DistinguishedName -TargetPath $dis.DistinguishedName
  Get-ADUser $Identity -Properties Description | Select-Object SamAccountName, Enabled, DistinguishedName, Description
}

Export-ModuleMember -Function Get-UserStatus, Unlock-UserAccount, Reset-UserPassword, New-Starter, Remove-Leaver
