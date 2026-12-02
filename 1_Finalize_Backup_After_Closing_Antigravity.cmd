@echo off
title Antigravity - Finalize Backup Before Switching Laptops
echo ============================================================
echo   Finalizing Antigravity Migration Backup into OneDrive
echo ============================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Backup-Antigravity.ps1"
echo.
pause
