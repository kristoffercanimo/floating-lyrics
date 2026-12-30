<p align="center">
  <img src="mac/Resources/AppIcon.png" width="128" alt="Floating Lyrics icon">
</p>

<h1 align="center">Floating Lyrics</h1>

<p align="center">Synced lyrics floating on top of everything on your Mac or Windows PC, for whatever's playing in Spotify or Apple Music.</p>

<!-- TBC: add screenshots to docs/ and uncomment
<p align="center">
  <img src="docs/three-lines.png" width="420" alt="Three Lines style">
  <img src="docs/karaoke.png" width="420" alt="Karaoke style">
</p>
-->

## Features

- **Two styles.** *Three Lines* shows the previous, current and next line. *Karaoke* shows one line that fills in as it's sung.
- **Floats over everything**, including full-screen apps and games (on Windows, set the game to Borderless). Clicks pass straight through.
- **Spotify and Apple Music.** Follows whichever one is playing.
- **Make it yours.** Any installed font and weight, text size, colour (or the album cover's colour), shadow strength and window width, with a live preview.
- **Place it anywhere.** Top, centre or bottom of the screen, or unlock it and drag.
- **Song card (Mac).** When the song changes, a small card with the cover, title and artist pops in at the top centre, then fades over to the bottom left corner and stays there. It uses Liquid Glass on macOS 26 and later, and follows light and dark mode. Turn it off in Settings › General.
- **Fix timing.** Nudge a song's lyrics earlier or later; it's remembered per song.
- **Auto-hide** when music is paused, a song has no lyrics, or an app is full screen.
- **Global shortcut** (⌥⌘L on Mac, Ctrl+Alt+L on Windows) to show or hide from any app.
- Lyrics are saved after the first lookup, so replays work offline.

## Requirements

- **Mac:** macOS 13 Ventura or later (Apple silicon or Intel)
- **Windows:** Windows 10 (1809 or later) or Windows 11, 64-bit
- The Spotify desktop app or Apple Music. The Spotify web player isn't supported.

## Install

Download `Floating-Lyrics-<version>.zip` from [Releases](../../releases) and unzip it. Inside are a **Mac** folder and a **Windows** folder.

### Mac

1. Move **Floating Lyrics.app** to your Applications folder and open it.
3. macOS blocks it the first time, because the app isn't notarised by Apple (that needs a paid developer account). Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**, then confirm.

   Or, in Terminal:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/Floating Lyrics.app"
   ```

4. When macOS asks to let Floating Lyrics control Spotify or Music, click **OK**.

### Windows

1. Put **FloatingLyrics.exe** anywhere you like and double-click it. It's one self-contained file; nothing else to install.
2. Windows may say *Windows protected your PC*, because the app isn't signed with a paid certificate. Click **More info**, then **Run anyway**.
3. The icon sits near the clock (click the **^** arrow if it's hidden). Right-click it for every option, including **Start with Windows**.
4. **Games:** the lyrics float over games in **Borderless** or Windowed mode. Nothing can draw over exclusive Fullscreen, so in League of Legends pick **Settings › Video › Window Mode › Borderless**. The app only places a window on top and never touches the game, so it's fine with anti-cheat.

### Build from source

```bash
git clone https://github.com/kristoffercanimo/floating-lyrics.git && cd floating-lyrics
```

**Mac** needs Apple's free Command Line Tools (`xcode-select --install`); full Xcode isn't required.

```bash
./mac/build.sh && open "mac/Floating Lyrics.app"
```

**Windows** needs the [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0). It builds on Windows, macOS or Linux.

```bash
dotnet publish windows -c Release -o dist/win
```

`./release.sh` builds both and makes the release zip.

## Using it

On Windows, the same options are in the tray icon's right-click menu, plus **Start with Windows**. Left-click the icon to show or hide the lyrics.

On Mac, everything lives under the speech-bubble icon in the menu bar:

| Menu item | What it does | Key (menu open) |
|---|---|---|
| Show Lyrics | Show or hide the lyrics | ⌘L, or ⌥⌘L from anywhere |
| Unlock to Move / Lock in Place | Drag the lyrics, then make them click-through again | ⌘M |
| Style | Three Lines or Karaoke | ⌘T / ⌘K |
| Position | Top Centre, Dead Centre, Bottom Centre | ⌘1 / ⌘2 / ⌘3 |
| Show Lyrics Earlier / Later | Nudge this song by 0.25s | ⌘[ / ⌘] |
| Settings… | Appearance, Karaoke, Timing, General | ⌘, |

**Karaoke timing.** Most lyrics only mark when each line starts, so the fill speed is estimated. If it trails or races the singer, adjust **Settings › Karaoke › Highlight pace**. Songs whose lyrics include word-by-word timing follow the singer exactly.

## How it works

- **What's playing (Windows).** Reads the track and position from Windows' media sessions, the same source as the volume flyout. Only Spotify and Apple Music are followed.
- **What's playing (Mac).** Reads the track and playback position from Spotify or Music through AppleScript, which is why macOS asks for Automation permission. It only reads; it never controls playback, and it never launches either app.
- **Lyrics.** Looked up on [LRCLIB](https://lrclib.net), a free, open lyrics database. Saved copies live in `~/Library/Caches/FloatingLyrics` on Mac and `%LOCALAPPDATA%\FloatingLyrics` on Windows.

## Privacy

- To find lyrics, the song's title, artist, album and length are sent to lrclib.net.
- For the song card and album colours (Mac), the cover image is downloaded from Spotify's image server (Apple Music covers are read locally). On Windows the cover is read locally.
- Nothing else leaves your computer. No accounts, analytics or tracking.

## Troubleshooting

- **Lyrics hidden behind a game (Windows):** switch the game to Borderless.
- **"Permission needed" or no lyrics (Mac):** check **System Settings › Privacy & Security › Automation** and turn on Spotify and Music under Floating Lyrics.
- **"No lyrics found":** LRCLIB doesn't have that song yet. You can [add lyrics to LRCLIB](https://lrclib.net) for everyone.
- **Lyrics slightly early or late:** use Show Lyrics Earlier / Later from the menu.

## Credits

- Lyrics from [LRCLIB](https://lrclib.net). Please support the project if you find it useful.
- Not affiliated with, or endorsed by, Spotify or Apple. Spotify and Apple Music are trademarks of their owners.

## Licence

[MIT](LICENSE). Lyrics shown by the app belong to their respective rights holders and aren't covered by this licence.
