# LocalFlow

App local y privada hecha a medida para **macOS (Apple Silicon)** con dictado rápido usando la tecla `Fn`, grabación automática de reuniones y resúmenes con 1 clic mediante Antigravity CLI (`agy`).

---

## Qué hace

1. **Panel de control (Hub)**
   * **Inicio:** métricas en vivo (palabras dictadas, velocidad en ppm, tiempo ahorrado, racha diaria) + **historial buscable de todas tus transcripciones** agrupado por *Hoy / Ayer / Últimos 7 días*, con app de destino, copiar con 1 clic y favoritos.
   * **Diccionario personal:** añade nombres propios, acrónimos o correcciones automáticas que se inyectan directamente en el contexto de Whisper.
   * **Snippets de voz:** mapea una frase corta (ej. *"mi calendario"*, *"firma correo"*) a un bloque completo de texto que se expande automáticamente al dictar.
   * **Estadísticas:** gráfico de actividad de los últimos 14 días y desglose de apps donde más dictas (100% en local).

2. **Dictado rápido con la tecla `Fn` (sin límite de palabras)**
   * **Mantén pulsada `Fn`** → aparece una píldora flotante abajo con barras de audio → hablas → **sueltas `Fn`** → transcribe en local (**Whisper Metal** o **Cohere Transcribe 2.0 / 2.0 Nano en MLX**) y pega automáticamente en el campo donde tienes el cursor.
   * **Doble toque a `Fn`** → modo manos libres (un toque para detener).
   * Protección de combinaciones: si pulsas `Fn + Delete` u otra tecla mientras mantienes `Fn`, cancela el dictado.
   * En **Ajustes → Motor IA** puedes alternar entre **Whisper `large-v3-turbo` (Metal)** (100+ idiomas incl. Catalán), **Cohere Transcribe 2.0 Nano (MLX, ~560 MB)** y **Cohere Transcribe 2.0 (MLX, ~2.57 GB)** con modo **Limpio (`clean`)** o **Literal (`verbatim`)**.
   * Puedes cambiar la tecla (`Fn`, `Option derecha`, `Command derecha`) y el idioma en **Ajustes**.

3. **Detección y grabación automática de reuniones**
   * Detecta automáticamente cuando entras en **Google Meet, Slack Huddle, Zoom, Microsoft Teams, FaceTime, Discord o Webex** (sin drivers virtuales de audio ni bots en la llamada).
   * Graba en doble pista (funciona también con AirPods): **tu micrófono (`Tú`)** + **audio del sistema vía `ScreenCaptureKit` (`Participantes`)**.
   * Fusiona ambas pistas cronológicamente y guarda cada reunión como archivo Markdown en `~/Documents/LocalFlow/Meetings/`.
   * También incluye botón manual para grabar cualquier reunión presencial o de otra app.

4. **Resumen con 1 clic usando Antigravity CLI (`agy`)**
   * Desde **Notas de Reuniones**, pulsa **✨ Resumir con Antigravity** (usa el modelo por defecto de `agy` o el que especifiques en Ajustes).
   * Genera un resumen estructurado (*Resumen ejecutivo, Puntos clave, Decisiones tomadas y Action items*) y lo guarda dentro del mismo `.md`.
   * También puedes resumir desde la terminal:
     ```bash
     ./scripts/summarize_meeting.sh ~/Documents/LocalFlow/Meetings/<nota>.md
     ```

---

## Instalación en un MacBook nuevo (para compañeros)

### Opción A: Instalador `.dmg` (sin terminal, sin Homebrew ni Xcode)
1. Genera el instalador (o descárgalo si ya te lo han pasado):
   ```bash
   ./scripts/build_dmg.sh
   ```
   Esto crea `build/LocalFlow.dmg`.
2. Abre **`LocalFlow.dmg`** y arrastra **`LocalFlow.app`** a la carpeta **`Applications`**.
3. Abre **LocalFlow** desde Aplicaciones. *(La primera vez, si macOS avisa de desarrollador no verificado, ve a **Ajustes del Sistema → Privacidad y seguridad** y pulsa **Abrir de todos modos**.)*
4. En la pantalla de Inicio de LocalFlow, pulsa **"Instalar Cohere Nano (1 clic)"** — la app descarga automáticamente el motor MLX y el modelo (~560 MB) sin necesitar Homebrew, Xcode, `git` ni `ffmpeg`.

### Opción B: Clonar y compilar desde código (1 comando)

#### Requisitos previos
* **macOS 14 o superior** (recomendado Mac con chip Apple Silicon M1/M2/M3/M4 para transcripción instantánea con MLX/Metal).
* **Homebrew** instalado ([brew.sh](https://brew.sh)).
* **Xcode Command Line Tools** (si no las tienes, ejecuta `xcode-select --install`).
* *(Opcional, solo para el botón de resumir con IA)*: **Antigravity CLI (`agy`)** instalado y autenticado (basta ejecutar `agy` una vez en la terminal para iniciar sesión). El dictado y la transcripción de reuniones funcionan 100% en local incluso sin `agy`.

#### Clonar e instalar
```bash
git clone https://github.com/jcondominas/localwhisper.git
cd localwhisper
./scripts/setup.sh
```

El script `setup.sh` hace todo automáticamente:
1. Instala `whisper-cpp` y `uv` vía Homebrew (si no los tienes).
2. En Macs **Apple Silicon (M1/M2/M3/M4)**, crea el entorno Python MLX (`mlx-audio` con Python 3.11) y pre-descarga **Cohere Transcribe 2.0 Nano (MLX, ~560 MB)**, que queda activo por defecto.
3. Descarga también el modelo **Whisper `large-v3-turbo` (~574 MB)** como respaldo automático (por ejemplo si dictas en Catalán u otros idiomas fuera de los 14 de Cohere).
4. Compila y empaqueta `LocalFlow.app`.
5. Copia `LocalFlow.app` a `/Applications/` y la abre en la barra de menú superior.

*(Si más adelante quieres el modelo grande **Cohere Transcribe 2.0** de 2.57 GB, solo selecciónalo en **Ajustes → Motor IA** y se descargará automáticamente.)*

---

### Paso 2: Activar permisos en macOS (solo la primera vez)

Haz clic en el **icono de onda de LocalFlow** en la barra superior de macOS:

1. **Micrófono:** pulsa **Activar** en el aviso naranja (o en *Ajustes → Permisos*) para dictar y grabar tu voz.
2. **Accesibilidad:** pulsa **Activar** → se abre *Ajustes del Sistema → Privacidad y seguridad → Accesibilidad* → enciende el interruptor de **LocalFlow** (si no aparece, pulsa **`+`** abajo a la izquierda y selecciona `/Applications/LocalFlow.app`). Necesario para detectar la tecla `Fn` y pegar el texto en el input activo.
3. **Grabación de pantalla y audio del sistema:** ve a *Ajustes → Permisos* de LocalFlow y pulsa **Activar**. Necesario para grabar también la voz de los demás participantes en Google Meet, Slack o Zoom.
4. **Tecla `Fn` (Globo) sin selector de emojis:** en *Ajustes → Dictado* pulsa **Abrir Teclado** (o ve a *Ajustes del Sistema → Teclado*) y cambia **"Al pulsar 🌐"** a **"No hacer nada"**.

### Paso 3 (opcional): Arrancar automáticamente al encender el Mac
Ve a *Ajustes del Sistema → General → Ítems de inicio y extensiones* → **Abrir al iniciar sesión** → pulsa **`+`** y añade `/Applications/LocalFlow.app`.

---

## Actualizar a una nueva versión

```bash
cd localwhisper
git pull
./scripts/setup.sh
```

> **Nota de macOS sobre permisos al recompilar:** Si vas a hacer cambios en el código y recompilar a menudo, ejecuta una sola vez `./scripts/create_signing_cert.sh` para crear un certificado local persistente (`LocalFlow Dev`). A partir de ahí `build_app.sh` firmará siempre con ese certificado y macOS **no volverá a pedirte permisos al recompilar**.
> Si compilas sin certificado (*ad-hoc*) y tras actualizar vuelve a pedir Accesibilidad aunque el interruptor salga en azul, ejecuta:
> ```bash
> tccutil reset Accessibility com.localflow.app && pkill LocalFlow && sleep 1 && open /Applications/LocalFlow.app
> ```

---

## Estructura del proyecto

* `Sources/LocalFlow/Core/HotkeyMonitor.swift` — Monitor global de tecla `Fn` (hold y doble toque).
* `Sources/LocalFlow/Core/WhisperServerManager.swift` — Gestión del servidor local `whisper-server` (Metal GPU) y filtrado de silencios/alucinaciones.
* `Sources/LocalFlow/Core/CohereServerManager.swift` — Gestión del servidor local **Cohere Transcribe 2.0 / Nano** vía `mlx-audio` (Apple Silicon MLX).
* `Sources/LocalFlow/Core/TranscriptionManager.swift` — Enrutador unificado entre Whisper y Cohere 2.0 (con respaldo automático a Whisper si se selecciona Catalán).
* `Sources/LocalFlow/Core/MeetingDetector.swift` — Detección automática de Google Meet, Slack Huddle, Zoom, Teams, FaceTime, Discord y Webex.
* `Sources/LocalFlow/Core/MeetingRecorder.swift` — Grabación en doble pista (`AVAudioRecorder` + `ScreenCaptureKit`) y fusión cronológica.
* `Sources/LocalFlow/Core/AntigravitySummarizer.swift` — Invocación headless de `agy --print` para resumir reuniones.
* `Sources/LocalFlow/UI/` — Barra de menú, píldora flotante HUD, ventana de Notas y Ajustes.
* `scripts/` — `setup.sh`, `download_model.sh`, `install_cohere_mlx.sh`, `cohere_mlx_server.py`, `build_app.sh`, `build_dmg.sh` y `summarize_meeting.sh`.

---

## Licencia

**[The Unlicense](LICENSE)** (dominio público): puedes hacer literalmente lo que quieras con este código (usarlo, copiarlo, modificarlo, romperlo, redistribuirlo). Está hecho con IA y se entrega *tal cual*, sin garantías ni responsabilidades de ningún tipo.
