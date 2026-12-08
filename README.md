# upscale-gif

Upscale animations and videos with AI, using [Upscayl](https://github.com/upscayl/upscayl)'s
upscaler and Real-ESRGAN models.
The output keeps every frame's original timing, its transparency and its audio.

- **Input:** GIF, animated WebP, APNG, animated AVIF, MP4, WebM, MKV, MOV, and most other
  video formats; also still images (PNG, JPEG, WebP, AVIF, BMP, TIFF)
- **Output:** GIF, animated WebP, MP4 (H.264), WebM (VP9) or AVIF (AV1); still images also as
  PNG or JPEG
- **Quality:** one 1–100% setting, mapped onto each format's own quality scale
- **Interface:** command-line options, or a small settings window for anything you leave
  out, so it also works from a desktop launcher or file manager
- **Platforms:** Linux (bash) and Windows (PowerShell)

> **Made for GIFs, short clips and images.** Every frame is saved as an image, upscaled, then
> put back together, which is ideal for keeping a GIF's exact timing and transparency but
> slow and space-hungry for long videos. For those, use a dedicated video upscaler such as
> [Video2X](https://github.com/k4yt3x/video2x) or
> [REAL Video Enhancer](https://github.com/TNTwise/REAL-Video-Enhancer) (both free, for
> Linux and Windows).

## How it works

1. Probes the input and works out each frame's exact duration (variable frame timing is
   supported).
2. Extracts every frame as a lossless RGBA PNG.
3. Upscales all frames with `upscayl-bin` on the GPU (Vulkan), at the model's own scale
   (4× for the built-in models). The pixel-art choices, converting and denoising skip this
   step; [denoising](#denoising-only-denoise) reduces grain and noise instead.
4. Downsamples to the size you chose (Lanczos by default; see [Downsamplers](#downsamplers)), then reassembles the frames with their
   original durations: the output has the same number of frames, the same length and the
   same frame rate as the input.
5. Encodes the result:

| Format | Codec      | Transparency           | Audio |
|--------|------------|------------------------|-------|
| gif    | GIF        | yes (1-bit)            | no    |
| webp   | WebP       | yes                    | no    |
| webm   | VP9        | yes                    | yes (Opus) |
| avif   | AV1        | yes                    | no    |
| mp4    | H.264      | no (becomes black)     | yes (AAC) |
| png    | PNG        | yes                    | still images only, lossless |
| jpg    | JPEG       | no (becomes white)     | still images only |

Animated WebP is a good GIF alternative: full colour instead of 256 colours, smooth
transparency, millisecond timing and much smaller files. All modern browsers show it, but
some older viewers and upload sites only animate GIFs.

When the input has a single frame (a photo, or a one-frame GIF), the settings window offers
PNG, JPEG, WebP, AVIF and GIF instead of the video formats, and WebP and AVIF are saved as
still images. Photos with an EXIF orientation are turned upright.

**Quality** (`-q`, default 80%) sets how much compression each format uses. 80% gives
the defaults below; 100% is the best the format offers. It is ignored for PNG, which is
always lossless.

| Format | 80% | 100% | Lower |
|---|---|---|---|
| mp4 | CRF 16 | CRF 7 | up to CRF 51 |
| webm | CRF 18 | CRF 7 | up to CRF 63 |
| avif | CRF 20 | CRF 9 | up to CRF 63 |
| jpg | q 7 | q 1 | up to q 31 |
| webp | quality 80 | lossless | quality = the percentage |
| gif | 256 colours, smooth dither, hold 4 | 256 colours, smooth dither, exact | ordered dither, hold up to 20, fewer colours |

GIF stores a pixel that hasn't changed since the previous frame almost for free, but AI
upscaling redraws still areas a little differently in every frame (and video has noise), so
little stays the same. Below 100%, a pixel within a few levels of the previous frame's keeps
that frame's colour (the *hold*: 4 levels at 80%, up to 20). AI-upscaled anime then often
comes out a third of the size. Below 80%, an ordered dither replaces the smooth (error
diffusion) one, which spreads every change into the still pixels around it: video often
comes out a fifth of the size, with a fine pattern and a little banding. Pixel art is
always exact.

Lossy animated WebP (below 100%) stores every frame whole. libwebp's animation encoder would
reuse 8×8 blocks of the previous frame wherever the colours differ only slightly, and in
smooth gradients those stale blocks show as blockiness at any quality; whole frames cost
about a quarter more space. Lossless WebP stores only what changed, exactly.

Because each frame is compressed on its own, still areas that AI upscaling redraws slightly
differently every frame get slightly different artifacts too, which can show as a shimmer in
large smooth gradients (most footage hides it). **Steady still areas** (`-s on`, off by
default) keeps pixels within 2 levels of the previous frame's colour, so still areas reach
the encoder identical and their artifacts stay put. On a soft-shaded anime clip it removed
about 40% of the flicker, for 3–5% more space and a slower encode (11.5 s of 1440p took 7
minutes instead of 4); on game footage it did no harm.

It works for MP4 and WebM too, which reuse the previous frame but at high quality copy those
tiny redraw differences faithfully. On a soft-shaded anime clip upscaled at 95%, MP4 with
it flickered a fifth as much and came out 4× smaller (at 80%, half as much flicker but 13%
larger), and WebM flickered a quarter less and came out a little smaller. AVIF is about as
steady without it (and came out twice as large with it), so it isn't offered there; GIF
always holds still pixels below 100%.

Temporary frames go to `~/.cache/upscale-gif.XXXXXX` (or `$XDG_CACHE_HOME`), not `/tmp`,
because they can take several GB. That folder is deleted when the script exits.

## Install

Download the package for your system from the
[Releases](../../releases) page. Everything is included: Upscayl's upscaler, AI models and
ffmpeg.

**Windows 10/11:** extract `upscale-gif-<version>-windows-x64.zip` and double-click
`Install.cmd`. No administrator rights needed. This adds "Upscale GIF" to the Start menu,
the desktop and the "Send to" menu. See [windows/README.txt](windows/README.txt).

**Linux (x86-64):**

```sh
tar xf upscale-gif-*-linux-x86_64.tar.gz
cd upscale-gif-*-linux-x86_64
./install.sh            # ./install.sh --uninstall removes it again
```

This installs to `~/.local/share/upscale-gif` (no root needed) and adds an application menu
entry, a desktop shortcut, "Open with" for animations and videos, a Dolphin right-click
action and the `upscale-gif` command.

You need a GPU with a Vulkan driver (see [GPU](#gpu)) for the AI models. On Linux you also need glibc 2.35+ (Ubuntu 22.04,
Debian 12, Fedora 36 or newer) and `zenity` for the settings and progress dialogs (`kdialog` is used for the file
picker when available). With python3 and its GTK bindings (PyGObject, on most desktops
already; `python3-gi` on Debian/Ubuntu, `python-gobject` on Arch), the settings window shows
only the choices the chosen task uses; without them it's a zenity form with all of them.

Run `upscale-gif -c` to see what was detected.

### Without the bundle

The script also works on its own (`make install PREFIX=~/.local`, or copy `upscale-gif`
onto your `PATH`). It then needs bash 4+, GNU coreutils, ffmpeg/ffprobe 7+ (8+ for
animated WebP input) with `gif`, `libx264`, `libvpx-vp9` and `libaom-av1`, and an
installed Upscayl (distro package, .deb/.rpm, Snap, Flatpak, or an extracted AppImage).
python3 is optional: it reads Upscayl's own settings (custom models folder, GPU ID), and with
PyGObject it shows the settings window that adapts to the task (see above).

## Building the release packages

```sh
make release VERSION=1.0.0      # or release-linux / release-windows
```

[packaging/build.sh](packaging/build.sh) downloads the pinned sources in
[packaging/sources.txt](packaging/sources.txt), builds a small static ffmpeg for Linux and,
with the llvm-mingw cross-compiler, for Windows, and writes three files to `dist/`: the
Linux and Windows packages, and the source code of the bundled GPL/AGPL programs. It needs
gcc, make, cmake, pkg-config, python3, curl, xz and bzip2; the first build takes a few
minutes.

Pushing a tag like `v1.0.0` runs the same build on GitHub Actions
([release.yml](.github/workflows/release.yml)) and creates a draft release with the three
files; publish it from the Releases page once you've checked it.

## Usage

```
upscale-gif [-m model] [-w width | -H height] [-f format] [-q quality] [-d downsampler] [-n strength] [-g gpu] [-o output] [input]
upscale-gif -c     # show detected Upscayl, models, GPUs and ffmpeg encoders
upscale-gif -h     # help
```

| Option      | Meaning |
|-------------|---------|
| `-m model`  | Upscayl model name, e.g. `digital-art-4x` (see `-c` for the list); `nearest` or `pixel-art-restore` for [pixel art](#pixel-art-nearest-and-pixel-art-restore); `none` to [convert only](#converting-only-none); `denoise` to [denoise only](#denoising-only-denoise) |
| `-w width`  | Output width in pixels; height follows the aspect ratio |
| `-H height` | Output height in pixels; width follows the aspect ratio |
| `-f format` | `gif`, `webp`, `mp4`, `webm`, `avif`, and for single images `png`, `jpg`. Can be left out when `-o` ends in one of these |
| `-q quality`| 1–100 (default 80); ignored for `png` |
| `-d downsampler` | `lanczos` (default), `spline`, `bicubic` or `area`; see [Downsamplers](#downsamplers) |
| `-n denoiser:strength` | For `-m denoise`: the denoiser, `nlmeans` (default) or `hqdn3d`, and/or the strength, `light`, `medium` (default) or `strong`, like `-n hqdn3d:strong` or `-n light`; on its own it chooses `-m denoise`. See [Denoising only](#denoising-only-denoise) |
| `-g gpu`    | GPU ID as listed by `-c`, a list such as `0,1`, or `auto` |
| `-s on\|off` | Steady still areas in animated WebP, MP4 and WebM below quality 100: `off` (default) or `on`. See [How it works](#how-it-works) |
| `-t where`  | Temporary frames: `disk` (default) or `ram`; see [Temporary files](#temporary-files). Linux only |
| `-o output` | Output file. Default: `<input>_<W>x<H>.<format>` next to the input |

Anything you don't give on the command line is asked for:

- No input file: a file picker opens.
- No model, size or format: a settings window opens. It shows the source size, frame count,
  duration, fps and the temporary space needed. Its first choice, **Task**, is *Upscale*,
  *Convert* (change the format without AI, at the same size or smaller) or *Denoise* (reduce
  grain and noise, at the same size and without AI). Only the choices the task uses are shown:
  model, size and downsampler for Upscale, a size and the downsampler for Convert, and
  **Denoiser** and **Denoise strength** for Denoise. (On Linux this
  needs PyGObject; the zenity form instead shows all of them and says which are used.) The model list is grouped by use: General, Photos, Compressed or
  noisy pictures, Anime, cartoons and digital art, Pixel art, and Other models (your custom
  ones); choosing a group's heading picks its first model. The size list offers 2×/3×/4×,
  720p–2160p presets and 1× (the original size, for 1× models). It also asks for the quality and downsampler, for WebP, MP4 and WebM
  below 100% whether to steady still areas, and with more than one GPU, which GPU to use.

The last task, model, format, quality, downsampler, denoiser, denoise strength, steady
setting and folder you used are saved in
`~/.config/upscale-gif.conf`.

While it runs, a progress bar shows the current step and the time left: in the terminal, or
in a window with a Cancel button when started without one (e.g. from a desktop shortcut).
Started that way, it ends with a notification: click it to show the file in its folder, or
choose **Open** to view it. (On Windows, a message offers to show it in its folder.)

Examples:

```sh
upscale-gif                                   # everything from the windows
upscale-gif -m digital-art-4x -w 1920 -f webm anime.gif
upscale-gif -m high-fidelity-4x -H 2160 -f mp4 -o out.mp4 clip.mp4
upscale-gif -m nearest -w 1024 -f webp sprite.gif
upscale-gif -m pixel-art-restore -w 1400 -f gif enlarged-sprite.gif
upscale-gif -m none -f webm anime.gif               # convert only, same size
upscale-gif -m none -w 640 -d area -f gif clip.mp4  # convert and shrink
```

Sizes follow the picture as it's displayed: rotated phone videos come out upright, and
non-square pixels (anamorphic video) are made square.

Output sizes are rounded to even numbers. Sizes above 4× still work, but the final step
just enlarges the image.

## Models

The packages include Upscayl's built-in models, its
[custom models](https://github.com/upscayl/custom-models) collection and one photo model
from [Phhofm](https://github.com/Phhofm/models), 14 in all:

| Model | Good for | License |
|---|---|---|
| **General** | | |
| `upscayl-standard-4x` | General purpose (the default) | BSD-3-Clause |
| `upscayl-lite-4x` | General purpose, faster | BSD-3-Clause |
| `RealESRGAN_General_WDN_x4_v3` | General purpose, fast, less smoothing | BSD-3-Clause |
| `4x_NMKD-Siax_200k` | General purpose, clean or lightly compressed | WTFPL |
| `remacri-4x` | Natural and sharp | CC BY-NC-SA 4.0 |
| `ultrasharp-4x` | Very sharp | CC BY-NC-SA 4.0 |
| `ultramix-balanced-4x` | Balance of sharp and smooth | CC BY-NC-SA 4.0 |
| **Photos** | | |
| `high-fidelity-4x` | Photos, keeps fine detail | CC BY 4.0 |
| `4xNomos2_otf_esrgan` | Old or worn photos: grain, blur and JPEG damage, natural faces | CC BY 4.0 |
| `4xLSDIR` | Photos, clean sources | CC BY 4.0 |
| **Compressed or noisy pictures** | | |
| `4xLSDIRCompactC3` | Photos with JPEG artifacts, fast (good for weaker GPUs) | CC BY 4.0 |
| `4xNomos8kSC` | Photos with JPEG artifacts or blur | CC BY 4.0 |
| **Anime, cartoons and digital art** | | |
| `digital-art-4x` | Digital art, anime, cartoons | BSD-3-Clause |
| `realesr-animevideov3-x4` | Anime and cartoon video, fastest | BSD-3-Clause |

The three CC BY-NC-SA models may only be used for non-commercial purposes; the model list
marks them. Authors and details are in
[packaging/THIRD-PARTY-NOTICES.md](packaging/THIRD-PARTY-NOTICES.md).

Models in the custom models folder set in the Upscayl app (below) are added to the list.

### Downsamplers

AI models upscale by a fixed scale (usually 4×), so their result is then resized to the size you
chose. The downsampler decides how:

| Downsampler | Result |
|-------------|--------|
| `lanczos` (default) | Sharpest; can leave faint halos along hard edges |
| `spline` | Nearly as sharp, with fewer halos |
| `bicubic` | Softer and smoother |
| `area` | Averages pixels: no halos, softest. Good for big reductions, e.g. 4× down to 1.5× |

It doesn't matter when the chosen size is exactly the model's scale (nothing is resized), and
it isn't used by `nearest` or `pixel-art-restore`.

### Pixel art: `nearest` and `pixel-art-restore`

AI models smooth and redraw edges, which spoils pixel art. The `nearest` choice instead
scales with plain nearest neighbour: every source pixel becomes a sharp square of the same
colour, exactly as in the input. `pixel-art-restore` does the same after repairing pixel art
that was already enlarged (below). Neither uses AI or a GPU, so they are fast and also work
when no Vulkan GPU is found (the model list then offers only these, and Convert).

- Sizes are whole multiples of the original (2×, 3×, 4×…), rounding the chosen size down,
  with no upper limit. A note shows the size used.
- GIF output gets no dithering, and WebP output is always lossless, so colours stay intact.
  GIF, WebP and PNG suit pixel art best; MP4, WebM, AVIF and JPEG blur colour slightly.
- MP4 and WebM need even sizes: an odd one gets a 1-pixel transparent (MP4: black) edge.

**Pixel art that was already enlarged** (screen recordings, GIFs from the web) is detected
and repaired first by `pixel-art-restore`. Enlarging by an uneven factor such as 3.5× makes pixels alternate
between 3 and 4 wide and blurs their edges into extra colours, and plain nearest neighbour
would keep those flaws. upscale-gif finds the original pixel grid (any size from 2.2 to 16
screen pixels) and turns each grid cell back into one pixel: the colour most common in the
cell's middle, away from its blurred edges. Nearly identical shades (a total RGB difference
of 18 or less, typical of compression noise) count as one colour, so noise can't outvote
the real colour; the result only uses colours from the original. When choosing a cell's
colour, shades within 30 of each other also vote together (a tie goes to the colour more
common in the whole animation), so a colour split into two shades by noise or a tint, such
as black under a shadow, still beats a blend beside it. It then scales that
restored picture by a whole number, so every pixel comes out the same size.
A line thinner than a cell, such as an outline in a part that was blurred, can come out
as one pixel of its colour with blends of it and the colours beside it on both sides; those
blends then outnumber it. When a cell's most common colour is such a blend, and the line's
colour makes up at least a quarter of the cell's middle, the cell takes the line's colour.

In animations, each cell also stays steady from frame to frame: GIFs that were re-quantised
frame by frame scatter the same colour over slightly different shades, which could tip a
cell that is nearly a tie between two colours either way, or move a whole area to a
slightly different shade from one pose to the next, and make it flicker. A cell whose
pixels only changed that way keeps the colour it had: each pixel within 60 of how it looked
before and its average colour within 18, or, where the cell shows that kind of noise, its
average within 30 and the new colour within 36 of the old one. Real changes, such as fades
and shadows, move colours further and still show, and clean pixel art is not affected.
A cell whose middle is all one colour keeps an earlier colour only if it is a near shade of
it (within 30); otherwise it takes its own colour, so a stray pick (such as one from the first
frame of a fade-in) can't stay for the rest of the animation. The looser match (average
within 30) also needs the colour held to have been the cell's own pick in at least two
frames, so a passing pick can't come back later, such as when a cloud's shadow passes.

Some animations add a part on a grid of its own, such as a speech bubble whose text was
enlarged 3× while the sprites were enlarged 3.5×. upscale-gif finds the cells the main
grid explains badly, measures the grid their edges line up on, and restores that part on
its own grid as a second layer, drawn over the first at the output size. The flat area
around that part (such as the inside of a speech bubble) joins it. A speech bubble's outline
is often drawn at yet another size and position (in the example, 1.5× the text's pixels):
upscale-gif finds the bubble from its pixels (the background colour of the text, closed all
round, and the outline colour around it), measures the grid its outline is drawn on, and
draws the whole bubble on that grid, with whole, equal pixels of its real colours (no blur),
the same in every frame. Every layer keeps whole, equal pixels: the output scale is a multiple
that gives all of them whole pixel sizes (for text at 6/7 of the sprites' size and a bubble
at 9/7, a multiple of 7×, so at 14× the sprite pixels are 14 px, the text pixels 12 px and
the bubble's 18 px).
A note shows when this happens, e.g. "pixel art
that was enlarged 3.49×, with a part such as text at 3.01×", or otherwise "restoring its
original 88×88 pixels".
Photos, video and art at its original size are left as they are. A picture only counts as
enlarged if most of its grid cells are flat inside (at least 30% of those with an edge along
their sides; enlarged art has 35% or more even when blurred, a font or tile sheet at its own
size 20% or less), so a regular layout such as a character set isn't mistaken for a grid.
The grid is fitted to the edges it finds, and a strip at the picture's edge counts as a cell
if it shows as many pixels as a cell can (a cell of 2.5 px shows 2 or 3). In a clean
enlargement (97% of cell middles one exact colour) every shade is kept, however close; only
in noisy sources are nearly identical shades taken as one. A grid at a whole fraction of
the main one (such as 2 px in art enlarged 4×), lined up with it, is taken for the blocks
of JPEG or lossy WebP compression, not for a part on a grid of its own.

Tested against pixel art enlarged by whole and uneven factors (2.5× to 6×, also offset),
saved as dithered GIFs, JPEG, lossy WebP and H.264 video, and animated: clean
enlargements come back exactly, compressed ones within compression's colour shifts. Not
detected: art smoothed while enlarging (bilinear or similar), and pictures made of parts
whose pixels don't line up on one grid; they are scaled as they are.

### Converting only: `none`

The **Convert** task in the settings window (`-m none` on the command line) changes the
format without upscaling: GIF to WebM or MP4, a video to GIF, and so on. It keeps the
original size, or makes it smaller: the settings window offers 75%, 50%, 33% and 25% and
sizes that fit 1080p, 720p, 480p and 360p, or a custom width (`-w` or `-H` on the command
line), resized with the downsampler (`area` is softest and best for big reductions). It
keeps each frame's timing, transparency where the format has it, and audio for MP4 and WebM. It uses no AI or
GPU. MP4 and WebM need even sizes: an odd one gets a 1-pixel transparent (MP4: black) edge.

### Denoising only: `denoise`

Grain, film noise and the dither dots of old GIFs make GIFs large, because every frame
differs, and AI models turn them into invented texture. The **Denoise** task (`-m denoise`)
smooths them out at the same size, without AI or a GPU, and saves in any format. Its
result can also be a cleaner input for upscaling afterwards.

It offers two ffmpeg denoisers, each at three strengths: `light` for fine or faint grain,
`medium` (the default) for typical grain and noise, and `strong` for heavy or coarse grain,
which softens fine detail.

| Denoiser (`-n`) | How it works | Time per 1080p frame (16 CPU threads) |
|---|---|---|
| `nlmeans` (default) | Averages similar patches within each frame: keeps edges sharp, no trails on motion | ~0.1 s (`strong` ~0.3 s) |
| `hqdn3d` | Smooths within and across neighbouring frames: as good on still scenes, but leaves trails on fast motion | ~30 ms |

The strengths were tuned on game footage with fine, heavy and coarse added grain, both still
and in motion. With typical grain on gameplay, `medium` brought the result from 35.2 to
43.3 dB of the clean original with `nlmeans` and to 40.9 dB with `hqdn3d`, whose fighters
showed trails. ffmpeg's `fftdnoiz` and `bm3d` were also tried, but one of these two was
better in every test. Only the colour is denoised: transparency stays exactly as it was,
and so does each frame's timing. Like Convert, it keeps the original size
unless `-w` or `-H` is given. It isn't meant for pixel art, whose hard pixels it would blur.

```
upscale-gif -n strong grainy.gif
upscale-gif -n hqdn3d:light long-still-shot.mp4
```

## Finding Upscayl

The script looks for Upscayl's command-line upscaler (`upscayl-bin`) in this order:

1. `UPSCAYL_BIN` environment variable
2. The bundled `bin/upscayl-bin` next to the script
3. `upscayl-bin` or `upscayl-ncnn` on `PATH`
4. Common install locations: `/usr/share/upscayl/bin`, `/usr/lib/upscayl/resources/bin`,
   `/opt/Upscayl/resources/bin`, `/snap/upscayl/current/resources/bin`, and Flatpak
   `org.upscayl.Upscayl` (system and user installs)

A binary is used only if its `-h` output includes the `-z model-scale` option. This
rules out the Electron GUI launcher and other Real-ESRGAN builds.

The models folder is found next to the binary, or set with `UPSCAYL_MODELS`.

**AppImage:** extract it first, then point the script at the binary:

```sh
./Upscayl-*.AppImage --appimage-extract
export UPSCAYL_BIN=$PWD/squashfs-root/resources/bin/upscayl-bin
```

## Custom models

The script uses the custom models folder chosen in Upscayl itself
(**Settings → Custom models folder**), so models added there show up in both. Get models
from [upscayl/custom-models](https://github.com/upscayl/custom-models); each one is a
`.param` + `.bin` pair. To use a different folder, set `UPSCAYL_CUSTOM_MODELS`.

As in Upscayl, the model's scale comes from its name, with the same rule as its upscaler:
the first of `x1`/`1x`, `x2`/`2x`, `x3`/`3x`, `x4`/`4x` and `x8`/`8x` found in the name
(otherwise 4×).

**1× models** clean up a picture without enlarging it, e.g. removing dust, grain or JPEG
artifacts. Choose **1× (original size)** in the size list, or use one first and then
upscale its result with another model. Many are on [OpenModelDB](https://openmodeldb.info)
as PyTorch files; Upscayl needs them converted to NCNN (`.param` + `.bin`), e.g. with
[chaiNNer](https://github.com/chaiNNer-org/chaiNNer). They can't fix large stains or tears,
which need inpainting. For old photos the bundled `4xNomos2_otf_esrgan` works well with
**1× (original size)**: in tests on old prints it reduced grain, blur and JPEG damage and
kept faces natural (1x-Archiver, often suggested, is trained on cel animation and made
faces waxy). Specks, scratches and blotches stay. Some newer NCNN exports end with a clamp
that Upscayl's upscaler crashes on: if a model crashes, delete
` 9=3 -23310=2,0.000000e+00,1.000000e+00` from the end of the last line of its `.param`
(the output is clamped when saved anyway).

**Headings:** custom models are listed in the settings window under a heading for what
they're good for, and `upscale-gif -c` shows which. To choose it, put a text file with the
model's name next to it (`MyModel.txt` for `MyModel.param`), with a line like
`group: Photos`. It can be any of the headings (General, Photos, Compressed or noisy
pictures, Anime, cartoons and digital art, Pixel art, Other models) or a new one. A
`description:` line sets the text shown after the name (otherwise "Custom model"):

```
group: Photos
description: Old scanned photos, removes dust
```

Without a `group:` line, a word in the model's name decides (the first that matches):

| Name contains | Heading |
|---|---|
| anime, cartoon, toon, manga, comic, illustr, drawing, digitalart (or digital-art, digital_art) | Anime, cartoons and digital art |
| pixel | Pixel art |
| jpeg, jpg, compress, artifact, artefact, noise, h264, webp, deblock | Compressed or noisy pictures |
| photo, face, portrait, skin | Photos |
| general, sharp, universal | General |
| anything else | Other models |

**8× models** work too, but Upscayl's upscaler keeps transparency only with models up to
4×, so with them transparent areas become black.

Upscayl keeps its settings in its Chromium storage (`~/.config/Upscayl/Local Storage`,
or the Flatpak/Snap equivalent). The script reads them with python3 and never writes to
them. Upscayl must have saved the setting, which normally happens within seconds of
choosing the folder.

## GPU

### Requirements

Upscaling runs on the GPU through Vulkan, so any GPU with a Vulkan driver works:

- **AMD:** Radeon HD 7000 series (GCN, 2012) or newer
- **NVIDIA:** GeForce GTX 600 series (Kepler) or newer
- **Intel:** 6th-gen Core integrated graphics (HD/UHD 500 series) or newer, Iris Xe, Arc

The normal driver is enough: Mesa (`mesa-vulkan-drivers`, `vulkan-radeon`, `vulkan-intel`)
on Linux, or the AMD/NVIDIA/Intel driver on Windows. Virtual machines and Remote Desktop
sessions usually have no Vulkan GPU. A software Vulkan driver (llvmpipe, lavapipe,
SwiftShader) works but runs on the CPU and is very slow; upscale-gif warns about it.

Video memory is not a hard limit: each frame is split into tiles sized to fit the GPU's
memory, so 1–2 GB cards work, just more slowly.

### Recommendations

- A dedicated GPU with 4 GB or more of video memory; integrated GPUs work but are slower.
- For long videos, a lighter model. On an RX 9070 XT, a 480×270 frame upscaled to
  1920×1080 takes about 0.06 s with `upscayl-lite-4x` and 0.5 s with
  `upscayl-standard-4x`; a 1000-frame clip is then about 1 or 8 minutes.

### Choosing and checking the GPU

The GPU is chosen by `-g`, else by Upscayl's **GPU ID** setting, else automatically.
`upscale-gif -c` lists the GPUs with the IDs Upscayl uses, or explains what to install
when none is found. A run stops with the same explanation before asking for anything.

## Temporary files

The frames are saved as PNG files while they're worked on: the originals plus the upscaled
copies. The settings window shows how much space that needs.

They go to the drive (`~/.cache`) and are deleted when the run ends. On Linux they can
instead be kept **in RAM** (`/dev/shm`), which spares the drive but takes memory from
everything else, so it's off by default: choose it in the settings window (its **Temporary
files** field appears only when the frames fit in half of the memory available right then)
or with `-t ram`. The choice is remembered, and a job that doesn't fit at that moment goes
to the drive anyway. `upscale-gif -c` shows the current limit. Leave it on Disk while
gaming: a game pushed into swap stutters. The Windows version always uses the drive
(`%TEMP%`, or `UPSCALE_GIF_TEMP`).

Memory use is kept in check either way. Upscayl holds every upscaled frame in memory until
it's saved, so large or long inputs are upscaled in batches that fit in a third of the
memory available at the start (each batch restarts Upscayl, which costs a few seconds), and
GIF colours are chosen in a separate pass, so the frames don't all have to be held at once.
A 1080p clip upscaled to 7680×4320 used about 7 GB at most.

## Notes

- A file with many frames takes a while: each frame is a separate AI upscale. The settings
  window warns above 500 frames or when disk space is low.
- Zero-delay GIF frames are given 0.1 s, as browsers display them.

## Credits

upscale-gif was written with [GitHub Copilot](https://github.com/features/copilot) running
Anthropic's [Claude](https://www.anthropic.com/claude) model. Claude wrote and tested most of
the code under Someone's direction. Every commit lists Claude as a co-author.

## License

upscale-gif is [MIT](LICENSE)-licensed. The release packages also contain programs and
models with their own licenses, listed in
[packaging/THIRD-PARTY-NOTICES.md](packaging/THIRD-PARTY-NOTICES.md): Upscayl's upscaler
(AGPL-3.0), ffmpeg with x264 (GPL-2.0-or-later), and the models (BSD-3-Clause, CC BY 4.0,
WTFPL, and CC BY-NC-SA 4.0 for three models that are for non-commercial use only).
They are separate programs that upscale-gif runs, so they don't change the license of
upscale-gif itself. Their source code is published with each release.
