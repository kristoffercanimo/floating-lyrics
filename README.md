<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="Floating Lyrics icon">
</p>

<h1 align="center">Floating Lyrics</h1>

<p align="center">Synced lyrics floating on top of everything on your Mac, for whatever's playing in Spotify or Apple Music.</p>

<!-- TBC: add screenshots to docs/ and uncomment
<p align="center">
  <img src="docs/three-lines.png" width="420" alt="Three Lines style">
  <img src="docs/karaoke.png" width="420" alt="Karaoke style">
</p>
-->

## Features

- **Two styles.** *Three Lines* shows the previous, current and next line. *Karaoke* shows one line that fills in as it's sung.
- **Floats over everything**, including full-screen apps, on every Space. Clicks pass straight through.
- **Spotify and Apple Music.** Follows whichever one is playing.
- **Make it yours.** Any installed font and weight, text size, colour (or the album cover's colour), shadow strength and window width, with a live preview.
- **Place it anywhere.** Top, centre or bottom of the screen, or unlock it and drag.
- **Fix timing.** Nudge a song's lyrics earlier or later; it's remembered per song.
- **Auto-hide** when music is paused, a song has no lyrics, or an app is full screen.
- **Global shortcut** (⌥⌘L by default) to show or hide from any app.
- Lyrics are saved after the first lookup, so replays work offline.

## Requirements

- macOS 13 Ventura or later (Apple silicon or Intel)
- The Spotify desktop app or Apple Music. The Spotify web player isn't supported.

## Install

### Download

1. Download `Floating-Lyrics-<version>.zip` from [Releases](../../releases) and unzip it.
2. Move **Floating Lyrics.app** to your Applications folder and open it.
3. macOS blocks it the first time, because the app isn't notarised by Apple (that needs a paid developer account). Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**, then confirm.

   Or, in Terminal:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/Floating Lyrics.app"
   ```

4. When macOS asks to let Floating Lyrics control Spotify or Music, click **OK**.

### Build from source

You need Apple's free Command Line Tools (`xcode-select --install`); full Xcode isn't required.

```bash
git clone https://github.com/kristoffercanimo/floating-lyrics.git && cd floating-lyrics
./build.sh
open "Floating Lyrics.app"
```

## Using it

Everything lives under the speech-bubble icon in the menu bar:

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

- **What's playing.** Reads the track and playback position from Spotify or Music through AppleScript, which is why macOS asks for Automation permission. It only reads; it never controls playback, and it never launches either app.
- **Lyrics.** Looked up on [LRCLIB](https://lrclib.net), a free, open lyrics database. Saved copies live in `~/Library/Caches/FloatingLyrics`.

## Privacy

- To find lyrics, the song's title, artist, album and length are sent to lrclib.net.
- With album colours on, the cover image is downloaded from Spotify's image server (Apple Music covers are read locally).
- Nothing else leaves your Mac. No accounts, analytics or tracking.

## Troubleshooting

- **"Permission needed" or no lyrics:** check **System Settings › Privacy & Security › Automation** and turn on Spotify and Music under Floating Lyrics.
- **"No lyrics found":** LRCLIB doesn't have that song yet. You can [add lyrics to LRCLIB](https://lrclib.net) for everyone.
- **Lyrics slightly early or late:** use Show Lyrics Earlier / Later from the menu.

## Credits

- Lyrics from [LRCLIB](https://lrclib.net). Please support the project if you find it useful.
- Not affiliated with, or endorsed by, Spotify or Apple. Spotify and Apple Music are trademarks of their owners.

## Licence

[MIT](LICENSE). Lyrics shown by the app belong to their respective rights holders and aren't covered by this licence.
