# Black Desert Online Chat Translator

**English** | [Español](README.es.md)

A Windows tool that translates Black Desert Online chat both ways:

- **Read:** captures the chat area of the screen, recognizes the text with Windows OCR and shows the translation in a floating panel.
- **Write:** press a hotkey, type your message, and the tool translates it and sends it to the game chat.

> Unofficial project, not affiliated with Pearl Abyss. Please read [Risks](#risks) before using it.

> **Language note:** right now the tool translates chat **into Spanish** and your messages **from Spanish** (into English, Portuguese, French, German, Russian or Korean), and its interface is in Spanish. Other base languages are not supported yet.

## Demo

https://github.com/user-attachments/assets/5d94f859-60ab-469e-b85f-b1ee97d3a226

## Features

- Hotkeys only work while Black Desert has focus; they don't interfere outside the game.
- Auto-send to chat (Enter, paste, Enter), or manual mode that only copies the translation to the clipboard.
- Target languages when writing: English, Portuguese, French, German, Russian and Korean.
- Chat reading with several image filters for colored text (party blue, green, white, pink) over game backgrounds.
- Movable, resizable translation panel with a scroll bar and a history of the last 300 messages.
- Each message is translated only once (cache) to keep requests low.
- Works with Windows display scaling (125%, 150%…).
- Configurable hotkeys in `atajo.txt`.

## Requirements

- Windows 10 or 11.
- Windows PowerShell 5.1 (included with Windows) and .NET Framework 4.x.
- Windows text recognition (OCR) for your language. It's usually installed with the system language; if not, add it in **Settings → Time & language → Language**.
- Internet connection (translation uses Google Translate).
- Administrator rights, if the game runs as administrator.

## Installation

1. Download or clone the repository into a folder.
2. Double-click `Iniciar traductor.cmd` and accept the administrator prompt.
3. A startup message appears, along with an icon next to the Windows clock.

Nothing else needs to be installed.

## Usage

Play in **borderless window** mode so the panel and the text box appear on top of the game.

| Key | Action |
|---|---|
| `F11` | Open the text box, type your message and press Enter to translate and send |
| `F10` | Start or stop reading the chat |
| `Esc` | Cancel the text box |

- **First read:** when you press `F10` the screen dims; drag the mouse over the chat messages. The area is saved in `zona.txt`.
- **Panel:** drag it by the top bar and resize it from the bottom-right corner. Use the mouse wheel or the side bar to see older messages.
- **Send:** with the game chat closed, press `F11`. The message goes to whichever channel you have selected.

Tray icon menu (right-click): auto-send, test, read chat, choose chat area, clear history, reset panel position and exit.

## Configuration

`atajo.txt` has two lines: the first is the hotkey for writing and the second the one for reading.

```
F11
F10
```

It accepts combinations like `Shift+F9` or `Ctrl+Shift+T`. `Fn` can't be used because Windows never receives it, and `F12` is usually reserved by the system. Restart the translator after changing the file.

Files the program creates on its own:

| File | Contents |
|---|---|
| `zona.txt` | Screen area where the chat is |
| `panel.txt` | Panel position and size |
| `registro.txt` | Output of `Diagnostico.cmd` |

## Troubleshooting

- **Nothing happens when opening it:** check whether the icon is already next to the clock (also under the `^` arrow). If it is, close it from the icon and open it again.
- **A hotkey doesn't respond:** hover over the icon with the game open. If it says "ocupado" (busy), another program uses that key; change it in `atajo.txt`.
- **The panel says no text is read:** make the chat font bigger, raise its background opacity and choose the area again.
- **Other errors:** close the translator and open `Diagnostico.cmd`. The window shows the error and saves it to `registro.txt`.

## How it works

1. A timer checks every 200 ms which window has focus and registers the global hotkeys only while it's Black Desert.
2. **Write:** the text is sent to Google Translate; the translation is copied to the clipboard and, in auto mode, Enter, `Ctrl+V` and Enter are simulated in the game. If the game loses focus, sending is cancelled.
3. **Read:** every 2.5 s the chat area is captured, five color filters are applied, Windows OCR runs on each version and the best result for each line is kept. New messages are compared with the history to avoid repeats, then translated.

The chat image is processed on your PC; only the text is sent to Google.

## Tools and technologies

**In the program**

- **PowerShell 5.1**: startup, loading components and the bridge to OCR.
- **C# compiled on the fly** with `Add-Type`: all the main logic.
- **Windows Forms** (`System.Windows.Forms`, `System.Drawing`): tray icon, text box, floating panel and area selector.
- **Win32 API** (`user32.dll`): `RegisterHotKey` for global hotkeys, `GetForegroundWindow` and `SetForegroundWindow` for focus, `keybd_event` to send keys to the chat, `SetThreadDpiAwarenessContext` for display scaling and `GetCursorInfo` to know whether the cursor is visible.
- **Windows.Media.Ocr** (WinRT): text recognition built into Windows.
- **Google Translate**: unofficial public endpoint `translate.googleapis.com` (no API key).
- **JavaScriptSerializer** (`System.Web.Extensions`): parsing the translation's JSON response.

**During development**

- **Claude** (Anthropic) as an assistant to write and debug the code.
- **Mono (`mcs`)** to check that the C# code compiles.
- **PowerShell 7** to validate the script syntax.
- **Tesseract OCR** and **OpenCV** to test the image filters on real chat screenshots.
- **Xvfb** to render and review the panel without a display.

## Risks

- Auto-send simulates key presses in the game. Pearl Abyss has banned accounts for third-party software, and there's no official confirmation that this is allowed. **Use it at your own risk.** Manual mode (uncheck "Enviar automáticamente") sends no keys to the game.
- The program doesn't read or modify the game's memory or files, and doesn't intercept its network traffic.
- Chat text and your messages go through Google Translate. The endpoint is unofficial and may fail or rate-limit requests.
- OCR can make mistakes with small fonts, busy backgrounds or scripts you don't have installed (for example Korean or Russian).

## Project files

| File | Description |
|---|---|
| `traductor.ps1` | Main program |
| `Iniciar traductor.cmd` | Starts it as administrator in the background |
| `Diagnostico.cmd` | Starts it showing errors and saves them to `registro.txt` |
| `atajo.txt` | Configurable hotkeys |
