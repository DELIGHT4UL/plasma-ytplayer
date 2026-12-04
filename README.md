# YouTube Audio Player for KDE Plasma 6

## Requirements

- KDE Plasma 6 (`qt6-declarative`, `kirigami`)
- `python` (3.10+)
- `yt-dlp` & `deno` (for YouTube JS challenges)
- `mpv`

## Installation

### 1. Install Dependencies

**Arch Linux:**
```bash
sudo pacman -S --needed python yt-dlp deno mpv
```

**Fedora:**
```bash
sudo dnf install python3 yt-dlp mpv
```

**Ubuntu / Debian:**
```bash
sudo apt install python3 mpv
pip install -U yt-dlp
```

> **Note:** Make sure you are logged into YouTube in your selected browser (`firefox` by default), as `yt-dlp` uses browser cookies to bypass age/bot restrictions. You can change the browser in the widget settings.

### 2. Install the Widget

Clone the repository and install the applet using `kpackagetool6`:

```bash
git clone [https://github.com/DELIGHT4UL/plasma-ytplayer.git](https://github.com/DELIGHT4UL/plasma-ytplayer.git)
cd plasma-ytplayer
kpackagetool6 --type Plasma/Applet --install .
```
