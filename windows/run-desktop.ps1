param([Parameter(Mandatory = $true)][string]$Stage, [int]$TimeoutSeconds = 3600)

$ErrorActionPreference = 'Stop'
$directory = Split-Path $PWD.Path -Parent
$task = 'localci-' + (Split-Path $directory -Leaf)
$launch = Join-Path $directory 'desktop.cmd'
$log = Join-Path $directory 'desktop.log'
$result = Join-Path $directory 'desktop.exit'
$powershell = Join-Path $PSHOME 'powershell.exe'
$worker = Join-Path $directory 'desktop.ps1'

@'
param([string]$Stage)
$ErrorActionPreference = 'Stop'
& $Stage
if ($LASTEXITCODE) { exit $LASTEXITCODE }
'@ | Set-Content -LiteralPath $worker -Encoding ASCII

$lines = @('@echo off', 'chcp 65001 > nul')
foreach ($key in 'CI', 'LOCALCI', 'LOCALCI_STAGE', 'LOCALCI_ARTIFACTS', 'LOCALCI_COMMIT', 'LOCALCI_BRANCH') {
  $value = [Environment]::GetEnvironmentVariable($key)
  $lines += "set `"$key=$value`""
}
$lines += "`"$powershell`" -NoProfile -ExecutionPolicy Bypass -File `"$worker`" -Stage `"$Stage`" > `"$log`" 2>&1"
$lines += "echo %errorlevel% > `"$result.tmp`""
$lines += "move /y `"$result.tmp`" `"$result`" > nul"
$lines | Set-Content -LiteralPath $launch -Encoding ASCII

$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
$action = New-ScheduledTaskAction -Execute $env:ComSpec -Argument "/d /c `"$launch`"" -WorkingDirectory $PWD.Path
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Seconds $TimeoutSeconds)
Register-ScheduledTask -TaskName $task -Principal $principal -Action $action -Settings $settings | Out-Null
try {
  Write-Output "Running $Stage in the Windows desktop session for $user"
  Start-ScheduledTask -TaskName $task
  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  while (!(Test-Path -LiteralPath $result)) {
    if ((Get-Date) -ge $deadline) { throw 'Windows desktop stage timed out' }
    if ((Get-ScheduledTask -TaskName $task).State -ne 'Running') {
      $info = Get-ScheduledTaskInfo -TaskName $task
      if ($info.LastRunTime -gt $deadline.AddSeconds(-$TimeoutSeconds)) {
        if (Test-Path -LiteralPath $result) { break }
        throw "Windows desktop task exited without a result (Task Scheduler code $($info.LastTaskResult))"
      }
    }
    Start-Sleep -Seconds 1
  }
  $exitCode = [int](Get-Content -LiteralPath $result)
} finally {
  if ((Get-ScheduledTask -TaskName $task).State -eq 'Running') {
    Stop-ScheduledTask -TaskName $task
  }
  Unregister-ScheduledTask -TaskName $task -Confirm:$false
  if (Test-Path -LiteralPath $log) {
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    Get-Content -LiteralPath $log -Encoding UTF8
  }
}
exit $exitCode
