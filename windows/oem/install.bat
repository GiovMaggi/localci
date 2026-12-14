@echo off
rem Run once by the Windows VM at the end of its installation (dockur/windows copies /oem to C:\OEM).
powershell -NoProfile -ExecutionPolicy Bypass -File C:\OEM\setup.ps1 > C:\OEM\setup.log 2>&1
