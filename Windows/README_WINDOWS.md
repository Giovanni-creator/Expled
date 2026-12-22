# Expled para Windows (React + Three.js + Electron)

Esta carpeta contiene la versión completa de **Expled** para **Windows**, con la misma experiencia que la versión de macOS:
- Paleta oscura mate sin neón.
- Navegación 3D en profundidad (eje Z) con 4 columnas centradas automáticamente.
- **Mapa 3D cenital (desde arriba)** con cursor de mano para arrastrar, salto directo entre ramas y retorno automático a vista frontal al hacer clic en cualquier carpeta.
- Botones de zoom `+` / `−` y *Centrar* en la barra flotante 3D.
- Árbol vertical lateral con detección automática de unidades de Windows (`C:\`, `D:\`, etc.).
- Operaciones de archivos nativas (Papelera de reciclaje de Windows, Explorador de Windows, crear, renombrar, copiar, cortar/mover, vista previa de imágenes/PDF y editor de texto/código con `Ctrl+S`).

## Requisitos en tu PC Windows
- **Node.js LTS** (https://nodejs.org) instalado en Windows.

## Cómo generar el `.exe` en Windows (1 clic)
1. Copia la carpeta `Windows` a tu PC Windows.
2. Haz doble clic en **`compilar_windows.bat`**.
3. Al finalizar, se abrirá automáticamente la carpeta `dist_win\` con:
   - **`Expled-0.1.0-portable.exe`** (ejecutable portable de un solo archivo, sin instalar).
   - **`Expled-0.1.0-nsis.exe`** (instalador tradicional de Windows).

## Cómo probarla en modo desarrollo
- Haz doble clic en **`ejecutar_dev.bat`**.
