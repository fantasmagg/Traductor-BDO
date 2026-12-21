@echo off
net session >nul 2>&1
if errorlevel 1 (
  powershell.exe -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)
echo Probando el traductor. No cierres esta ventana.
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0traductor.ps1" > "%~dp0registro.txt" 2>&1
echo Codigo de salida: %errorlevel% >> "%~dp0registro.txt"
type "%~dp0registro.txt"
pause
