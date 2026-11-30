## What's new in 0.2.0

- **Upscale or Convert:** the settings window now starts with a *Task* choice. *Convert*
  changes the format only (GIF to WebM, a video to GIF...), at the same size and without
  AI. On the command line: `-m none`.
- **Pixel art restore** (`-m pixel-art-restore`): pixel art that was already enlarged, even
  by an uneven factor such as 3.5×, is brought back to its original pixels before scaling,
  so blurred edges and uneven pixel sizes don't carry over. Text and speech bubbles drawn
  at another size are restored on grids of their own. In animations, colours stay steady
  from frame to frame despite the palette noise of re-saved GIFs. Tested against pixel art
  enlarged by whole and uneven factors, saved as dithered GIF, JPEG, lossy WebP and video:
  clean enlargements come back exactly, and art at its own size is left alone.
- **Nearest** (`-m nearest`) is plain nearest-neighbour scaling again: exactly the input's
  pixels, at whole multiples.
- **1× and 8× models:** custom models run at the scale in their name, as in Upscayl. 1×
  models (clean-up without enlarging, e.g. against dust or grain) get a
  *1× (original size)* choice; with 8× models transparent areas become black.
- The notification when a file is saved shows it in its folder when clicked, or opens it.
- Animated WebP output keeps the exact length of the original.

## Download

| System | File |
|---|---|
| Windows 10/11 (64-bit) | `upscale-gif-*-windows-x64.zip`: extract it and run `Install.cmd` |
| Linux (x86-64) | `upscale-gif-*-linux-x86_64.tar.gz`: extract it and run `./install.sh` |

Everything is included: Upscayl's upscaler, its 19 AI models and ffmpeg. Four models
(UltraSharp, Remacri, UltraMix Balanced, UniScale Restore) are for non-commercial use only. You need a GPU with a
Vulkan driver. On Linux you also need glibc 2.35+ (Ubuntu 22.04, Debian 12, Fedora 36 or
newer) and zenity, which shows the settings and progress dialogs (most desktops have it).
The Windows version needs nothing extra.

Made for GIFs, short clips and images; for long videos, a dedicated video upscaler such as
[Video2X](https://github.com/k4yt3x/video2x) or
[REAL Video Enhancer](https://github.com/TNTwise/REAL-Video-Enhancer) is a better fit.

`upscale-gif-*-sources.tar.gz` holds the source code of the bundled GPL/AGPL programs.
