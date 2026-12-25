@echo off
setlocal
pushd "%~dp0" || exit /b 1

for %%F in (sudovda.cer sudovda.cat SudoVDA.inf SudoVDA.dll nefconc.exe) do (
  if not exist "%%F" (
    echo ERROR: Required SudoVDA file missing: %%F
    popd
    exit /b 1
  )
)

set "CERTUTIL=%SystemRoot%\System32\certutil.exe"
if not exist "%CERTUTIL%" (
  echo ERROR: certutil.exe not found at %CERTUTIL%
  popd
  exit /b 1
)

echo ================
echo Installing cert for the SudoVDA driver...

"%CERTUTIL%" -addstore -f root "%~dp0sudovda.cer"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
  echo ERROR: Failed to install sudovda.cer into root store ^(exit code %EXIT_CODE%^).
  goto :fail
)

"%CERTUTIL%" -addstore -f TrustedPublisher "%~dp0sudovda.cer"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
  echo ERROR: Failed to install sudovda.cer into TrustedPublisher store ^(exit code %EXIT_CODE%^).
  goto :fail
)

echo ================
echo Removing the old driver... It's OK to show an error if you're installing the driver for the first time.

"%~dp0nefconc.exe" --remove-device-node --hardware-id root\sudomaker\sudovda --class-guid "4D36E968-E325-11CE-BFC1-08002BE10318"

echo ================
echo Installing the new driver...

"%~dp0nefconc.exe" --create-device-node --class-name Display --class-guid "4D36E968-E325-11CE-BFC1-08002BE10318" --hardware-id root\sudomaker\sudovda
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
  echo ERROR: Failed to create SudoVDA device node ^(exit code %EXIT_CODE%^).
  goto :fail
)

"%~dp0nefconc.exe" --install-driver --inf-path "%~dp0SudoVDA.inf"
set "EXIT_CODE=%ERRORLEVEL%"
if "%EXIT_CODE%"=="3010" (
  echo ================
  echo SudoVDA driver installed; a reboot is required to finish setup.
  popd
  exit /b 3010
)
if not "%EXIT_CODE%"=="0" (
  echo ERROR: Failed to install SudoVDA driver ^(exit code %EXIT_CODE%^).
  goto :fail
)

echo ================
echo Done!

popd
exit /b 0

:fail
echo ================
echo ERROR: SudoVDA driver installation failed ^(exit code %EXIT_CODE%^).
popd
exit /b %EXIT_CODE%
