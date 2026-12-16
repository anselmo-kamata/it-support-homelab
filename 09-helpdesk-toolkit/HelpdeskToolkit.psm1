# HelpdeskToolkit: first-line diagnostics I run on a user's Windows PC.
# Import-Module .\HelpdeskToolkit.psm1 ; Get-Command -Module HelpdeskToolkit

function Get-PCHealthReport {
  <# .SYNOPSIS One-screen health check: OS, uptime, CPU/RAM, disks, pending reboot, Defender. #>
  [CmdletBinding()] param([string] $HtmlPath)
  $os   = Get-CimInstance Win32_OperatingSystem
  $cs   = Get-CimInstance Win32_ComputerSystem
  $cpu  = (Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average
  $up   = (Get-Date) - $os.LastBootUpTime
  $pending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
             (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
  $def = try { Get-MpComputerStatus -ErrorAction Stop } catch { $null }
  $disks = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
    [pscustomobject]@{ Drive = $_.DeviceID; SizeGB = [math]::Round($_.Size/1GB,1)
      FreeGB = [math]::Round($_.FreeSpace/1GB,1); FreePct = [math]::Round(100*$_.FreeSpace/$_.Size,0) } }
  $r = [pscustomobject]@{
    Computer      = $env:COMPUTERNAME
    OS            = "$($os.Caption) build $($os.BuildNumber)"
    Uptime        = '{0}d {1}h {2}m' -f $up.Days, $up.Hours, $up.Minutes
    CpuLoadPct    = $cpu
    RamGB         = [math]::Round($cs.TotalPhysicalMemory/1GB,1)
    RamFreePct    = [math]::Round(100*$os.FreePhysicalMemory*1KB/$cs.TotalPhysicalMemory,0)
    PendingReboot = $pending
    Defender      = if ($def) { "RealTime=$($def.RealTimeProtectionEnabled), Signatures $($def.AntivirusSignatureAge) day(s) old" } else { 'not available' }
    Disks         = $disks
  }
  $warnings = @()
  if ($up.TotalDays -gt 7) { $warnings += 'Uptime over 7 days: ask the user to restart.' }
  if ($pending) { $warnings += 'Reboot pending after updates.' }
  $disks | Where-Object FreePct -lt 15 | ForEach-Object { $warnings += "Drive $($_.Drive) has only $($_.FreePct)% free." }
  $r | Add-Member Warnings $warnings
  if ($HtmlPath) {
    $r | Select-Object * -ExcludeProperty Disks, Warnings | ConvertTo-Html -As List -Fragment -PreContent '<h2>PC health</h2>' |
      Out-String | ForEach-Object { $_ + ($disks | ConvertTo-Html -Fragment -PreContent '<h3>Disks</h3>' | Out-String) +
      '<h3>Warnings</h3><ul>' + (($warnings | ForEach-Object { "<li>$_</li>" }) -join '') + '</ul>' } |
      Set-Content -Encoding utf8 $HtmlPath
  }
  $r
}

function Test-NetworkPath {
  <# .SYNOPSIS "No internet" triage, layer by layer: adapter, IP, gateway, DNS, HTTPS. Stops where it breaks. #>
  [CmdletBinding()] param([string] $TestHost = 'www.microsoft.com')
  $steps = [System.Collections.Generic.List[object]]::new()
  function add($n, $ok, $d) { $steps.Add([pscustomobject]@{ Step = $n; Result = if ($ok) {'PASS'} else {'FAIL'}; Detail = $d }) ; $ok }
  $cfg = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1
  if (-not (add '1 Adapter up with gateway' $cfg ($(if ($cfg) { $cfg.InterfaceAlias } else { 'no active adapter with a default gateway' }))) ) { return $steps }
  $ip = $cfg.IPv4Address.IPAddress
  if (-not (add '2 Valid IPv4 (not APIPA)' ($ip -notlike '169.254.*') $ip)) { return $steps }
  $gw = $cfg.IPv4DefaultGateway.NextHop
  if (-not (add '3 Gateway replies' (Test-Connection $gw -Count 2 -Quiet) $gw)) { return $steps }
  $dns = try { (Resolve-DnsName $TestHost -ErrorAction Stop | Where-Object IPAddress | Select-Object -First 1).IPAddress } catch { $null }
  if (-not (add '4 DNS resolves' $dns "$TestHost -> $dns (servers: $($cfg.DNSServer.ServerAddresses -join ', '))")) { return $steps }
  $tcp = Test-NetConnection $TestHost -Port 443 -WarningAction SilentlyContinue
  [void](add '5 HTTPS port 443 open' $tcp.TcpTestSucceeded "$TestHost : 443")
  $steps
}

function Get-RecentErrors {
  <# .SYNOPSIS Groups System/Application errors from the last N hours so the noisy ones stand out. #>
  [CmdletBinding()] param([int] $Hours = 24, [int] $Top = 10)
  Get-WinEvent -FilterHashtable @{ LogName = 'System','Application'; Level = 1,2; StartTime = (Get-Date).AddHours(-$Hours) } -ErrorAction SilentlyContinue |
    Group-Object ProviderName, Id | Sort-Object Count -Descending | Select-Object -First $Top |
    ForEach-Object { $e = $_.Group[0]
      [pscustomobject]@{ Count = $_.Count; Source = $e.ProviderName; EventId = $e.Id; Log = $e.LogName
        LastSeen = ($_.Group | Sort-Object TimeCreated -Descending)[0].TimeCreated
        Message = ($e.Message -split "`n")[0].Trim() } }
}

function Clear-UserTemp {
  <# .SYNOPSIS Removes temp files older than N days from the user's and Windows temp folders. Supports -WhatIf. #>
  [CmdletBinding(SupportsShouldProcess)] param([int] $OlderThanDays = 7)
  $before = (Get-PSDrive C).Free
  $limit = (Get-Date).AddDays(-$OlderThanDays)
  foreach ($p in @($env:TEMP, "$env:WINDIR\Temp")) {
    Get-ChildItem $p -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object LastWriteTime -lt $limit |
      ForEach-Object { if ($PSCmdlet.ShouldProcess($_.FullName, 'Delete')) { Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue } }
  }
  [pscustomobject]@{ FreedMB = [math]::Round(((Get-PSDrive C).Free - $before)/1MB,1) }
}

Export-ModuleMember -Function Get-PCHealthReport, Test-NetworkPath, Get-RecentErrors, Clear-UserTemp
