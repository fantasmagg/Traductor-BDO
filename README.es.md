# Traductor de chat para Black Desert Online

[English](README.md) | **Español**

Programa para Windows que traduce el chat de Black Desert Online en los dos sentidos:

- **Leer:** captura la zona del chat, reconoce el texto con el OCR de Windows y muestra la traducción al español en un panel flotante.
- **Escribir:** abres un cuadro con una tecla, escribes en español, y el programa traduce el mensaje y lo envía al chat del juego.

> Proyecto no oficial, sin relación con Pearl Abyss. Lee la sección [Riesgos](#riesgos) antes de usarlo.

## Demostración

https://github.com/user-attachments/assets/5d94f859-60ab-469e-b85f-b1ee97d3a226

## Funciones

- Teclas activas solo cuando Black Desert tiene el foco; fuera del juego no interfieren.
- Envío automático al chat (Enter, pegar, Enter) o modo manual que solo copia la traducción al portapapeles.
- Idiomas de destino al escribir: inglés, portugués, francés, alemán, ruso y coreano.
- Lectura del chat con varios filtros de imagen para texto de colores (azul de grupo, verde, blanco, rosa) sobre fondos del juego.
- Panel de traducción movible y redimensionable, con barra de desplazamiento e historial de los últimos 300 mensajes.
- Cada mensaje se traduce una sola vez (caché) para hacer menos consultas.
- Funciona con escalado de pantalla de Windows (125 %, 150 %…).
- Teclas configurables en `atajo.txt`.

## Requisitos

- Windows 10 o 11.
- Windows PowerShell 5.1 (viene con Windows) y .NET Framework 4.x.
- El reconocimiento de texto (OCR) de Windows para tu idioma. Normalmente ya está instalado con el idioma del sistema; si no, se añade en **Configuración → Hora e idioma → Idioma**.
- Conexión a internet (la traducción usa Google Translate).
- Permisos de administrador, si el juego se ejecuta como administrador.

## Instalación

1. Descarga o clona el repositorio en una carpeta.
2. Haz doble clic en `Iniciar traductor.cmd` y acepta el permiso de administrador.
3. Aparece un aviso de inicio y un icono junto al reloj de Windows.

No hace falta instalar nada más.

## Uso

Juega en **ventana sin bordes** para que el panel y el cuadro de texto se vean encima del juego.

| Tecla | Acción |
|---|---|
| `F11` | Abrir el cuadro, escribir en español y pulsar Enter para traducir y enviar |
| `F10` | Activar o parar la lectura del chat |
| `Esc` | Cancelar el cuadro de escritura |

- **Primera lectura:** al pulsar `F10` la pantalla se oscurece; arrastra el ratón sobre los mensajes del chat. La zona se guarda en `zona.txt`.
- **Panel:** arrástralo por la barra superior y cámbiale el tamaño por la esquina inferior derecha. Usa la rueda del ratón o la barra lateral para ver mensajes anteriores.
- **Enviar:** con el chat del juego cerrado, pulsa `F11`. El mensaje sale por el canal que tengas seleccionado.

Menú del icono (clic derecho): enviar automáticamente, probar, leer chat, elegir zona del chat, borrar historial, devolver el panel a su sitio y salir.

## Configuración

`atajo.txt` tiene dos líneas: la primera es la tecla para escribir y la segunda la de leer.

```
F11
F10
```

Acepta combinaciones como `Shift+F9` o `Ctrl+Shift+T`. `Fn` no se puede usar porque Windows no la recibe, y `F12` suele estar reservada por el sistema. Reinicia el traductor después de cambiar el archivo.

Archivos que el programa crea solo:

| Archivo | Contenido |
|---|---|
| `zona.txt` | Zona de la pantalla donde está el chat |
| `panel.txt` | Posición y tamaño del panel |
| `registro.txt` | Salida de `Diagnostico.cmd` |

## Solución de problemas

- **No pasa nada al abrirlo:** mira si el icono ya está junto al reloj (también en la flecha `^`). Si lo está, ciérralo desde el icono y ábrelo otra vez.
- **Una tecla no responde:** pasa el cursor sobre el icono con el juego abierto. Si dice "ocupado", otro programa usa esa tecla; cámbiala en `atajo.txt`.
- **El panel dice que no se lee texto:** agranda la letra del chat, sube la opacidad de su fondo y vuelve a elegir la zona.
- **Otros errores:** cierra el traductor y abre `Diagnostico.cmd`. La ventana muestra el error y lo guarda en `registro.txt`.

## Cómo funciona

1. Un temporizador comprueba cada 200 ms qué ventana tiene el foco y registra las teclas globales solo mientras es Black Desert.
2. **Escribir:** el texto se envía a Google Translate; la traducción se copia al portapapeles y, en modo automático, se simulan Enter, `Ctrl+V` y Enter en el juego. Si el juego pierde el foco, el envío se cancela.
3. **Leer:** cada 2,5 s se captura la zona del chat, se aplican cinco filtros de color, se ejecuta el OCR de Windows sobre cada versión y se combina el mejor resultado de cada renglón. Los mensajes nuevos se comparan con el historial para no repetirlos y se traducen al español.

La imagen del chat se procesa en tu PC; solo el texto se envía a Google.

## Herramientas y tecnologías

**En el programa**

- **PowerShell 5.1**: arranque, carga de componentes y puente con el OCR.
- **C# compilado al vuelo** con `Add-Type`: toda la lógica principal.
- **Windows Forms** (`System.Windows.Forms`, `System.Drawing`): icono de bandeja, cuadro de texto, panel flotante y selector de zona.
- **API Win32** (`user32.dll`): `RegisterHotKey` para las teclas globales, `GetForegroundWindow` y `SetForegroundWindow` para el foco, `keybd_event` para enviar las teclas al chat, `SetThreadDpiAwarenessContext` para el escalado de pantalla y `GetCursorInfo` para saber si el cursor está visible.
- **Windows.Media.Ocr** (WinRT): reconocimiento de texto incluido en Windows.
- **Google Translate**: endpoint público no oficial `translate.googleapis.com` (sin clave de API).
- **JavaScriptSerializer** (`System.Web.Extensions`): lectura de la respuesta JSON de la traducción.

**Durante el desarrollo**

- **Claude** (Anthropic) como asistente para escribir y depurar el código.
- **Mono (`mcs`)** para comprobar que el código C# compila.
- **PowerShell 7** para validar la sintaxis del script.
- **Tesseract OCR** y **OpenCV** para probar los filtros de imagen con capturas reales del chat.
- **Xvfb** para dibujar y revisar el panel sin pantalla.

## Riesgos

- El envío automático simula pulsaciones de teclado en el juego. Pearl Abyss ha sancionado cuentas por usar software de terceros y no hay confirmación oficial de que esto esté permitido. **Úsalo bajo tu responsabilidad.** El modo manual (desmarcar "Enviar automáticamente") no envía teclas al juego.
- El programa no lee ni modifica la memoria ni los archivos del juego, y no intercepta su tráfico de red.
- El texto del chat y tus mensajes pasan por Google Translate. El endpoint no es oficial y puede fallar o limitar las consultas.
- El OCR puede equivocarse con letras pequeñas, fondos cargados o alfabetos que no tengas instalados (por ejemplo coreano o ruso).

## Archivos del proyecto

| Archivo | Descripción |
|---|---|
| `traductor.ps1` | Programa principal |
| `Iniciar traductor.cmd` | Lo abre como administrador y en segundo plano |
| `Diagnostico.cmd` | Lo abre mostrando errores y los guarda en `registro.txt` |
| `atajo.txt` | Teclas configurables |
