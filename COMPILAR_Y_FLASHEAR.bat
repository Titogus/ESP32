@echo off
setlocal
cd /d "%~dp0"

set "PY=C:\Users\gusga\AppData\Local\Programs\Python\Python312\python.exe"

if not exist "%PY%" (
    echo No encuentro Python en:
    echo   %PY%
    echo Instala Python 3.12 o ajusta la variable PY en este archivo.
    goto :fin
)

echo ============================================================
echo  CYD Proxmox - compilar y flashear ESPHome
echo ============================================================
echo.
set "PUERTO="
set /p PUERTO=Puerto COM de la placa [COM5]:
if "%PUERTO%"=="" set "PUERTO=COM5"

echo.
echo [1/2] Compilando cyd-proxmox.yaml ...
"%PY%" -m esphome compile cyd-proxmox.yaml
if errorlevel 1 (
    echo.
    echo *** La compilacion fallo. No se ha flasheado nada. ***
    goto :fin
)

echo.
echo [2/2] Flasheando por %PUERTO% ...
"%PY%" -m esphome upload cyd-proxmox.yaml --device %PUERTO%
if errorlevel 1 (
    echo.
    echo *** Fallo el flasheo. Comprueba el cable, el puerto y que la placa este conectada. ***
    goto :fin
)

echo.
echo ============================================================
echo  LISTO. La placa ya tiene el firmware.
echo  Para ver los logs en vivo:
echo    "%PY%" -m esphome logs cyd-proxmox.yaml --device %PUERTO%
echo ============================================================

:fin
echo.
pause
endlocal
