<p align="center">
  <img src="assets/logo.svg" alt="Token Pet Logo" width="92" />
</p>

<h1 align="center">Token Pet 🐾</h1>

<p align="center">
  <strong>Mascota interactiva flotante para Windows (plugin de Antigravity)</strong><br />
  5 personajes animados, sonidos sintetizados, física de rebote, accesorios y monitor de cuota de 5 horas en tiempo real.
</p>

<p align="center">
  <img src="assets/banner.jpg" alt="Token Pet — 5 mascotas animadas y monitor de cuota de 5h" width="100%" />
</p>

---

## ✨ Características

- **5 mascotas originales en vector HD**: **Michi** (Gato), **Neo-Bot** (Robot), **Boo** (Fantasmita), **Capi** (Capibara) y **Axo** (Ajolote) con degradados, brillos y expresiones vivas.
- **Motor nativo fluido (60–144 FPS)**: caminata con patitas animadas, siesta automática (`Zzz`) al estar inactivo, y física de lanzamiento con rebote por los 4 bordes de tu pantalla.
- **Reacciones en tiempo real**:
  - 🔥 **Modo furia con fuego**: al consumirse tokens, frunce el ceño con llamas animadas por detrás y muestra la píldora roja brillante `🐾 -X.XK`.
  - 😱 **Modo susto al lanzarlo**: abre los ojos de par en par, patalea en el aire y grita `"¡AAAAAH!"`.
  - 🎉 **Confeti y fanfarria**: al hacer doble clic o cuando tu cuota de 5 horas se recarga al 100%.
- **Accesorios combinables**: Lentes de sol, Corona dorada, Audífonos y Gorrito de fiesta.
- **Barra de cuota *glassmorphism* separable**: porcentaje restante, cuenta regresiva de reseteo y desglose detallado (`Input`, `Output`, `Cache`, `Chat actual`, `Turnos` y `Modelo`). Puedes **separarla** en su propia ventana arrastrable u **ocultarla por completo**.
- **Menú colorido + bandeja de Windows**: panel oscuro movible con emojis, **slider de tamaño (`55%–220%`)** y switches modernos accesible desde el ícono de gatito junto al reloj.
- **Cero dependencias**: funciona nativamente en Windows 10/11 (PowerShell + WPF).

<p align="center">
  <img src="assets/features.jpg" alt="Reacciones de Token Pet: modo furia con fuego, susto al lanzarlo y panel de configuración" width="100%" />
</p>

---

## 🚀 Instalación (Windows)

### Opción 1: Pídeselo directo a Antigravity (1 clic)

Copia y pega este prompt en cualquier chat de **Antigravity**:

```text
Instala el plugin Token Pet desde https://github.com/CamiloAli/token-pet en mi carpeta de plugins de Antigravity ("%USERPROFILE%\.gemini\config\plugins\token-pet") y ábrelo automáticamente.
```

### Opción 2: Instalación manual con Git

Clona este repositorio dentro de tu carpeta de plugins de **Antigravity**:

```powershell
git clone https://github.com/CamiloAli/token-pet.git "$env:USERPROFILE\.gemini\config\plugins\token-pet"
```

Luego abre cualquier chat en **Antigravity** y escribe:

```text
/token-pet
```

¡Listo! Antigravity detecta el plugin automáticamente y lo conecta a tu propia cuenta y cuota de tokens.

---

## 🎮 Controles rápidos

| Acción | Control |
| :--- | :--- |
| **Mover libremente** | Arrastrar con clic izquierdo |
| **Lanzar y rebotar** | Arrastrar y soltar con impulso |
| **Acariciar / sonido** | Clic izquierdo rápido |
| **Confeti de fiesta** | Doble clic sobre la mascota |
| **Cambiar tamaño** | Rueda del ratón encima |
| **Panel de configuración** | Clic en el ícono de gatito en la bandeja de Windows (o clic derecho en la mascota) |
| **Mostrar / ocultar Usados y Faltan** | Clic en la tarjetita de cuota |
