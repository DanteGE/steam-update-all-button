# Steam Update All Button

**One click to start all pending Steam updates.**

Steam postpones updates for games you have not played recently and lists them under *Scheduled*,
sometimes for more than a week. Starting them means clicking each one (which interrupts the current
download) or dragging them into the queue one by one. This adds the missing button.

![The button next to the settings gear on Steam's Downloads page](docs/screenshot.png)

*Deutsche Anleitung: [README.de.md](README.de.md)*

## What it does

A button with Steam's download icon appears on the Downloads page, directly left of the settings
gear, with the same size and look. One click:

1. moves everything from **Scheduled** and **Not queued** to the end of the download queue, in
   Steam's own order. It works like drag & drop, so the **running download is not interrupted**;
2. resumes downloads if they are paused.

Hovering the button shows a Steam-style tooltip with the number of pending updates. The texts
follow Steam's language (German or English).

## Requirements

- Windows 10 or 11
- Steam desktop client

## Installation

1. Download the latest ZIP from [Releases](../../releases) and extract it.
2. Double-click **`Install.cmd`**. Windows may ask whether to run a file from the internet; confirm.
3. When asked, let the installer restart Steam once.

The button appears on the Downloads page a few seconds after Steam has started.

## Uninstall

**Settings › Apps › Installed apps › Steam Update All Button › Uninstall**, or double-click
`Uninstall.cmd`. This removes the button, the background helper, the startup entry, the
developer-interface flag and the program folder.

## How it works

Steam's user interface is a web page rendered by a built-in Chromium. Steam has a developer
interface for it, which it enables when the empty file `.cef-enable-remote-debugging` exists in the
Steam folder. It only listens on `127.0.0.1:8080`.

- `src/SteamUpdateAllButton.ps1` runs invisibly in the background (started with Windows). Every
  10 seconds it checks whether Steam is running and the button is loaded; if not, it loads
  `src/update-all-button.js` into Steam through that interface. CPU use is about 0.05 % of one core.
- `src/update-all-button.js` adds the button and calls the same internal function Steam uses for
  drag & drop (`SteamClient.Downloads.SetQueueIndex`).

No Steam files are modified apart from the empty flag file. Nothing is sent over the internet.

## Security and fair use

- **Local access:** while the developer interface is enabled, any program running on your PC can
  remote-control the Steam UI. It cannot be reached from other devices. Uninstalling disables it
  again (effective at the next Steam start).
- **Games / VAC:** only the Steam client UI is changed, no games and no game files, so this has
  nothing to do with VAC. Valve does not officially support UI modifications, though.
- Not affiliated with or endorsed by Valve. Use at your own risk.

## Troubleshooting

- **No button:** quit Steam completely (*Steam › Exit*) and start it again. Check
  `%LOCALAPPDATA%\SteamUpdateAllButton\helper.log`.
- **Button in a different spot:** after a Steam client update the button may fall back to the
  *Scheduled* header. It still works there. Please open an issue.
- **Port 8080 in use:** Steam's developer interface needs port 8080. Another program using that
  port prevents it from starting.

## Command line

```powershell
# Same as clicking the button
& "$env:LOCALAPPDATA\SteamUpdateAllButton\SteamUpdateAllButton.ps1" -RunNow
```

Other switches: `-Install`, `-Uninstall`, `-Once` (load the button once, for testing).

## License

[MIT](LICENSE)
