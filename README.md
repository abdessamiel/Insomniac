# Insomniac

A menu bar app that keeps your MacBook awake **with the lid closed** while AI coding agents are working.

It detects Claude Code, Codex, Gemini CLI, Cursor Agent, Copilot CLI, Aider, OpenCode, Amp, Qwen Code, Goose, Crush, Droid and Kimi CLI. For each one it shows the project folder and whether it's **working** or **idle**.

## Install

```sh
./build.sh --install     # builds, copies to /Applications, launches
```

Then click the menu bar icon:
1. **Set Up** (asks for your password once)
2. Turn on **Launch at login**

## Modes

| Mode | Behaviour |
|---|---|
| Auto *(default)* | Awake while any agent is **working**, plus a grace period (default 10 min), then normal sleep. Turn on "Count idle sessions as active" to also stay awake for open but idle sessions. |
| Always | Awake until you switch it off. |
| Off | Normal sleep. |

**Battery safety** (default 20%): when on battery at or below this level, Insomniac lets the Mac sleep.

Menu bar icon: ☀️ awake (plus the number of working agents) · 🌙 waiting for agents · zzz off

## How it works

- `caffeinate` and power assertions **can't** stop sleep when the lid closes. Only `pmset -a disablesleep 1` can, and it needs root.
- The helper is the sudoers file `/etc/sudoers.d/insomniac`. It allows only `pmset -a disablesleep 0` and `pmset -a disablesleep 1` without a password. Nothing else.
- When Insomniac allows sleep again while the lid is shut (and no external display is attached), it runs `pmset sleepnow` so the Mac actually goes to sleep.
- Quitting restores normal sleep. `disablesleep` survives reboots, so keep **Launch at login** on: at startup the app resets the setting unless agents are running.

`Insomniac.app/Contents/MacOS/Insomniac --status` prints what the app sees.

## How "working" is detected

An agent counts as working if, in the last 90 seconds, any of these happened:
- it was running a tool (a shell it started is still alive),
- its process tree used more than 3% CPU,
- it was streaming data from its model API (seen with `nettop`).

Agents waiting on a long model response can look idle for a while, so the grace period covers those gaps.

## Caveats

- **Never put it in a bag while it's awake.** With the lid closed it can run hot. Leave it on a hard surface, ideally plugged in.

## Uninstall

Panel → ⋯ → **Remove Sleep Helper…**, quit, then delete `/Applications/Insomniac.app`.

The icon is drawn by `scripts/make-icon.swift`. Run `./scripts/make-icon.sh` to regenerate it.
