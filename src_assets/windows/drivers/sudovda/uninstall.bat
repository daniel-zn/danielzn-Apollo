@echo off
setlocal
pushd "%~dp0" || exit /b 1

if not exist "%~dp0nefconc.exe" (
  echo ERROR: Required SudoVDA file missing: nefconc.exe
  popd
  exit /b 1
)

"%~dp0nefconc.exe" --remove-device-node --hardware-id root\sudomaker\sudovda --class-guid "4D36E968-E325-11CE-BFC1-08002BE10318"
set "EXIT_CODE=%ERRORLEVEL%"

popd
exit /b %EXIT_CODE%
