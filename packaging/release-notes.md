<!-- Every version's notes, newest first, then the Download section. The release workflow
     publishes only the tagged version's "What's new" section and the Download section. -->

## What's new in 0.4.2

- **Steady still areas for MP4 and WebM too:** the optional setting from 0.4.1 now also
  works for MP4 and WebM below quality 100, not just WebP. At high quality these copy the
  tiny differences AI upscaling redraws into still areas; with the setting on, an
  AI-upscaled anime clip at 95% came out as MP4 4× smaller with a fifth of the flicker, and
  as WebM slightly smaller with a quarter less flicker. It isn't offered for AVIF, which is
  about as steady without it. Off by default; on the command line: `-s on`.

## What's new in 0.4.1

- **Convert can shrink:** the *Convert* task now offers its own output size list: the
  original size, 75%, 50%, 33% and 25%, and sizes that fit 1080p, 720p, 480p and 360p, or a
  custom width, resized with the downsampler of your choice (*area* is softest and best for
  big reductions). On the command line: `-m none -w 640 -d area`.
- **Steady still areas** (optional, for animated WebP below quality 100): each WebP frame is
  compressed on its own, so in large smooth gradients the compression artifacts can shimmer
  from frame to frame. With this on, still areas are kept identical between frames, so
  their artifacts stay put: about 40% less flicker on a soft-shaded anime clip, for 3–5%
  larger files and a slower encode. Off by default. On the command line: `-s on`.

## What's new in 0.4.0

- **Denoise task:** next to *Upscale* and *Convert*, *Denoise* reduces grain and noise
  without changing the size, with a choice of denoiser and strength (light, medium or
  strong). *nlmeans* (the default) keeps edges sharp and leaves no trails on motion;
  *hqdn3d* is much faster and as good on still scenes. Transparency is kept. On the
  command line: `-m denoise`, or `-n nlmeans|hqdn3d` and/or `-n light|medium|strong`
  (like `-n hqdn3d:strong`).
- **Settings window shows only what matters:** fields the chosen task doesn't use are
  hidden (the model and size only for *Upscale*, the denoiser and strength only for
  *Denoise*). On Linux this needs PyGObject (python-gobject), which most GTK desktops have;
  without it the zenity window is used as before.
- **No more running out of memory:** long or large inputs are upscaled in batches that fit
  in the available RAM. Before, a long 1440p video could fill the memory and be killed.
- **Exact frame rate in MP4, WebM and AVIF:** a 48 fps input now reports exactly 48 fps (an
  extra copy of the last frame skewed it), and WebM no longer claims "90000 fps" in mpv and
  other players.
- **Better lossy animated WebP:** every frame is now stored whole. libwebp's animation
  encoder kept 8×8 blocks of the previous frame in smooth gradients, which looked blocky
  at any quality, and Qt viewers such as Gwenview showed transparent areas as opaque. Files
  are about a quarter larger. Lossless WebP is unchanged.
- **Windows:** *Convert* no longer uses the size chosen for *Upscale*.

## What's new in 0.3.0

- **Smaller GIFs:** AI upscaling redraws still areas slightly differently in every frame,
  which GIF compresses badly. Below quality 100, pixels that barely change (within 4 colour
  levels at the default 80%) now keep the previous frame's colour: AI-upscaled anime GIFs
  came out about a third of the size, looking the same. Below 80%, an ordered dither is used
  as well: game footage at 70% came out about half the size. Quality 100 is unchanged.
- **Model list grouped by use:** General, Photos, Compressed or noisy pictures, Anime,
  cartoons and digital art, Pixel art, and Other models, each under a heading.
- **Custom models under the right heading:** chosen by a word in the model's name, or by a
  `group:` line in a `<model>.txt` next to it (which can also set its description).
  `upscale-gif -c` shows where each one goes.
- **New photo model, 4xNomos2_otf_esrgan** (CC BY 4.0): for old or worn photos, reducing
  grain, blur and JPEG damage while keeping faces natural. Use it with *1× (original
  size)* to restore without enlarging.
- **Fewer, better models:** removed models that another one does as well or better:
  realesr-animevideov3-x2/-x3 (the x4 model with a shrink), 4xLSDIRplusC (4xLSDIRCompactC3
  looks alike and is 9× faster), 4x_NMKD-Superscale-SP and uniscale_restore. The download
  is about 130 MB smaller.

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

## What's new in 0.1.1

- **Temporary frames in RAM (Linux):** frames are kept in RAM (`/dev/shm`) when they fit in
  half the available memory, which spares the drive; otherwise they go to `~/.cache`. New
  option `-t auto|ram|disk`; `upscale-gif -c` shows the current limit, and errors suggest
  `-t disk` if memory runs out.
- **Long videos:** the docs and the warning shown for more than 500 frames now point to
  dedicated video upscalers (Video2X, REAL Video Enhancer), which suit long videos better.
- The docs make clear zenity is only needed for the Linux dialogs.

## Initial release

The first release of upscale-gif: upscales GIFs, animated WebP/AVIF/APNG, short videos and
images with Upscayl's AI models, keeping each frame's exact timing and transparency. Output
as GIF, animated WebP, MP4, WebM or AVIF (PNG, JPEG, WebP or AVIF for still images), from a
settings window or the command line, on Linux and Windows.

## Download

| System | File |
|---|---|
| Windows 10/11 (64-bit) | `upscale-gif-*-windows-x64.zip`: extract it and run `Install.cmd` |
| Linux (x86-64) | `upscale-gif-*-linux-x86_64.tar.gz`: extract it and run `./install.sh` |

Everything is included: Upscayl's upscaler, its 14 AI models and ffmpeg. Three models
(UltraSharp, Remacri, UltraMix Balanced) are for non-commercial use only. You need a GPU with a
Vulkan driver. On Linux you also need glibc 2.35+ (Ubuntu 22.04, Debian 12, Fedora 36 or
newer) and zenity, which shows the settings and progress dialogs (most desktops have it).
The Windows version needs nothing extra.

Made for GIFs, short clips and images; for long videos, a dedicated video upscaler such as
[Video2X](https://github.com/k4yt3x/video2x) or
[REAL Video Enhancer](https://github.com/TNTwise/REAL-Video-Enhancer) is a better fit.

`upscale-gif-*-sources.tar.gz` holds the source code of the bundled GPL/AGPL programs.
