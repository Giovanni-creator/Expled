# Expled — Navegador de Archivos 3D en Profundidad para macOS

**Expled** es una aplicación local y nativa para macOS construida con **SwiftUI + SceneKit + AppKit + PDFKit + QuickLookThumbnailing**. Permite navegar por los archivos y subcarpetas de tu Mac como **capas sucesivas en profundidad (eje Z)**, con vista previa integrada, editor de texto/código y operaciones completas de archivos.

## Cómo abrir Expled

Una vez compilado, puedes abrir la aplicación directamente haciendo doble clic en:
- `build/Expled.app`

O desde Terminal:
```bash
open build/Expled.app
```

Para recompilar tras hacer cambios:
```bash
bash scripts/build_app.sh
```

## Controles de navegación 3D

- **Clic en tarjeta:** selecciona el archivo o carpeta y muestra su vista previa / editor en el inspector derecho.
- **Doble clic en carpeta (o tecla `Enter`):** avanza la cámara en profundidad (`-Z`) hacia esa subcarpeta.
- **Doble clic en archivo (o tecla `Enter`):** lo abre con su aplicación predeterminada de macOS.
- **Tecla `⌫` (Retroceso) o `Esc`:** retrocede una capa en profundidad (`+Z`).
- **Flechas (`↑ ↓ ← →`):** mueve la selección por la cuadrícula 3D.
- **Scroll / Trackpad:** desplaza la vista por carpetas con muchos elementos.
- **`⌥ Option` + Scroll:** acerca o aleja la cámara en el eje Z.
- **`⇧ Shift` + Arrastrar:** inclina el ángulo de la cámara 3D para observar las capas en perspectiva.
- **Clic derecho:** menú contextual sobre cualquier archivo/carpeta o sobre el espacio vacío.
- **`⌘0`:** centrar la cámara 3D.

## Acceso completo a todo tu Mac

Por seguridad de macOS, las carpetas protegidas (`Escritorio`, `Documentos`, `Descargas`, etc.) requieren autorización del usuario:
1. Abre **Ajustes del Sistema → Privacidad y seguridad → Acceso total al disco** (o haz clic en el botón que aparece automáticamente en Expled si una carpeta está restringida).
2. Haz clic en **`+`** y selecciona `build/Expled.app` (o cópiala primero a `/Applications/Expled.app` y agrégala desde ahí).
3. Reinicia Expled.

> Nota: Las rutas del sistema protegidas por SIP (como `/System`) son de solo lectura por diseño de macOS.
