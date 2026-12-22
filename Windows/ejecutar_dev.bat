@echo off
setlocal
cd /d "%~dp0"

where node >nul 2>nul
if errorlevel 1 (
    echo [ERROR] No se encontro Node.js. Descargalo desde https://nodejs.org
    pause
    exit /b 1
)

if not exist "node_modules" (
    echo Instalando dependencias por primera vez...
    call npm install
)

echo Iniciando Expled en modo desarrollo...
call npm run dev
pause
