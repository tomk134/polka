@echo off
rem Polka: starts the game. The first start asks where your copy of the game is.
start "POLKA" /min powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0launch.ps1" %*
