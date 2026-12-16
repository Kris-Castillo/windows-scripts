@echo off
:: Double-click this to run ClientSetup.ps1 (keep both files in the same folder).
:: It bypasses the execution policy for this one run only and asks for admin rights.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell.exe -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File \"%~dp0ClientSetup.ps1\"' -Verb RunAs"
