# PC setup script

A PowerShell script that sets up a new Windows PC so I don't have to click through it by hand.

## How to run it
1. Keep `ClientSetup.bat` and `ClientSetup.ps1` in the same folder (I run them off a USB drive).
2. Double-click `ClientSetup.bat` and approve the admin prompt.
3. Pick a profile: **1** Gaming or **2** Senior. It runs on its own from there.

## What it does
- Creates a System Restore point before changing anything
- Installs the profile's apps with winget (Steam and Discord for Gaming; Microsoft 365, Zoom and Adobe Reader for Senior)
- Installs the NVIDIA or AMD app on gaming PCs
- Removes bloatware and preloaded game apps
- Disables startup apps (reversible in Task Manager)
- Blocks website notifications in Chrome, Edge and Firefox
- Sets power settings, time zone and file extensions, and adds desktop icons
- Runs Windows Update
- Saves a log to the Desktop and prints a summary

## Before you run it
Read the CONFIG section at the top. It changes system settings and browser policies (browsers will say "Managed by your organization"), and it disables startup apps except the ones listed in `$StartupKeep`. Add your antivirus or driver utilities there if you want them left alone. The time zone defaults to Pacific.
