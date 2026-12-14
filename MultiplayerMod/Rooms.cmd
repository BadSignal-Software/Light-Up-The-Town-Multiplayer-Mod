@echo off
setlocal
cd /d "%~dp0" || exit /b 1
start "" /b "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -STA -WindowStyle Hidden -Command "try { $ErrorActionPreference='Stop'; Add-Type -Path '.\RoomClient.cs' -ReferencedAssemblies 'System.dll','System.Core.dll','System.Windows.Forms.dll'; [RoomClient]::Run((Get-Location).Path) } catch { $_.Exception.Message | Out-File -Encoding utf8 room_start_error.txt; exit 1 }"
