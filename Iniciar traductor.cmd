@echo off
powershell.exe -NoProfile -Command "Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File \"%~dp0traductor.ps1\"'"
