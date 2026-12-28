@echo off
setlocal
cd /d "%~dp0"
set "PS_BULOCHKA_TEST_DATA=%~dp0PS-TestData"
set "HAND2NOTE5_CONFIG_DIR=%PS_BULOCHKA_TEST_DATA%"
set "POKERDESK_CONFIG_DIR=%PS_BULOCHKA_TEST_DATA%"
start "" "%~dp0Bulochka-h5.exe" --db "%PS_BULOCHKA_TEST_DATA%\databases\test.pddb" --port 18786
