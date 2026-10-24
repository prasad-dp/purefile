# How to Run Claude Code with Google Gemini API

This guide explains how to run **Claude Code** powered by **Google Gemini models** (via Google AI Studio) using the local LiteLLM proxy bridge.

---

## Architecture Overview

```
┌─────────────────┐       (Anthropic API)       ┌────────────────────────┐       (Gemini API)       ┌─────────────────────────┐
│   Claude Code   │ ──────────────────────────> │  Local LiteLLM Proxy   │ ───────────────────────> │  Google AI Studio       │
│  CLI (Terminal) │ <────────────────────────── │ (http://localhost:4000)│ <─────────────────────── │  Gemini 2.5 Pro / Flash │
└─────────────────┘      JSON / Streaming       └────────────────────────┘     API Key / HTTPS      └─────────────────────────┘
```

The local proxy translates Claude Code's Anthropic API requests into Google Gemini format in real-time.

---

## 1. One-Time Setup: Set Your Gemini API Key

If you haven't set your Google AI Studio API key yet, get a free key from [Google AI Studio](https://aistudio.google.com/app/apikey) and set it once in Windows:

### In PowerShell:
```powershell
[System.Environment]::SetEnvironmentVariable('GEMINI_API_KEY', 'your_actual_api_key_here', 'User')
```

### Or in Command Prompt:
```cmd
setx GEMINI_API_KEY "your_actual_api_key_here"
```

> **Note:** After running `setx` or setting environment variables, open a **new** terminal window so it picks up the variable.

---

## 2. Daily Usage (How to Run)

To use Claude Code with Gemini, you need **two terminal tabs**:

### Tab 1: Start the Proxy
Open any terminal and run:
```powershell
gemini-proxy
```
You should see:
```text
INFO: Application startup complete.
INFO: Uvicorn running on http://0.0.0.0:4000
```
> Keep this terminal open in the background while you are using Claude Code.

---

### Tab 2: Launch Claude Code
Open a second terminal in whichever project folder you want to work in (e.g., `d:\buff_app\purefile`), and run:
```powershell
claude-gemini
```

Claude Code will launch immediately and execute all requests through Google Gemini!

---

## 3. Passing Arguments & Commands

You can use all standard Claude Code commands and arguments with `claude-gemini`:

```powershell
# Ask a one-off question
claude-gemini "Explain the architecture of this repo"

# Check Claude Code setup & status
claude-gemini doctor

# Resume previous session
claude-gemini --resume
```

---

## 4. Configuration & Model Mappings

The LiteLLM configuration is located at:
`C:\Users\prasa\.litellm\config.yaml`

By default, requests are routed as follows:
| Claude Model Name | Routed Gemini Model |
| :--- | :--- |
| `claude-3-7-sonnet` | `gemini/gemini-2.5-pro` |
| `claude-3-5-sonnet` | `gemini/gemini-2.5-pro` |
| `claude-3-opus` | `gemini/gemini-2.5-pro` |
| `claude-3-5-haiku` | `gemini/gemini-2.5-flash` |
| `claude-3-haiku` | `gemini/gemini-2.5-flash` |

To switch models or add custom settings, edit `C:\Users\prasa\.litellm\config.yaml`.

---

## 5. Location of Launcher Scripts

The following commands are located in `C:\Users\prasa\.local\bin` (which is already in your Windows system `PATH`):
- `gemini-proxy.cmd` / `gemini-proxy.ps1`: Starts the proxy server with UTF-8 encoding enabled.
- `claude-gemini.cmd` / `claude-gemini.ps1`: Runs Claude Code directed at `http://localhost:4000`.

---

## 6. Troubleshooting

- **Proxy fails with `GEMINI_API_KEY is not set`**:
  Make sure you have set the key in Step 1. In your current terminal, you can also run:
  ```powershell
  $env:GEMINI_API_KEY = "your_actual_key"
  ```
- **Port 4000 is already in use**:
  To check what process is using port 4000:
  ```powershell
  Get-NetTCPConnection -LocalPort 4000
  ```
  If an old proxy instance is running, close its terminal window or terminate it.
