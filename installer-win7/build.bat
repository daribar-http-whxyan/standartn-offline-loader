@echo off
chcp 65001 >nul
set "ISCC=%LOCALAPPDATA%\Programs\InnoSetup-6.7.1\ISCC.exe"
if not exist "%ISCC%" (
  echo Inno Setup 6.7.1 not found: %ISCC%
  pause
  exit /b 1
)
"%ISCC%" /O"%~dp0ready" "%~dp0source\utochka-setup-win7.iss"
if errorlevel 1 goto fail
"%ISCC%" /O"%~dp0ready" "%~dp0source\utochka-setup-win7-DEV.iss"
if errorlevel 1 goto fail
echo.
echo OK: %~dp0ready
pause
exit /b 0
:fail
echo.
echo BUILD FAILED
pause
exit /b 1
