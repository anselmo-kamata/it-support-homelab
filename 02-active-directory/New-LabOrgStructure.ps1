<#
.SYNOPSIS
  Builds the company structure in lab.local: OUs per department, security groups (AGDLP),
  and user accounts from users.csv. Idempotent: safe to run again.
#>
param(
  [string] $CsvPath = "$PSScriptRoot\users.csv",
  [Parameter(Mandatory)] [securestring] $InitialPassword
)
Import-Module ActiveDirectory
$domainDN = (Get-ADDomain).DistinguishedName
$root = "OU=LAB Company,$domainDN"

function Ensure-OU($name, $path) {
  if (-not (Get-ADOrganizationalUnit -Filter "Name -eq '$name'" -SearchBase $path -SearchScope OneLevel -ErrorAction SilentlyContinue)) {
    New-ADOrganizationalUnit -Name $name -Path $path -ProtectedFromAccidentalDeletion $true
  }
  "OU=$name,$path"
}

Ensure-OU 'LAB Company' $domainDN | Out-Null
$usersOU   = Ensure-OU 'Users'     $root
$groupsOU  = Ensure-OU 'Groups'    $root
$compOU    = Ensure-OU 'Computers' $root
$disabled  = Ensure-OU 'Disabled Users' $root
redircmp $compOU | Out-Null   # new domain-joined PCs land in the right OU

$users = Import-Csv $CsvPath
foreach ($dept in ($users.Department | Sort-Object -Unique)) {
  $deptOU = Ensure-OU $dept $usersOU
  # Global group = people (role); Domain Local group = permission on a resource
  foreach ($g in @(@{N="GG_$dept"; S='Global'; D="All $dept staff"},
                   @{N="DL_Share_${dept}_RW"; S='DomainLocal'; D="Modify on \\DC01\$dept"})) {
    if (-not (Get-ADGroup -Filter "Name -eq '$($g.N)'" -ErrorAction SilentlyContinue)) {
      New-ADGroup -Name $g.N -GroupScope $g.S -GroupCategory Security -Path $groupsOU -Description $g.D
    }
  }
  Add-ADGroupMember "DL_Share_${dept}_RW" -Members "GG_$dept" -ErrorAction SilentlyContinue
}

foreach ($u in $users) {
  $sam = ("{0}.{1}" -f $u.FirstName, $u.LastName).ToLower()
  if (Get-ADUser -Filter "SamAccountName -eq '$sam'" -ErrorAction SilentlyContinue) { continue }
  New-ADUser -Name "$($u.FirstName) $($u.LastName)" -GivenName $u.FirstName -Surname $u.LastName `
    -SamAccountName $sam -UserPrincipalName "$sam@lab.local" -Department $u.Department -Title $u.Title `
    -Path "OU=$($u.Department),$usersOU" -AccountPassword $InitialPassword -ChangePasswordAtLogon $true -Enabled $true
  Add-ADGroupMember "GG_$($u.Department)" -Members $sam
}
# Managers after everyone exists
foreach ($u in $users | Where-Object Manager) {
  Set-ADUser ("{0}.{1}" -f $u.FirstName, $u.LastName).ToLower() -Manager $u.Manager.ToLower()
}
# IT staff get helpdesk rights through a group, never through Domain Admins
if (-not (Get-ADGroup -Filter "Name -eq 'GG_Helpdesk'" -ErrorAction SilentlyContinue)) {
  New-ADGroup -Name GG_Helpdesk -GroupScope Global -Path $groupsOU -Description 'Can reset passwords and unlock accounts in OU=Users'
}
Add-ADGroupMember GG_Helpdesk -Members tomek.mazur
dsacls $usersOU /I:S /G "LAB\GG_Helpdesk:CA;Reset Password;user" "LAB\GG_Helpdesk:RPWP;lockoutTime;user" "LAB\GG_Helpdesk:RPWP;pwdLastSet;user" | Out-Null

Get-ADUser -Filter * -SearchBase $usersOU -Properties Department, Title |
  Sort-Object Department | Format-Table Name, SamAccountName, Department, Title -AutoSize
