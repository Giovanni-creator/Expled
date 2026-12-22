@echo off
setlocal
cd /d "%~dp0"

echo ==================================================
echo   Expled para Windows - Auditoria y Compilacion
echo ==================================================
echo.

where node >nul 2>nul
if errorlevel 1 (
    echo [ERROR] No se encontro Node.js en este PC.
    echo Descarga e instala Node.js LTS desde https://nodejs.org y vuelve a ejecutar este archivo.
    pause
    exit /b 1
)

echo 1/3 Instalando dependencias actualizadas de npm...
call npm install
if errorlevel 1 (
    echo [ERROR] Fallo la instalacion de dependencias.
    pause
    exit /b 1
)

echo.
echo 2/3 Auditando dependencias de produccion de Expled...
call npm audit --omit=dev --audit-level=high
if errorlevel 1 (
    echo [ALERTA] Se detectaron vulnerabilidades altas o criticas en dependencias de produccion.
    echo Ejecuta "npm audit" para ver el detalle antes de continuar.
    pause
    exit /b 1
)

echo.
echo 3/3 Compilando React y empaquetando Expled.exe sin requerir privilegios de administrador...
set CSC_IDENTITY_AUTO_DISCOVERY=false
call npm run build:win
if errorlevel 1 (
    echo [ERROR] Fallo la compilacion de Windows.
    pause
    exit /b 1
)

echo.
echo ==================================================
echo   Listo! Tus ejecutables estan en: dist_win\
echo   - dist_win\Expled-0.1.0-portable.exe
echo   - dist_win\win-unpacked\Expled.exe
echo ==================================================
start "" "%~dp0dist_win"
pause
