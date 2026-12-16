<#
.SYNOPSIS
  Breaks and fixes each Windows scenario on DC01 and writes the work log to evidence\scenario-N.txt.
  Run on DC01:  C:\lab\05-windows-scenarios\Run-Scenarios.ps1 -Scenario 1,2,3,4,6
#>
param([int[]] $Scenario = @(1, 2, 3, 4, 6))
$out = Join-Path $PSScriptRoot 'evidence'
New-Item -ItemType Directory -Force $out | Out-Null
foreach ($n in $Scenario) {
  & "$PSScriptRoot\Invoke-ADScenario.ps1" -Scenario $n -Mode Break | Out-Null
  Start-Sleep 3
  $log = & "$PSScriptRoot\Invoke-ADScenario.ps1" -Scenario $n -Mode Fix
  @("# Scenario $n - $env:COMPUTERNAME - $(Get-Date -Format 'yyyy-MM-dd HH:mm')", '') + $log |
    Set-Content -Encoding utf8 (Join-Path $out "scenario-$n.txt")
  "scenario $n done"
}
