---
name: token-pet
description: >-
  Lanza, configura y controla Token Pet, la mascota interactiva flotante en el
  escritorio de Windows con 5 personajes animados (gato, robot, fantasma,
  capibara, ajolote), sonidos sintetizados, tamaño ajustable y monitor "View
  Usage" de tokens en tiempo real. Úsala cuando el usuario pida abrir, cambiar,
  redimensionar, silenciar o cerrar su mascota de escritorio.
---

# Token Pet

Controla la mascota flotante de escritorio instalada en este plugin.

## Mascotas y accesorios disponibles

- **Mascotas**: `gato` (Michi), `robot` (Neo-Bot), `fantasma` (Boo), `capibara` (Capi), `ajolote` (Axo)
- **Accesorios**: `ninguno`, `lentes`, `corona`, `audifonos`, `gorrito`

## Cómo controlar la mascota (Windows PowerShell)

Ejecuta el script lanzador del plugin (se lanza como proceso independiente de Windows sin dejar tareas abiertas en el chat):

```powershell
# Abrir la mascota de forma independiente
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\token-pet\app\launch-pet.ps1"

# Cambiar mascota, accesorio y tamaño en vivo
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\token-pet\app\launch-pet.ps1" -Pet capibara -Accessory lentes -Scale 1.35

# Activar/desactivar paseo autónomo o física de rebote
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\token-pet\app\launch-pet.ps1" -Walk on -Physics on

# Lanzar confeti de celebración
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\token-pet\app\launch-pet.ps1" -Celebrate

# Activar o silenciar sonidos
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\token-pet\app\launch-pet.ps1" -Sound off

# Mostrar u ocultar la tarjeta expandida "View Usage", u ocultar toda la interfaz (solo mascota)
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\token-pet\app\launch-pet.ps1" -ShowUsage on
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\token-pet\app\launch-pet.ps1" -HideHud on

# Ver estado actual
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\token-pet\app\launch-pet.ps1" -Status

# Cerrar la mascota
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\token-pet\app\launch-pet.ps1" -Stop
```

## Referencia de tamaños recomendados

- Pequeña: `-Scale 0.70`
- Normal: `-Scale 1.0`
- Grande: `-Scale 1.35`
- Gigante: `-Scale 1.75`
