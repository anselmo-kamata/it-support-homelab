<#
.SYNOPSIS
  Runs PowerShell inside a lab VM through VirtualBox Guest Additions (no network access to the VM needed).
  The repository scripts are copied to C:\lab on the guest first (as a zip), so they can be called by path.
.EXAMPLE
  .\Invoke-InLab.ps1 -Vm DC01 -Command 'C:\lab\01-build\Install-LabDC.ps1 -DsrmPassword (ConvertTo-SecureString $env:LAB_DSRM -AsPlainText -Force)'
#>
param(
  [Parameter(Mandatory)] [string] $Vm,
  [Parameter(Mandatory)] [string] $Command,
  [string] $User = 'labadmin',          # after promotion: 'LAB\labadmin'
  [switch] $NoCopy,
  [string] $SecretsFile = "$PSScriptRoot\..\.lab-secrets.local.json"
)
$ErrorActionPreference = 'Continue'
$vbox = 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'
$s = Get-Content $SecretsFile -Raw | ConvertFrom-Json
$work = New-Item -ItemType Directory -Force (Join-Path $env:TEMP "inlab-$PID")
$pwFile = Join-Path $work 'pw.txt'
Set-Content -NoNewline -Encoding ascii $pwFile $s.LabAdmin
function Guest { & $vbox guestcontrol $Vm --username $User --passwordfile $pwFile @args 2>&1 |
                   Where-Object { "$_" -notmatch '^\d+%' } | ForEach-Object { "$_" } }
try {
  # The command goes in a script file, so quoting survives the trip
  $runFile = Join-Path $work 'run.ps1'
  Set-Content -Encoding utf8 $runFile "`$ErrorActionPreference = 'Continue'`n$Command"
  Guest mkdir --parents 'C:\lab-drop' | Out-Null
  Guest copyto $runFile 'C:\lab-drop\run.ps1'
  $prep = ''
  if (-not $NoCopy) {
    $repo = Resolve-Path "$PSScriptRoot\.."
    $zip = Join-Path $work 'lab.zip'
    Compress-Archive -Path (Get-ChildItem $repo -Directory | Where-Object Name -match '^\d\d-').FullName -DestinationPath $zip -Force
    Guest copyto $zip 'C:\lab-drop\lab.zip'
    $prep = "Expand-Archive C:\lab-drop\lab.zip C:\lab -Force; "
  }
  # Lab secrets reach the guest only as environment variables of this one process.
  # '--' is quoted because PowerShell swallows a bare -- passed to a function.
  Guest run --putenv "LAB_DSRM=$($s.DsrmPassword)" --putenv "LAB_USERPW=$($s.DefaultUserPassword)" --putenv "LAB_ADMIN=$($s.LabAdmin)" `
    --exe 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' '--' `
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "${prep}C:\lab-drop\run.ps1 *>&1 | Out-String -Width 180"
} finally { Remove-Item $work -Recurse -Force }



