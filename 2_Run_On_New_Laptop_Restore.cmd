@echo off
title Antigravity - Restore Onto New Laptop
echo ============================================================
echo   Restoring Antigravity Data Onto This Computer
echo ============================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Restore-Antigravity.ps1"
echo.
pause
