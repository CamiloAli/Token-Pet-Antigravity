# Token Pet 🐾

Mascota interactiva flotante para tu escritorio de **Windows** integrada como plugin de **Antigravity**.

## Características

- **5 mascotas originales animadas**: Michi (Gato), Neo-Bot (Robot), Boo (Fantasmita), Capi (Capibara) y Axo (Ajolote).
- **Motor fluido a 60–144 FPS** con caminata animada, siesta (`Zzz`), física de lanzamiento y rebote por los bordes de tu pantalla.
- **Reacciones en vivo**:
  - Cara de susto y pataleo al lanzarla con el cursor.
  - Modo furia con fuego por detrás cuando se consumen tokens (`-X.XK`).
  - Confeti y fanfarria al hacer doble clic o cuando se recarga tu cuota al 100%.
- **Accesorios**: Lentes de sol, Corona dorada, Audífonos y Gorrito de fiesta.
- **Monitor de cuota de 5 horas**: porcentaje restante, cuenta regresiva de reseteo y tokens globales (con opción para ocultar por completo la interfaz).
- **Ícono en segundo plano (bandeja de Windows)**: configura todo desde un panel oscuro movible que recuerda dónde lo dejaste.
- **Cero dependencias**: funciona nativamente en Windows 10/11 (PowerShell + WPF).

## Instalación (Windows)

Clona este repositorio dentro de tu carpeta de plugins de Antigravity:

```powershell
git clone https://github.com/CamiloAli/token-pet.git "$env:USERPROFILE\.gemini\config\plugins\token-pet"
```

Luego abre cualquier chat en **Antigravity** y escribe:

```text
/token-pet
```

¡Listo! Antigravity detecta el plugin automáticamente y lo conecta a tu propia cuenta y cuota de tokens.
