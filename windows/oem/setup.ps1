# localci: prepares the Windows VM for CI. Runs once, as administrator, at the end of installation.
# Installs OpenSSH Server (key login for the localci user), Node.js LTS and Git, then writes
# C:\localci\ready.txt, which is how localci knows the VM is ready.
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
New-Item -ItemType Directory -Force C:\localci | Out-Null
Remove-Item C:\localci\ready.txt -ErrorAction SilentlyContinue
function Log($m) {
  $line = "$(Get-Date -Format s) $m"
  Add-Content C:\localci\setup.log $line
  Write-Host $line
}
function Download($url, $file) {
  for ($i = 0; $i -lt 5; $i++) {
    try { Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $file; return $true } catch { Log "download failed ($url): $_"; Start-Sleep 10 }
  }
  return $false
}
function GithubAsset($repo, $pattern) {
  $r = Invoke-RestMethod -UseBasicParsing "https://api.github.com/repos/$repo/releases/latest"
  ($r.assets | Where-Object { $_.name -match $pattern } | Select-Object -First 1).browser_download_url
}

# The VM is a CI machine: no sleep, no real-time scanning slowing every build, no reboots for updates.
powercfg /change standby-timeout-ac 0
powercfg /change monitor-timeout-ac 0
powercfg /hibernate off
try { Set-MpPreference -DisableRealtimeMonitoring $true -ErrorAction Stop } catch { Log "Defender real-time scanning stays on: $_" }
try { Add-MpPreference -ExclusionPath 'C:\localci' } catch {}
New-Item -Force 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' | Out-Null
Set-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -Name NoAutoRebootWithLoggedOnUsers -Value 1 -Type DWord
Set-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -Name NoAutoUpdate -Value 1 -Type DWord

# OpenSSH Server: the GitHub release (fast), else the Windows capability (Windows Update).
Log 'installing OpenSSH Server'
$ok = $false
try {
  $url = GithubAsset 'PowerShell/Win32-OpenSSH' 'OpenSSH-Win64-v.*\.msi$'
  if ($url -and (Download $url C:\localci\openssh.msi)) {
    Start-Process msiexec -Wait -ArgumentList '/i', 'C:\localci\openssh.msi', '/qn', 'ADDLOCAL=Server,Client'
    $ok = [bool](Get-Service sshd -ErrorAction SilentlyContinue)
  }
} catch { Log "OpenSSH MSI failed: $_" }
if (-not $ok) { Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0 | Out-Null }
New-Item -ItemType Directory -Force C:\ProgramData\ssh | Out-Null
Copy-Item C:\OEM\localci.pub C:\ProgramData\ssh\administrators_authorized_keys -Force
icacls C:\ProgramData\ssh\administrators_authorized_keys /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null
Set-Service sshd -StartupType Automatic
Start-Service sshd
New-NetFirewallRule -Name localci-ssh -DisplayName 'localci SSH' -Protocol TCP -LocalPort 22 -Action Allow -ErrorAction SilentlyContinue | Out-Null

# Node.js LTS
Log 'installing Node.js LTS'
try {
  # Windows PowerShell passes a JSON array down the pipeline as one object: store it first.
  $releases = Invoke-RestMethod -UseBasicParsing https://nodejs.org/dist/index.json
  $lts = ($releases | Where-Object { $_.lts } | Select-Object -First 1).version
  if (Download "https://nodejs.org/dist/$lts/node-$lts-x64.msi" C:\localci\node.msi) { Start-Process msiexec -Wait -ArgumentList '/i', 'C:\localci\node.msi', '/qn' }
} catch { Log "Node.js failed: $_" }

# Git for Windows
Log 'installing Git'
try {
  $url = GithubAsset 'git-for-windows/git' 'Git-.*-64-bit\.exe$'
  if ($url -and (Download $url C:\localci\git.exe)) { Start-Process C:\localci\git.exe -Wait -ArgumentList '/VERYSILENT', '/NORESTART', '/NOCANCEL', '/SP-' }
} catch { Log "Git failed: $_" }

Remove-Item C:\localci\*.msi, C:\localci\git.exe -ErrorAction SilentlyContinue

# Validate the installed tools with the updated machine PATH.
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
foreach ($tool in 'node.exe', 'npm.cmd', 'git.exe') {
  if (!(Get-Command $tool -ErrorAction SilentlyContinue)) {
    Log "$tool is missing from PATH"
    exit 1
  }
}
try {
  Restart-Service sshd -ErrorAction Stop
  'ready' | Set-Content C:\localci\ready.txt -ErrorAction Stop
  Log 'ready'
} catch {
  Log "OpenSSH readiness check failed: $_"
  exit 1
}
