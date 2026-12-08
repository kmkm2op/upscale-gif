<#
.SYNOPSIS
Upscale an animation or video (gif, mp4, webm, avif, webp, apng, mkv, mov...) with Upscayl
and save it as gif, mp4, webm or avif.

.DESCRIPTION
Windows version of upscale-gif. Anything not given on the command line is asked for in a
settings window. Frames are upscaled by the model (at its own scale), then downsampled to the
chosen size (-d: lanczos, spline, bicubic or area). Every frame keeps its original timing; audio is kept for mp4/webm.
The "denoise" model reduces grain and noise at the same size, without AI. -n chooses the
denoiser, nlmeans (the default: sharpest, no trails on motion) or hqdn3d (much faster, but
leaves trails on fast motion), and/or the strength, light, medium (the default) or strong:
-n hqdn3d:strong, -n light. -n alone also chooses it.
-s on steadies still areas in animated WebP, MP4 and WebM below quality 100: less shimmer in
smooth gradients, but slower.
For pixel art, without AI or a GPU, at whole multiples (2x, 3x...) of the size: the "nearest"
model is plain nearest-neighbour scaling, and "pixel-art-restore" first brings pixel art that
was already enlarged (or blurred) back to its own pixels. The "none" model converts only: no
upscaling, the original size unless -Width/-Height is given.

Requirements: Windows PowerShell 5.1 or PowerShell 7, ffmpeg/ffprobe 7+ (8+ for animated
WebP input) and Upscayl. Both are found automatically; set UPSCAYL_BIN (path to
upscayl-bin.exe) and UPSCAYL_MODELS for another Upscayl install, or put ffmpeg.exe and
ffprobe.exe next to this script. Custom models come from the folder chosen in Upscayl
(Settings > Custom models folder), or from UPSCAYL_CUSTOM_MODELS. The GPU is -g, else
Upscayl's GPU ID setting, else auto. Temporary frames go to %TEMP%, or UPSCALE_GIF_TEMP.
A <model>.txt next to a model can set its heading in the model list and its description,
with lines like "group: Photos" and "description: Old scanned photos" (see Get-ModelGroup).
#>
param(
    [Parameter(Position = 0)] [string]$Path,
    [Alias('m')] [string]$Model,
    [Alias('w')] [string]$Width,
    [string]$Height,
    [Alias('f')] [string]$Format,
    [Alias('g')] [string]$Gpu,
    [Alias('o')] [string]$Output,
    [Alias('q')] [string]$Quality,
    [Alias('d')] [string]$Downsampler,
    [Alias('n')] [string]$Denoise,
    [Alias('s')] [string]$Steady,
    [Alias('c')] [switch]$Check,
    [Alias('h')] [switch]$Help,
    # Report errors and completion in message boxes (used by the shortcuts)
    [switch]$Dialogs,
    [Parameter(ValueFromRemainingArguments = $true)] [string[]]$Extra
)

$ErrorActionPreference = 'Stop'
$Inv = [Globalization.CultureInfo]::InvariantCulture
$OnWindows = [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
$Title = 'Upscale GIF'
$Usage = @'
Usage: upscale-gif.ps1 [-m model] [-w width | -Height height] [-f format] [-q quality%]
                      [-d downsampler] [-n denoiser:strength] [-s on|off] [-g gpu] [-o output] [file]
       upscale-gif.ps1 -c    (show detected tools, models and GPUs)
Anything not given on the command line is asked for in a settings window. Formats: gif, webp,
mp4, webm, avif, and for single images png, jpg. -q: 1-100 (default 80; ignored for png).
Frames are upscaled by the model, then downsampled to the chosen size with -d: lanczos
(default), spline, bicubic or area. Every frame keeps its original timing, and audio is kept
for mp4/webm output. -m nearest is nearest-neighbour scaling for pixel art: no AI and no
GPU, whole multiples (2x, 3x...) of the size. -m none converts only. -m denoise reduces
grain and noise at the same size: -n nlmeans (default) or hqdn3d (faster), and/or light,
medium (default) or strong, like -n hqdn3d:strong; -n alone chooses it. -s on steadies
still areas in WebP, MP4 and WebM below 100%: less shimmer in smooth gradients, but slower.
'@

$Desc = @{
    'upscayl-standard-4x' = 'General purpose'
    'upscayl-lite-4x' = 'General purpose, faster'
    'digital-art-4x' = 'Digital art, anime, cartoons'
    'high-fidelity-4x' = 'Photos, keeps fine detail'
    'realesr-animevideov3-x4' = 'Anime and cartoon video, fastest'
    'realesr-animevideov3-x3' = 'Anime and cartoon video, fastest, 3x'
    'realesr-animevideov3-x2' = 'Anime and cartoon video, fastest, 2x'
    'RealESRGAN_General_WDN_x4_v3' = 'General purpose, fast, less smoothing'
    '4x_NMKD-Siax_200k' = 'General purpose, clean or lightly compressed'
    '4xLSDIR' = 'Photos, clean sources'
    '4xLSDIRplusC' = 'Photos with JPEG artifacts'
    '4xLSDIRCompactC3' = 'Photos with JPEG artifacts, fast'
    '4xNomos8kSC' = 'Photos with JPEG artifacts or blur'
    '4x_NMKD-Superscale-SP_178000_G' = 'Photos with noise and artifacts'
    'remacri-4x' = 'Natural and sharp (non-commercial use only)'
    'ultrasharp-4x' = 'Very sharp (non-commercial use only)'
    'ultramix-balanced-4x' = 'Balance of sharp and smooth (non-commercial use only)'
    'uniscale_restore' = 'Heavily compressed or noisy images (non-commercial use only)'
    'realesrgan-x4plus' = 'General purpose'
    'RealESRGAN_General_x4_v3' = 'General purpose, faster'
    'realesrgan-x4plus-anime' = 'Digital art, anime, cartoons'
    '4xHFA2k' = 'Photos, keeps fine detail'
    '4xNomos2_otf_esrgan' = 'Old or worn photos: grain, blur and JPEG damage, natural faces'
}
# Order of the model list, grouped by what they're good for ('@' starts a group), and the
# default (the first model available). The pixel-art choices are added to their group below.
$ModelOrder = '@General', 'upscayl-standard-4x', 'upscayl-lite-4x', 'RealESRGAN_General_WDN_x4_v3',
    '4x_NMKD-Siax_200k', 'realesrgan-x4plus', 'RealESRGAN_General_x4_v3', 'remacri-4x', 'ultrasharp-4x',
    'ultramix-balanced-4x',
    '@Photos', 'high-fidelity-4x', '4xHFA2k', '4xNomos2_otf_esrgan', '4xLSDIR',
    '@Compressed or noisy pictures', '4xLSDIRplusC', '4xLSDIRCompactC3', '4xNomos8kSC',
    '4x_NMKD-Superscale-SP_178000_G', 'uniscale_restore',
    '@Anime, cartoons and digital art', 'digital-art-4x', 'realesrgan-x4plus-anime',
    'realesr-animevideov3-x4', 'realesr-animevideov3-x3', 'realesr-animevideov3-x2'
# Not AI models: plain nearest-neighbour scaling, which keeps pixel art's hard edges, and the
# same after bringing pixel art that was already enlarged back to its own pixels
$Nearest = 'nearest'
$NearestDesc = 'Pixel art: plain nearest neighbour, sharp square pixels (no AI, no GPU needed)'
$Restore = 'pixel-art-restore'
$RestoreDesc = 'Pixel art restore: redraws enlarged or blurry pixel art on its own pixel grid, then nearest neighbour (no AI)'
# No upscaling at all, only a change of format: the Convert task
$Convert = 'none'
# Grain and noise reduction at the same size, without AI: the Denoise task
$DenoiseTask = 'denoise'
function Test-NoAi([string]$m) { return $m -eq $Nearest -or $m -eq $Restore -or $m -eq $Convert -or $m -eq $DenoiseTask }
# (Convert and Denoise keep the original size)
function Test-SameSize([string]$m) { return $m -eq $Convert -or $m -eq $DenoiseTask }
# Release packages carry upscayl-bin, ffmpeg and ffprobe in bin\ and the models in models\
$BundleBin = Join-Path $PSScriptRoot 'bin'
$FmtDesc = @{
    gif = 'GIF'; webm = 'WebM (VP9, keeps transparency and audio)'
    avif = 'AVIF (AV1, keeps transparency)'; mp4 = 'MP4 (H.264, keeps audio, no transparency)'
    png = 'PNG (lossless, keeps transparency)'; jpg = 'JPEG (small, no transparency)'; webp = 'WebP (keeps transparency)'
}
$Encoder = @{ gif = 'gif'; mp4 = 'libx264'; webm = 'libvpx-vp9'; avif = 'libaom-av1'; png = 'png'; jpg = 'mjpeg'; webp = 'libwebp' }
$AnimFormats = 'gif', 'webp', 'webm', 'avif', 'mp4'
$ImageFormats = 'png', 'jpg', 'webp', 'avif', 'gif'   # offered when the input is a single image
$Qualities = 100, 95, 90, 85, 80, 75, 70, 60, 50, 40, 30, 20, 10
# The Denoise task's denoisers and strengths (ffmpeg filters on the colour only, so transparency
# stays exact). Strengths tuned on game footage with fine, heavy and coarse added grain, still
# and in motion; fftdnoiz and bm3d were each beaten by one of these in every test.
$Denoisers = 'nlmeans', 'hqdn3d'
$DenoiserDesc = @{
    nlmeans = 'Best quality: keeps edges sharp, no trails on motion'
    hqdn3d = 'Much faster and as good on still scenes, but leaves trails on fast motion'
}
$Denoises = 'light', 'medium', 'strong'
$DenoiseDesc = @{
    light = 'For fine or faint grain; keeps the most detail'
    medium = 'For typical grain and noise'
    strong = 'For heavy or coarse grain; softens fine detail, slower with nlmeans'
}
$DenoiseFilter = @{
    'nlmeans:light' = 'nlmeans=s=1.5:p=3:r=5'; 'nlmeans:medium' = 'nlmeans=s=3:p=3:r=5'; 'nlmeans:strong' = 'nlmeans=s=5:p=5:r=9'
    'hqdn3d:light' = 'hqdn3d=4:3:6:4.5'; 'hqdn3d:medium' = 'hqdn3d=8:6:12:9'; 'hqdn3d:strong' = 'hqdn3d=16:12:24:18'
}
# ffmpeg filters for resizing the model's output to the chosen size
$Downsamplers = 'lanczos', 'spline', 'bicubic', 'area'
$DownsamplerDesc = @{
    lanczos = 'Sharpest (default)'
    spline = 'Sharp, fewer halos around edges'
    bicubic = 'Softer, smooth'
    area = 'Pixel averaging, no halos; softest, good for big reductions'
}

# --- Helpers ---------------------------------------------------------------------------
# %APPDATA% (on Linux, ~/.config, which .NET reports as "" until it exists)
function Get-AppData {
    $d = [Environment]::GetFolderPath('ApplicationData', 'Create')
    if (-not $d) { $d = Join-Path $HOME '.config' }
    $d
}
function Fail([string]$Message) { throw (New-Object Management.Automation.RuntimeException $Message) }
function Num([double]$X, [string]$Fmt = 'F6') { $X.ToString($Fmt, $Inv) }
function ToNum([string]$S) {
    $v = 0.0
    if ([double]::TryParse($S, [Globalization.NumberStyles]::Float, $Inv, [ref]$v)) { return $v }
    return $null
}
function Even([double]$N) { [long](2 * [math]::Floor(($N + 1) / 2)) }
function Human([double]$Bytes) {
    $units = 'B', 'KB', 'MB', 'GB', 'TB'; $i = 0
    while ($Bytes -ge 1024 -and $i -lt 4) { $Bytes /= 1024; $i++ }
    if ($i -eq 0) { return "$Bytes B" }
    (Num $Bytes $(if ($Bytes -lt 10) { '0.0' } else { '0' })) + $units[$i]
}

# Quote one argument the way Windows programs (and .NET) split a command line
function Format-Arg([string]$A) {
    if ($A -ne '' -and $A -notmatch '[\s"]') { return $A }
    '"' + ($A -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}
# Run a program. -Capture returns its output; -Log saves it to a file; otherwise it
# writes straight to the console. -Watch (see New-Watch) updates the progress while it
# runs, and stops it when Cancel is pressed.
function Invoke-Tool {
    param([string]$Exe, [string[]]$Arguments, [switch]$Capture, [string]$Log, [int]$TimeoutSec = 0, [hashtable]$Watch)
    $psi = New-Object Diagnostics.ProcessStartInfo $Exe
    $psi.Arguments = ($Arguments | ForEach-Object { Format-Arg $_ }) -join ' '
    $psi.UseShellExecute = $false
    $redirect = $Capture -or $Log
    if ($redirect) {
        $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = [Text.Encoding]::UTF8; $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    }
    $p = [Diagnostics.Process]::Start($psi)
    $out = ''; $err = ''
    if ($redirect) {
        $errTask = $p.StandardError.ReadToEndAsync()
        $outTask = $p.StandardOutput.ReadToEndAsync()
    }
    if ($Watch) {
        $next = [DateTime]::MinValue
        try {
            while (-not $p.WaitForExit(100)) {
                if ($script:ProgressWindow) { [Windows.Forms.Application]::DoEvents() }
                if ($script:Cancelled) { Fail 'cancelled' }
                if ([DateTime]::UtcNow -ge $next) { Update-Watch $Watch; $next = [DateTime]::UtcNow.AddMilliseconds(500) }
            }
        } finally {
            if (-not $p.HasExited) { try { $p.Kill() } catch { }; $p.WaitForExit() }
        }
        $p.WaitForExit()
    } else {
        $ms = if ($TimeoutSec -gt 0) { $TimeoutSec * 1000 } else { -1 }
        if (-not $p.WaitForExit($ms)) { try { $p.Kill() } catch { }; $p.WaitForExit() }
    }
    if ($redirect) { $out = $outTask.Result; $err = $errTask.Result }
    if ($Log) { [IO.File]::WriteAllText($Log, $out + $err) }
    New-Object PSObject -Property @{ Code = $p.ExitCode; Out = $out; Err = $err }
}
# Bytes of memory available for new work (on Linux, for testing, MemAvailable)
function Get-AvailableMemory {
    try {
        if ($OnWindows) {
            $o = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
            return [long]$o.FreePhysicalMemory * 1024
        }
        $m = Select-String -LiteralPath '/proc/meminfo' -Pattern '^MemAvailable:\s+(\d+)' -ErrorAction Stop
        return [long]$m.Matches[0].Groups[1].Value * 1024
    } catch { return [long]8GB }
}
function Lines([string]$Text) { @($Text -split "`r?`n" | Where-Object { $_ -ne '' }) }

# --- Windows dialogs ------------------------------------------------------------------
$script:FormsLoaded = $false
function Use-Forms {
    if ($script:FormsLoaded) { return }
    if (-not $OnWindows) { Fail 'missing -m/-f/-w options (the settings window needs Windows)' }
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    $script:FormsLoaded = $true
}
# Dialogs are owned by an invisible topmost window so they don't open behind the console
function New-Owner {
    Use-Forms
    $o = New-Object Windows.Forms.Form
    $o.TopMost = $true; $o.ShowInTaskbar = $false; $o.Opacity = 0
    $o.StartPosition = 'Manual'; $o.Location = New-Object Drawing.Point(-2000, -2000)
    $o.Show(); $o
}
function Show-Message([string]$Text, [string]$Icon = 'Information', [string]$Buttons = 'OK') {
    $o = New-Owner
    try { [Windows.Forms.MessageBox]::Show($o, $Text, $Title, $Buttons, $Icon) } finally { $o.Dispose() }
}
function Select-InputFile([string]$Dir) {
    Use-Forms
    $d = New-Object Windows.Forms.OpenFileDialog
    $d.Title = 'Choose an image, animation or video to upscale'
    $d.Filter = 'Images, animations and videos|*.gif;*.webp;*.png;*.apng;*.avif;*.mp4;*.m4v;*.webm;*.mkv;*.mov;*.jpg;*.jpeg;*.bmp;*.tif;*.tiff|All files|*.*'
    if ($Dir -and (Test-Path -LiteralPath $Dir -PathType Container)) { $d.InitialDirectory = $Dir }
    $o = New-Owner
    try { if ($d.ShowDialog($o) -eq 'OK') { return $d.FileName } } finally { $o.Dispose() }
    return $null
}
# Fields: @{ Label = '...'; Items = @(...) } for a list (returns the chosen index), or
# @{ Label = '...' } for a text box (returns its text); an optional Tip adds a tooltip.
# @{ Note = '...' } adds text across the window (no answer). Tasks = @(...) marks the task
# list; UpscaleOnly or DenoiseOnly fields are shown only for that task, and Shown = @(...)
# fields only for those tasks. SteadyOnly fields are shown only while the FormatBox list is on
# webp, mp4 or webm and the QualityBox list below 100%.
# Returns $null when cancelled.
function Show-Settings([string]$Info, [object[]]$Fields) {
    Use-Forms
    $form = New-Object Windows.Forms.Form
    $form.Text = $Title; $form.FormBorderStyle = 'FixedDialog'; $form.StartPosition = 'CenterScreen'
    $form.MaximizeBox = $false; $form.MinimizeBox = $false; $form.TopMost = $true
    $form.AutoSize = $true; $form.AutoSizeMode = 'GrowAndShrink'
    $form.Padding = New-Object Windows.Forms.Padding 10
    $form.Font = New-Object Drawing.Font('Segoe UI', 9)
    $table = New-Object Windows.Forms.TableLayoutPanel
    $table.AutoSize = $true; $table.AutoSizeMode = 'GrowAndShrink'; $table.ColumnCount = 2
    $label = New-Object Windows.Forms.Label
    $label.Text = $Info; $label.AutoSize = $true; $label.MaximumSize = New-Object Drawing.Size(520, 0)
    $label.Margin = New-Object Windows.Forms.Padding(3, 3, 3, 12)
    $table.Controls.Add($label, 0, 0); $table.SetColumnSpan($label, 2)
    $row = 1
    $controls = New-Object Collections.Generic.List[object]
    $taskBox = $null; $taskNames = @(); $upscaleOnly = New-Object Collections.Generic.List[object]
    $denoiseOnly = New-Object Collections.Generic.List[object]; $taskOnly = New-Object Collections.Generic.List[object]
    $steadyOnly = New-Object Collections.Generic.List[object]; $formatBox = $null; $qualityBox = $null
    foreach ($f in $Fields) {
        if ($f.ContainsKey('Note')) {
            # A note across both columns (not an answer)
            $n = New-Object Windows.Forms.Label
            $n.Text = $f.Note; $n.AutoSize = $true; $n.MaximumSize = New-Object Drawing.Size(520, 0)
            $n.Margin = New-Object Windows.Forms.Padding(3, 0, 3, 6)
            $table.Controls.Add($n, 0, $row); $table.SetColumnSpan($n, 2)
            if ($f.UpscaleOnly) { $upscaleOnly.Add($n) }
            if ($f.ContainsKey('Shown')) { $taskOnly.Add(@{ C = @($n); T = @($f.Shown) }) }
            $row++; continue
        }
        $l = New-Object Windows.Forms.Label
        $l.Text = $f.Label; $l.AutoSize = $true; $l.Anchor = 'Left'
        if ($f.ContainsKey('Items')) {
            $c = New-Object Windows.Forms.ComboBox
            $c.DropDownStyle = 'DropDownList'; $c.MaxDropDownItems = 15
            foreach ($item in $f.Items) { [void]$c.Items.Add($item) }
            $c.SelectedIndex = if ($f.ContainsKey('Selected')) { $f.Selected } else { 0 }
            if ($f.ContainsKey('Headers') -and $f.Headers) {
                # Group headings: choosing one selects the first model under it, but the arrow
                # key up skips to the model above it
                $skip = @{ Box = $c; Heads = @($f.Headers); Prev = $c.SelectedIndex }
                $c.Add_SelectedIndexChanged({
                    $i = $skip.Box.SelectedIndex
                    if ($skip.Heads -contains $i) {
                        $skip.Box.SelectedIndex = if ($i -eq $skip.Prev - 1 -and $i -gt 0) { $i - 1 } else { $i + 1 }
                    } else { $skip.Prev = $i }
                }.GetNewClosure())
            }
        } else {
            $c = New-Object Windows.Forms.TextBox
        }
        $c.Width = 340
        if ($f.ContainsKey('Tip')) {
            $tip = New-Object Windows.Forms.ToolTip
            $tip.AutoPopDelay = 20000
            $tip.SetToolTip($l, $f.Tip); $tip.SetToolTip($c, $f.Tip)
        }
        if ($f.ContainsKey('Tasks')) { $taskBox = $c; $taskNames = @($f.Tasks) }
        if ($f.UpscaleOnly) { $upscaleOnly.Add($l); $upscaleOnly.Add($c) }
        if ($f.DenoiseOnly) { $denoiseOnly.Add($l); $denoiseOnly.Add($c) }
        if ($f.ContainsKey('Shown')) { $taskOnly.Add(@{ C = @($l, $c); T = @($f.Shown) }) }
        if ($f.SteadyOnly) { $steadyOnly.Add($l); $steadyOnly.Add($c) }
        if ($f.FormatBox) { $formatBox = $c }
        if ($f.QualityBox) { $qualityBox = $c }
        $table.Controls.Add($l, 0, $row); $table.Controls.Add($c, 1, $row)
        $controls.Add($c); $row++
    }
    $buttons = New-Object Windows.Forms.FlowLayoutPanel
    $buttons.FlowDirection = 'RightToLeft'; $buttons.AutoSize = $true; $buttons.Dock = 'Fill'
    $buttons.Margin = New-Object Windows.Forms.Padding(0, 12, 0, 0)
    $ok = New-Object Windows.Forms.Button; $ok.Text = 'Upscale'; $ok.DialogResult = 'OK'
    $cancel = New-Object Windows.Forms.Button; $cancel.Text = 'Cancel'; $cancel.DialogResult = 'Cancel'
    $buttons.Controls.Add($cancel); $buttons.Controls.Add($ok)
    $table.Controls.Add($buttons, 0, $row); $table.SetColumnSpan($buttons, 2)
    $form.Controls.Add($table); $form.AcceptButton = $ok; $form.CancelButton = $cancel
    if ($taskBox) {
        # Only the fields the chosen task uses are shown (the window shrinks to fit); the button
        # says what will happen
        $sync = {
            $t = $taskNames[$taskBox.SelectedIndex]
            $table.SuspendLayout()
            foreach ($u in $upscaleOnly) { $u.Visible = $t -eq 'upscale' }
            foreach ($u in $denoiseOnly) { $u.Visible = $t -eq 'denoise' }
            foreach ($u in $taskOnly) { foreach ($c in $u.C) { $c.Visible = $u.T -contains $t } }
            $table.ResumeLayout()
            $ok.Text = @{ upscale = 'Upscale'; convert = 'Convert'; denoise = 'Denoise' }[$t]
        }.GetNewClosure()
        $taskBox.Add_SelectedIndexChanged($sync); & $sync
    }
    if ($steadyOnly.Count) {
        $syncSteady = {
            $show = (-not $formatBox -or @('webp', 'mp4', 'webm') -contains ([string]$formatBox.SelectedItem).Split(' ')[0]) -and
                (-not $qualityBox -or -not ([string]$qualityBox.SelectedItem).StartsWith('100'))
            $table.SuspendLayout()
            foreach ($u in $steadyOnly) { $u.Visible = $show }
            $table.ResumeLayout()
        }.GetNewClosure()
        if ($formatBox) { $formatBox.Add_SelectedIndexChanged($syncSteady) }
        if ($qualityBox) { $qualityBox.Add_SelectedIndexChanged($syncSteady) }
        & $syncSteady
    }
    try {
        if ($form.ShowDialog() -ne 'OK') { return $null }
        $answers = New-Object Collections.Generic.List[object]
        foreach ($c in $controls) {
            if ($c -is [Windows.Forms.ComboBox]) { $answers.Add($c.SelectedIndex) } else { $answers.Add($c.Text) }
        }
        return , $answers.ToArray()
    } finally { $form.Dispose() }
}

# --- Progress ----------------------------------------------------------------------------
# Upscayl only reports progress per image, so progress comes from counting finished frames.
# It is shown in a window with a Cancel button when started from the shortcuts (-Dialogs),
# and with PowerShell's progress bar otherwise.
$script:ProgressWindow = $null
$script:Cancelled = $false
$script:ProgressShown = ''
$script:UpClock = $null
function Open-ProgressWindow([string]$Name) {
    Use-Forms
    $f = New-Object Windows.Forms.Form
    $f.Text = $Title; $f.FormBorderStyle = 'FixedDialog'; $f.StartPosition = 'CenterScreen'
    $f.MaximizeBox = $false; $f.MinimizeBox = $true; $f.ClientSize = New-Object Drawing.Size(440, 132)
    $f.Font = New-Object Drawing.Font('Segoe UI', 9)
    $file = New-Object Windows.Forms.Label
    $file.Text = $Name; $file.AutoEllipsis = $true; $file.UseMnemonic = $false
    $file.Location = New-Object Drawing.Point(12, 12); $file.Size = New-Object Drawing.Size(416, 18)
    $status = New-Object Windows.Forms.Label
    $status.Text = 'Starting...'; $status.UseMnemonic = $false
    $status.Location = New-Object Drawing.Point(12, 34); $status.Size = New-Object Drawing.Size(416, 18)
    $bar = New-Object Windows.Forms.ProgressBar
    $bar.Location = New-Object Drawing.Point(12, 58); $bar.Size = New-Object Drawing.Size(416, 22); $bar.Maximum = 100
    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = 'Cancel'; $cancel.Location = New-Object Drawing.Point(353, 94)
    $cancel.Add_Click({ $script:Cancelled = $true })
    # Closing the window also cancels, unless the script closes it
    $f.Add_FormClosing({ param($s, $e) if (-not $script:ProgressWindow.Done) { $script:Cancelled = $true; $e.Cancel = $true } })
    $f.Controls.AddRange(@($file, $status, $bar, $cancel))
    $script:ProgressWindow = @{ Form = $f; Bar = $bar; Status = $status; Done = $false }
    $f.Show(); [Windows.Forms.Application]::DoEvents()
}
function Close-Progress {
    if ($script:ProgressWindow) {
        $script:ProgressWindow.Done = $true
        $script:ProgressWindow.Form.Close(); $script:ProgressWindow.Form.Dispose()
        $script:ProgressWindow = $null
    } else {
        Write-Progress -Activity $Title -Completed
    }
}
function Format-Time([long]$Sec) {
    if ($Sec -ge 3600) { return '{0}:{1:D2}:{2:D2}' -f [long][math]::Floor($Sec / 3600), [long]([math]::Floor($Sec / 60) % 60), ($Sec % 60) }
    '{0}:{1:D2}' -f [long][math]::Floor($Sec / 60), ($Sec % 60)
}
# $Eta estimates the time left from the upscaling speed (it starts at 3% and takes most of the time)
function Show-Progress([int]$Percent, [string]$Text, [bool]$Eta) {
    if ($Percent -gt 99) { $Percent = 99 }
    $left = ''
    if ($Eta -and $script:UpClock -and $Percent -gt 4 -and $script:UpClock.Elapsed.TotalSeconds -ge 3) {
        $left = 'about ' + (Format-Time ([long]($script:UpClock.Elapsed.TotalSeconds * (100 - $Percent) / ($Percent - 3)) + 1)) + ' left'
    }
    $key = "$Percent $Text $left"
    if ($key -eq $script:ProgressShown) { return }
    $script:ProgressShown = $key
    if ($script:ProgressWindow) {
        $script:ProgressWindow.Bar.Value = $Percent
        $script:ProgressWindow.Status.Text = $(if ($left) { "$Text - $left" } else { $Text })
        [Windows.Forms.Application]::DoEvents()
    } else {
        Write-Progress -Activity $Title -Status $(if ($left) { "$Text, $left" } else { $Text }) -PercentComplete $Percent
    }
}
# Maps a count of finished frames (files in Dir, or ffmpeg's frame= lines in ProgressFile)
# onto From..To percent. Eta: 'eta', 'eta-started' (once the count moves) or ''.
function New-Watch([int]$From, [int]$To, [string]$Text, [long]$Total, [string]$Dir, [string]$ProgressFile, [string]$Eta = '') {
    @{ From = $From; To = $To; Text = $Text; Total = [math]::Max($Total, 1); Dir = $Dir; ProgressFile = $ProgressFile; Eta = $Eta }
}
function Update-Watch([hashtable]$W) {
    $n = 0L
    try {
        if ($W.Dir) { $n = @([IO.Directory]::GetFiles($W.Dir)).Count }
        elseif (Test-Path -LiteralPath $W.ProgressFile) {
            $fs = New-Object IO.FileStream($W.ProgressFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
            $sr = New-Object IO.StreamReader($fs)
            try { $m = [regex]::Matches($sr.ReadToEnd(), '(?m)^frame=(\d+)') } finally { $sr.Dispose() }
            if ($m.Count) { $n = [long]$m[$m.Count - 1].Groups[1].Value }
        }
    } catch { }
    if ($n -gt $W.Total) { $n = $W.Total }
    $eta = $W.Eta -eq 'eta' -or ($W.Eta -eq 'eta-started' -and $n -gt 0)
    Show-Progress ([int]($W.From + ($W.To - $W.From) * $n / $W.Total)) ($W.Text -f $n, $W.Total) $eta
}

# --- Locate ffmpeg ---------------------------------------------------------------------
function Find-Program([string]$Name, [string[]]$Dirs) {
    foreach ($d in $Dirs) {
        if (-not $d) { continue }
        foreach ($n in "$Name.exe", $Name) {
            $p = Join-Path $d $n
            if (Test-Path -LiteralPath $p -PathType Leaf) { return (Resolve-Path -LiteralPath $p).ProviderPath }
        }
    }
    $c = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    return $null
}
function Find-FFmpeg {
    $dirs = @($BundleBin, $PSScriptRoot)
    if ($OnWindows) {
        $dirs += "$env:LOCALAPPDATA\Microsoft\WinGet\Links"
        $dirs += @(Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\*FFmpeg*\*\bin" -Directory -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | ForEach-Object { $_.FullName })
        $dirs += "$env:USERPROFILE\scoop\shims", "$env:ProgramData\chocolatey\bin", "$env:SystemDrive\ffmpeg\bin",
            "$env:ProgramFiles\ffmpeg\bin"
    }
    $ff = Find-Program 'ffmpeg' $dirs
    if (-not $ff) { return $null, $null }
    $probe = Find-Program 'ffprobe' (@(Split-Path $ff) + $dirs)
    return $ff, $probe
}

# --- Locate Upscayl --------------------------------------------------------------------
# upscayl-bin is Upscayl's command-line upscaler; its -z (model scale) option tells it
# apart from other Real-ESRGAN builds with a similar interface.
function Test-Upscayl([string]$Exe) {
    if (-not $Exe -or -not (Test-Path -LiteralPath $Exe -PathType Leaf)) { return $false }
    if ((Split-Path $Exe -Leaf) -eq 'Upscayl.exe') { return $false }   # the app itself
    $r = Invoke-Tool $Exe @('-h') -Capture -TimeoutSec 10
    return ($r.Out + $r.Err) -like '*-z model-scale*'
}
function Get-UpscaylInstallDirs {
    if (-not $OnWindows) { return @() }
    $keys = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $dirs = @(Get-ItemProperty $keys -ErrorAction SilentlyContinue |
        Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -like 'Upscayl*' -and $_.PSObject.Properties['InstallLocation'] } |
        ForEach-Object { $_.InstallLocation.Trim('"') })
    $dirs + @("$env:ProgramFiles\Upscayl", "$env:LOCALAPPDATA\Programs\Upscayl", "${env:ProgramFiles(x86)}\Upscayl",
        "$env:USERPROFILE\scoop\apps\upscayl\current")
}
# The bundled upscayl-bin comes first, unless -Installed is given
function Find-Upscayl([switch]$Installed) {
    if ($env:UPSCAYL_BIN -and -not $Installed) {
        if (Test-Upscayl $env:UPSCAYL_BIN) { return (Resolve-Path -LiteralPath $env:UPSCAYL_BIN).ProviderPath }
        return $null
    }
    $candidates = @()
    if (-not $Installed) {
        $candidates += (Join-Path $BundleBin 'upscayl-bin.exe'), (Join-Path $BundleBin 'upscayl-bin')
        # Report a missing vulkan-1.dll through the exit code instead of a Windows error box
        if ($OnWindows -and -not ('UpscaleGif.ErrorMode' -as [type])) {
            try {
                Add-Type -Namespace UpscaleGif -Name ErrorMode -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetErrorMode(uint mode);'
                [void][UpscaleGif.ErrorMode]::SetErrorMode(1)   # SEM_FAILCRITICALERRORS, inherited by child processes
            } catch { }
        }
    }
    $candidates += @(Get-Command upscayl-bin, upscayl-ncnn -CommandType Application -ErrorAction SilentlyContinue |
        ForEach-Object { $_.Source })
    $candidates += @(Get-UpscaylInstallDirs | Where-Object { $_ } | ForEach-Object { Join-Path $_ 'resources\bin\upscayl-bin.exe' })
    foreach ($c in $candidates) { if (Test-Upscayl $c) { return (Resolve-Path -LiteralPath $c).ProviderPath } }
    return $null
}
# Models live beside the binary in every Upscayl layout (bin\ and models\ share a parent)
function Find-Models([string]$Exe) {
    if ($env:UPSCAYL_MODELS) { return $env:UPSCAYL_MODELS }
    $base = Split-Path $Exe
    foreach ($d in (Join-Path $base '../models'), (Join-Path $base 'models'), (Join-Path $base '../resources/models')) {
        if (@(Get-ChildItem -LiteralPath $d -Filter '*.param' -File -ErrorAction SilentlyContinue).Count) {
            return (Resolve-Path -LiteralPath $d).ProviderPath
        }
    }
    return $null
}

# --- Upscayl's own settings --------------------------------------------------------------
# The Upscayl app keeps its settings in Chromium localStorage, a LevelDB database whose
# table files are snappy-compressed. Read() returns the newest value of each requested key
# across the write-ahead log and table files ("" if unset). C# 5, for Windows PowerShell.
# Finds the pixel grid of pixel art that was already enlarged by 2.2x or more, possibly by
# an uneven factor such as 3.5x (pixels then alternate between 3 and 4 wide, with blurred
# edges). The colour change between neighbouring columns and rows peaks on the grid lines,
# so the grid is the strongest repeating pattern in those changes (a Fourier scan).
$PixelGridCode = @'
using System;
public static class UpscaleGifPixelGrid {
    // rgb: frames of w x h RGB24. Returns { sizeX, sizeY, offsetX, offsetY } or null.
    public static double[] Detect(byte[] rgb, int w, int h) {
        int frame = w * h * 3, frames = rgb.Length / frame;
        if (frames == 0 || w < 8 || h < 8) return null;
        double[] ex = new double[w], ey = new double[h];
        for (int f = 0; f < frames; f++) {
            int b = f * frame;
            for (int y = 0; y < h; y++) {
                for (int x = 0; x < w; x++) {
                    int i = b + (y * w + x) * 3;
                    if (x > 0) ex[x] += Math.Abs(rgb[i] - rgb[i - 3]) + Math.Abs(rgb[i + 1] - rgb[i - 2]) + Math.Abs(rgb[i + 2] - rgb[i - 1]);
                    if (y > 0) { int j = i - w * 3; ey[y] += Math.Abs(rgb[i] - rgb[j]) + Math.Abs(rgb[i + 1] - rgb[j + 1]) + Math.Abs(rgb[i + 2] - rgb[j + 2]); }
                }
            }
        }
        double[] gx = Grid(ex, 220, 1600), gy = Grid(ey, 220, 1600);
        if (gx == null || gy == null) return null;
        Fit(ex, gx); Fit(ey, gy);
        if (gx[1] < 0.3 || gy[1] < 0.3 || Math.Abs(gx[0] - gy[0]) > 0.05 * gx[0]) return null;
        // Enlarged, not drawn on a regular layout (a font or tile sheet at its own size): in the
        // first frame, of the cells with an edge along their sides (over 60, the sum of the RGB
        // differences), at least 4 and 30% are clean inside (no edge stronger than half of the
        // strongest along their sides). Enlarged art has 35% or more even when blurred or with a
        // layer on another grid; art at its own size has 20% or less.
        int[] kx = new int[w], ky = new int[h];
        for (int x = 0; x < w; x++) kx[x] = (int)((x + 0.5 - gx[2]) / gx[0] + 1000);
        for (int y = 0; y < h; y++) ky[y] = (int)((y + 0.5 - gy[2]) / gy[0] + 1000);
        var inner = new System.Collections.Generic.Dictionary<long, int>();
        var border = new System.Collections.Generic.Dictionary<long, int>();
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            long k = (long)ky[y] * 100000 + kx[x]; int i = (y * w + x) * 3;
            if (x > 0) {
                int d = Math.Abs(rgb[i] - rgb[i - 3]) + Math.Abs(rgb[i + 1] - rgb[i - 2]) + Math.Abs(rgb[i + 2] - rgb[i - 1]);
                Max(kx[x] == kx[x - 1] ? inner : border, k, d);
            }
            if (y > 0) {
                int j = i - w * 3;
                int d = Math.Abs(rgb[i] - rgb[j]) + Math.Abs(rgb[i + 1] - rgb[j + 1]) + Math.Abs(rgb[i + 2] - rgb[j + 2]);
                Max(ky[y] == ky[y - 1] ? inner : border, k, d);
            }
        }
        int na = 0, nc = 0;
        foreach (var e in border) if (e.Value > 60) { na++; int v; inner.TryGetValue(e.Key, out v); if (v <= 0.5 * e.Value) nc++; }
        if (nc < 4 || nc < 0.3 * na) return null;
        return new double[] { gx[0], gy[0], gx[2], gy[2] };
    }
    static void Max(System.Collections.Generic.Dictionary<long, int> m, long k, int d) { int v; if (!m.TryGetValue(k, out v) || d > v) m[k] = d; }
    // The grid g of Grid fitted to the edges near its lines (within 0.4 of a cell, weighted by
    // their strength), by least squares: the peak of the profile is only as exact as a small
    // picture allows, and an error of 0.5% adds up to a cell across 100. Kept if it moves the
    // size by no more than 2%.
    public static void Fit(double[] e, double[] g) {
        double p = g[0], f = g[2];
        for (int it = 0; it < 3; it++) {
            double sw = 0, sk = 0, skk = 0, si = 0, sik = 0;
            for (int i = 1; i < e.Length; i++) {
                if (e[i] <= 0) continue;
                int k = (int)((i - f) / p + 1000.5) - 1000; double r = i - f - k * p;
                if (r > 0.4 * p || r < -0.4 * p) continue;
                sw += e[i]; sk += e[i] * k; skk += e[i] * k * k; si += e[i] * i; sik += e[i] * i * k;
            }
            double d = sw * skk - sk * sk; if (sw <= 0 || d <= 0) return;
            double q = (sw * sik - sk * si) / d; if (q > 1.02 * g[0] || q < 0.98 * g[0]) return;
            f = (si - q * sk) / sw; p = q;
        }
        g[0] = p; g[2] = f - Math.Truncate(f / p) * p; if (g[2] < 0) g[2] += p;
    }
    // Is a strip at the picture edge (pixels 0 to e, not included) as good as a cell of p: as
    // many pixels as a cell can show (a cell of 2.5 px shows 2 or 3), or 80% of one?
    public static bool Edge(double e, double p) {
        double n = Math.Ceiling(e - 0.5); if (n < 0) n = 0;
        double k = Math.Ceiling(0.8 * p - 0.01); if (Math.Floor(p) < k) k = Math.Floor(p);
        return n >= k;
    }
    // Cells of p across n pixels from f: a last one counts if it is as good as a cell (Edge)
    public static long Count(double n, double f, double p) {
        long c = (long)((n - f) / p); double b = Math.Ceiling(f + c * p - 0.5);
        double k = Math.Ceiling(0.8 * p - 0.01); if (Math.Floor(p) < k) k = Math.Floor(p);
        return c + (n - b >= k ? 1 : 0);
    }
    // { size, strength, offset } of the strongest grid of lo/100 to hi/100 px in an edge profile
    public static double[] Grid(double[] e, int lo, int hi) {
        int n = e.Length; double tot = 0;
        for (int i = 1; i < n; i++) tot += e[i];
        if (tot == 0) return null;
        double[] s = new double[hi + 1]; double best = 0; int bp = 0;
        for (int p = lo; p <= hi; p++) {
            s[p] = Strength(e, p / 100.0, 0, tot)[0];
            if (s[p] > best) { best = s[p]; bp = p; }
        }
        // A grid of size P also shows at P/2, P/3: prefer a multiple that is nearly as strong
        for (int k = 2; k * bp <= hi; k++) if (s[k * bp] >= 0.9 * best) { bp = k * bp; best = s[bp]; }
        // Refine to 0.001 px (0.01 adds up to a pixel across the picture), measuring the offset
        // from the middle, where an error in the size matters least
        int c = n / 2; double fine = 0, fp = 0, fph = 0;
        for (int p = bp * 10 - 10; p <= bp * 10 + 10; p++) {
            double[] r = Strength(e, p / 1000.0, c, tot);
            if (r[0] > fine) { fine = r[0]; fp = p / 1000.0; fph = r[1] + c; }
        }
        double off = fph - Math.Floor(fph / fp) * fp;
        return new double[] { fp, fine, off };
    }
    static double[] Strength(double[] e, double P, int c, double tot) {
        double re = 0, im = 0;
        for (int i = 1; i < e.Length; i++) { double a = 2 * Math.PI * (i - c) / P; re += e[i] * Math.Cos(a); im += e[i] * Math.Sin(a); }
        return new double[] { Math.Sqrt(re * re + im * im) / tot, Math.Atan2(im, re) / (2 * Math.PI) * P };
    }
}
// Restores enlarged pixel art to its original pixels (the same as the Linux version). Each
// grid cell becomes one pixel: the colour most common in the cell's middle (away from its
// edges, where the enlargement blurred the colours), with nearly identical colours counted as
// one. Some animations also have a layer on a grid of its own, such as text added at another
// size: Learn finds it from the cells the main grid explains badly, and where it fits clearly
// better it is restored on that grid as a second layer. Frames stream from one ffmpeg to
// others on a background thread.
public class UpscaleGifGridRestore {
    int w, h, bw, bh; double P, Q, fx, fy;
    int[] cx, cy, rx, ry, xs, xe, ys, ye;
    // The second grid
    bool ov; double P2, Q2, gx, gy; int ow, oh;
    int[] ocx, ocy, oxs, oxe, oys, oye, oc0, oc1, or0, or1;
    // The third grid (a speech bubble's outline)
    bool ov3; double P3, Q3, hx, hy; int ow3, oh3;
    System.Collections.Generic.Dictionary<uint, uint> to = new System.Collections.Generic.Dictionary<uint, uint>();
    System.Collections.Generic.Dictionary<uint, long> tot = new System.Collections.Generic.Dictionary<uint, long>();
    System.Diagnostics.Process dec, enc, enc2, enc3; System.Threading.Thread thread;
    public volatile bool Done; public string Error;
    // From Learn: the second grid { size x, size y, offset x, offset y, strength x, strength y } or null
    public double[] Layer;
    // From LearnFrame: the third grid { size x, size y, offset x, offset y } or null
    public double[] Frame;

    public UpscaleGifGridRestore(int w, int h, double P, double Q, double fx, double fy, int bw, int bh) {
        this.w = w; this.h = h; this.bw = bw; this.bh = bh; this.P = P; this.Q = Q; this.fx = fx; this.fy = fy;
        cx = new int[w]; rx = new int[w]; cy = new int[h]; ry = new int[h];
        xs = Fill(bw, -1); xe = Fill(bw, -1); ys = Fill(bh, -1); ye = Fill(bh, -1);
        for (int x = 0; x < w; x++) { double t = (x + 0.5 - fx) / P; int k = (int)t; double f = t - k;
            rx[x] = (t >= 0 && k < bw) ? k : -1; cx[x] = (rx[x] >= 0 && f > 0.2 && f < 0.8) ? k : -1;
            if (rx[x] >= 0) { if (xs[k] < 0) xs[k] = x; xe[k] = x; } }
        for (int y = 0; y < h; y++) { double t = (y + 0.5 - fy) / Q; int k = (int)t; double f = t - k;
            ry[y] = (t >= 0 && k < bh) ? k : -1; cy[y] = (ry[y] >= 0 && f > 0.2 && f < 0.8) ? k : -1;
            if (ry[y] >= 0) { if (ys[k] < 0) ys[k] = y; ye[k] = y; } }
    }
    static int[] Fill(int n, int v) { var a = new int[n]; for (int i = 0; i < n; i++) a[i] = v; return a; }
    static int Fl(double v) { return (int)Math.Floor(v); }

    public void SetLayer(double P2, double Q2, double gx, double gy, int ow, int oh) {
        ov = true; this.P2 = P2; this.Q2 = Q2; this.gx = gx; this.gy = gy; this.ow = ow; this.oh = oh;
        ocx = new int[w]; ocy = new int[h]; oxs = Fill(ow, -1); oxe = Fill(ow, -1); oys = Fill(oh, -1); oye = Fill(oh, -1);
        for (int x = 0; x < w; x++) { double t = (x + 0.5 - gx) / P2; int k = (int)t; double f = t - k;
            ocx[x] = (t >= 0 && k < ow && f > 0.2 && f < 0.8) ? k : -1;
            if (ocx[x] >= 0) { if (oxs[k] < 0) oxs[k] = x; oxe[k] = x; } }
        for (int y = 0; y < h; y++) { double t = (y + 0.5 - gy) / Q2; int k = (int)t; double f = t - k;
            ocy[y] = (t >= 0 && k < oh && f > 0.2 && f < 0.8) ? k : -1;
            if (ocy[y] >= 0) { if (oys[k] < 0) oys[k] = y; oye[k] = y; } }
        // The main cells that each second-grid column and row overlaps
        oc0 = new int[ow]; oc1 = new int[ow]; or0 = new int[oh]; or1 = new int[oh];
        for (int k = 0; k < ow; k++) { oc0[k] = Fl((gx + k * P2 - fx) / P); oc1[k] = Fl((gx + (k + 1) * P2 - fx) / P - 0.000001); }
        for (int k = 0; k < oh; k++) { or0[k] = Fl((gy + k * Q2 - fy) / Q); or1[k] = Fl((gy + (k + 1) * Q2 - fy) / Q - 0.000001); }
    }
    public void SetFrame(double P3, double Q3, double hx, double hy, int ow3, int oh3) {
        ov3 = true; this.P3 = P3; this.Q3 = Q3; this.hx = hx; this.hy = hy; this.ow3 = ow3; this.oh3 = oh3;
    }

    static uint Px(byte[] b, int i) { return ((uint)b[i] << 24) | ((uint)b[i + 1] << 16) | ((uint)b[i + 2] << 8) | b[i + 3]; }
    static int Dist(uint a, uint b) {
        int s = 0;
        for (int sh = 24; sh >= 8; sh -= 8) s += Math.Abs((int)((a >> sh) & 255) - (int)((b >> sh) & 255));
        return s;
    }
    uint Map(uint c) { uint m; return to.TryGetValue(c, out m) ? m : c; }
    long Tot(uint c) { long t; return tot.TryGetValue(c, out t) ? t : 0; }
    // Is colour a a better choice than b: more common here, then overall, then the lower value
    bool Better(uint a, int na, uint b, int nb) {
        if (na != nb) return na > nb;
        long ta = Tot(a), tb = Tot(b);
        return ta != tb ? ta > tb : a < b;
    }
    uint Pick(System.Collections.Generic.Dictionary<uint, int> cnt, out bool any) {
        uint b = 0; int bn = 0; any = false;
        foreach (var e in cnt) if (!any || Better(e.Key, e.Value, b, bn)) { b = e.Key; bn = e.Value; any = true; }
        return b;
    }
    static int Key(int r, int c) { return r * 65536 + c; }

    // One frame: the main colours (B) and badly explained cells (bad: a quarter or more of the
    // middle far from the main colour); px gets the frame's colours, mapped when restoring
    uint[] B; bool[] bad; uint[] px;
    void Cells(byte[] f, int b, bool map, System.Collections.Generic.Dictionary<uint, long> n, bool steady) {
        B = new uint[bw * bh]; bad = new bool[bw * bh]; px = new uint[w * h];
        for (int i = 0; i < w * h; i++) { uint c = Px(f, b + i * 4); px[i] = map ? Map(c) : c; }
        var cnt = new System.Collections.Generic.Dictionary<uint, int>[bw];
        for (int k = 0; k < bw; k++) cnt[k] = new System.Collections.Generic.Dictionary<uint, int>();
        var look = new System.Collections.Generic.List<uint>[bw];
        for (int k = 0; k < bw; k++) look[k] = new System.Collections.Generic.List<uint>();
        for (int r = 0; r < bh; r++) {
            for (int y = ys[r]; y >= 0 && y <= ye[r]; y++) {
                if (cy[y] < 0) continue;
                for (int x = 0; x < w; x++) {
                    if (cx[x] < 0) continue;
                    uint c = px[y * w + x];
                    if (steady) look[cx[x]].Add(Px(f, b + (y * w + x) * 4));
                    int m; cnt[cx[x]].TryGetValue(c, out m); cnt[cx[x]][c] = m + 1;
                    if (n != null) { long v; n.TryGetValue(c, out v); n[c] = v + 1; }
                }
            }
            for (int k = 0; k < bw; k++) {
                bool any; uint best = Pick(cnt[k], out any);
                if (steady) { best = Group(cnt[k], best); best = Thin(r, k, cnt[k], best); best = Steady(r * bw + k, look[k].ToArray(), best, any, cnt[k].Count < 2); look[k].Clear(); }
                int all = 0, far = 0;
                foreach (var e in cnt[k]) { all += e.Value; if (Dist(e.Key, best) > 60) far += e.Value; }
                B[r * bw + k] = best; bad[r * bw + k] = all > 0 && (double)far / all >= 0.25;
                if (n != null && cnt[k].Count > 0) { ncell++; if (cnt[k].Count == 1) nuni++; }
                cnt[k].Clear();
            }
        }
    }
    // Shades within 30 of each other vote together: noise can split one colour into two shades
    // (or tint it, under a shadow) and let a colour with fewer pixels win. Ties go as in
    // Better: to the colour more common overall.
    uint Group(System.Collections.Generic.Dictionary<uint, int> cnt, uint best) {
        if (cnt.Count < 2) return best;
        bool any = false; uint bc = 0; int bg = 0;
        foreach (var c in cnt.Keys) {
            int g = 0; foreach (var e in cnt) if (NearC(e.Key, c)) g += e.Value;
            if (!any || Better(c, g, bc, bg)) { any = true; bc = c; bg = g; }
        }
        return bc;
    }
    // A thin line, blurred: in a source that was blurred, a line narrower than a cell (such as
    // an outline) can come out as one pixel of its colour with blends of it and the colours
    // beside it on both sides, which then outnumber it in the middle of the cell. So when the
    // colour most common there (wc) is such a blend, of a colour a in the middle and a colour
    // b just around the cell, and the cell has pixels of a with blends of a and b on both
    // sides (across or down), the blends count as a; a then becomes the colour of the cell if
    // it has more of them than the blend had (with its near shades). a must make up a quarter
    // of the middle (with its near shades), so that a speck of noise is no line. (Of several,
    // the a with most.)
    uint Thin(int r, int k, System.Collections.Generic.Dictionary<uint, int> cnt, uint wc) {
        if (cnt.Count < 2) return wc;
        int n = 0; foreach (var e in cnt) n += e.Value;
        var na = new System.Collections.Generic.Dictionary<uint, int>();
        foreach (var a in cnt.Keys) { int m = 0; foreach (var e in cnt) if (NearC(e.Key, a)) m += e.Value; na[a] = m; }
        bool cand = false;
        foreach (var a in cnt.Keys) if (a != wc && !NearC(wc, a) && 4 * na[a] >= n) { cand = true; break; }
        if (!cand) return wc;
        int x0 = xs[k], x1 = xe[k], y0 = ys[r], y1 = ye[r];
        var ring = new System.Collections.Generic.HashSet<uint>();
        for (int y = y0 - 1; y <= y1 + 1; y++) if (y >= 0 && y < h)
            for (int x = x0 - 1; x <= x1 + 1; x++) if (x >= 0 && x < w && (y < y0 || y > y1 || x < x0 || x > x1)) ring.Add(px[y * w + x]);
        bool found = false; uint ba = 0; int bb = 0;
        foreach (var a in cnt.Keys) {
            if (a == wc || NearC(wc, a) || 4 * na[a] < n) continue;
            int bv = 0;
            foreach (var b in ring) {
                if (b == a || !BlendC(wc, a, b) || !Sides(a, b, x0, x1, y0, y1)) continue;
                int va = 0; foreach (var e in cnt) if (NearC(e.Key, a) || BlendC(e.Key, a, b)) va += e.Value;
                if (va > bv) bv = va;
            }
            if (bv > na[wc] && (!found || Better(a, bv, ba, bb))) { found = true; ba = a; bb = bv; }
        }
        return found ? ba : wc;
    }
    // Is colour c within 30 of a (and as transparent)?
    static bool NearC(uint c, uint a) { return (c & 255) == (a & 255) && Dist(c, a) <= 30; }
    // Is colour c a blend of a and b (a fifth to four fifths of the way, within 24 of the line
    // between them), with a and b at least 60 apart?
    System.Collections.Generic.Dictionary<System.Tuple<uint, uint, uint>, bool> blendCache = new System.Collections.Generic.Dictionary<System.Tuple<uint, uint, uint>, bool>();
    bool BlendC(uint c, uint a, uint b) {
        var key = System.Tuple.Create(c, a, b); bool v;
        if (blendCache.TryGetValue(key, out v)) return v;
        v = false;
        if (c != a && !NearC(c, a) && (c & 255) == (a & 255) && (b & 255) == (a & 255)) {
            int n = 0, d = 0;
            for (int sh = 24; sh >= 8; sh -= 8) {
                int u = (int)((c >> sh) & 255) - (int)((a >> sh) & 255), q = (int)((b >> sh) & 255) - (int)((a >> sh) & 255);
                n += q * q; d += u * q;
            }
            if (n >= 1200) {
                double t = (double)d / n;
                if (!(t < 0.2 || t > 0.8)) {
                    double e = 0;
                    for (int sh = 24; sh >= 8; sh -= 8) {
                        double u = (int)((c >> sh) & 255) - (int)((a >> sh) & 255) - t * ((int)((b >> sh) & 255) - (int)((a >> sh) & 255));
                        e += u < 0 ? -u : u;
                    }
                    v = e <= 24;
                }
            }
        }
        blendCache[key] = v; return v;
    }
    // Does a row or column of the cell have pixels near a with blends of a and b before and after?
    bool Sides(uint a, uint b, int x0, int x1, int y0, int y1) {
        var sb = new System.Text.StringBuilder();
        for (int y = y0; y <= y1; y++) { sb.Clear(); for (int x = x0; x <= x1; x++) sb.Append(Mark(px[y * w + x], a, b)); if (Around(sb.ToString())) return true; }
        for (int x = x0; x <= x1; x++) { sb.Clear(); for (int y = y0; y <= y1; y++) sb.Append(Mark(px[y * w + x], a, b)); if (Around(sb.ToString())) return true; }
        return false;
    }
    char Mark(uint c, uint a, uint b) { return NearC(c, a) ? 'a' : BlendC(c, a, b) ? 'b' : '.'; }
    static bool Around(string s) {
        int p = s.IndexOf('a'); if (p < 0 || s.IndexOf('b', 0, p) < 0) return false;
        int q = s.LastIndexOf('a'); return s.IndexOf('b', q + 1) >= 0;
    }
    // Keeps a cell steady from frame to frame. GIFs re-quantised frame by frame scatter the
    // same colour over shades up to about 60 apart (the sum of the RGB differences), which can
    // tip a near tie in the middle of a cell either way, or move a whole area to a slightly
    // different shade from one pose to the next. So when its middle (the pixels as read, s)
    // looks like one it had before (each pixel within 60 of it), it keeps the colour picked
    // then if the average colour moved 18 or less (noise scatters pixels but hardly moves the
    // average; a real change, a fade too, moves it), or, in a cell that shows noise, 30 or
    // less with the new pick within 36 of the old colour (a slightly different shade, where a
    // shadow or a real change moves colours further), if the old colour was picked for the cell
    // in at least two frames (not a passing pick, such as one in a fade). Its last 16 looks are tried, the one
    // used most recently first, so that the poses of an animation agree. A middle that is all
    // one colour (as learned) holds only a near shade of it (within 30), else takes it.
    System.Collections.Generic.List<uint[]>[] looks;
    System.Collections.Generic.List<uint>[] lookCols;
    bool[] noisyCell;
    // How often each colour was picked for each cell (PC in the awk version)
    System.Collections.Generic.Dictionary<uint, int>[] picks;
    uint Steady(int cell, uint[] s, uint best, bool any, bool single) {
        if (looks == null) {
            looks = new System.Collections.Generic.List<uint[]>[bw * bh]; lookCols = new System.Collections.Generic.List<uint>[bw * bh];
            noisyCell = new bool[bw * bh]; picks = new System.Collections.Generic.Dictionary<uint, int>[bw * bh];
            for (int i = 0; i < bw * bh; i++) { looks[i] = new System.Collections.Generic.List<uint[]>(); lookCols[i] = new System.Collections.Generic.List<uint>(); picks[i] = new System.Collections.Generic.Dictionary<uint, int>(); }
        }
        var L = looks[cell]; var C = lookCols[cell]; var PC = picks[cell]; int b = -1;
        if (any) { int pc; PC.TryGetValue(best, out pc); PC[best] = pc + 1; }
        if (!noisyCell[cell] && (L.Count == 0 || !Same(s, L[L.Count - 1])) && Noisy(s)) noisyCell[cell] = true;
        for (int i = L.Count - 1; i >= 0; i--) {
            uint[] m = L[i]; if (m.Length != s.Length) continue;
            if (Same(m, s)) { b = i; break; }
            int d0 = 0, d1 = 0, d2 = 0; bool ok = true;
            for (int j = 0; j < s.Length && ok; j++) {
                if ((m[j] & 255) != (s[j] & 255)) { ok = false; break; }
                int u0 = (int)(s[j] >> 24) - (int)(m[j] >> 24), u1 = (int)((s[j] >> 16) & 255) - (int)((m[j] >> 16) & 255), u2 = (int)((s[j] >> 8) & 255) - (int)((m[j] >> 8) & 255);
                d0 += u0; d1 += u1; d2 += u2;
                if (Math.Abs(u0) + Math.Abs(u1) + Math.Abs(u2) > 60) ok = false;
            }
            if (!ok) continue;
            double e = (double)(Math.Abs(d0) + Math.Abs(d1) + Math.Abs(d2)) / s.Length;
            int held; PC.TryGetValue(C[i], out held);
            if (e <= 18 || (e <= 30 && noisyCell[cell] && held >= 2 && Dist(C[i], best) <= 36)) { b = i; break; }
        }
        // (a middle all of one colour, more than 30 from the colour held, is no near tie: it
        // keeps that colour, which with its look replaces those of the look it matched, such
        // as a stray pick in a fade)
        if (b >= 0 && single && Dist(C[b], best) > 30) { L[b] = s; C[b] = best; }
        if (b >= 0) {
            // (moved to the front: used most recently)
            uint[] m = L[b]; uint c = C[b];
            L.RemoveAt(b); C.RemoveAt(b); L.Add(m); C.Add(c);
            return c;
        }
        if (any && s.Length > 0) {
            L.Add(s); C.Add(best);
            if (L.Count > 16) { L.RemoveAt(0); C.RemoveAt(0); }
        }
        return best;
    }
    static bool Same(uint[] a, uint[] b) {
        if (a.Length != b.Length) return false;
        for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
        return true;
    }
    // Does look s show noise: two different shades within 30 of each other in it?
    static bool Noisy(uint[] s) {
        for (int i = 0; i < s.Length; i++) for (int j = i + 1; j < s.Length; j++)
            if (s[i] != s[j] && (s[i] & 255) == (s[j] & 255) && Dist(s[i], s[j]) <= 30) return true;
        return false;
    }
    int Near(System.Collections.Generic.HashSet<int> S, int r, int c) {
        int m = 0;
        for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) if ((i != 0 || j != 0) && S.Contains(Key(r + j, c + i))) m++;
        return m;
    }
    System.Collections.Generic.HashSet<int> BadSet() {
        var S = new System.Collections.Generic.HashSet<int>();
        for (int r = 0; r < bh; r++) for (int c = 0; c < bw; c++) if (bad[r * bw + c]) S.Add(Key(r, c));
        return S;
    }

    // Learns from some frames (RGBA): the colours, with nearly identical colours (RGB
    // differences adding up to 18 or less, same transparency) mapped to the most common of
    // them, and a second grid (Layer) from the edges inside clustered, badly explained cells
    // (cells whose middle is one exact colour, of all, for whether the source is clean)
    long ncell, nuni;
    public void Learn(byte[] rgba) {
        ncell = nuni = 0;
        var n = new System.Collections.Generic.Dictionary<uint, long>();
        double[] ex = new double[w], ey = new double[h]; long ncand = 0, frames = 0;
        int frame = w * h * 4;
        for (int b = 0; b + frame <= rgba.Length; b += frame) {
            Cells(rgba, b, false, n, false);
            var bs = BadSet();
            foreach (int key in bs) {
                int r = key / 65536, c = key % 65536;
                if (Near(bs, r, c) < 2) continue;
                ncand++;
                for (int y = ys[r]; y <= ye[r]; y++) for (int x = xs[c]; x <= xe[c]; x++) {
                    if (x > 0) ex[x] += Dist(px[y * w + x], px[y * w + x - 1]);
                    if (y > 0) ey[y] += Dist(px[y * w + x], px[(y - 1) * w + x]);
                }
            }
            frames++;
        }
        Layer = null;
        if (ncand >= 0.002 * frames * bw * bh) {
            double[] X = UpscaleGifPixelGrid.Grid(ex, 150, 1600);
            if (X != null) {
                double[] Y = UpscaleGifPixelGrid.Grid(ey, (int)(X[0] * 90), (int)(X[0] * 110));
                if (Y != null) {
                    double fx2 = X[2], fy2 = Y[2];
                    if (fx2 >= 0.8 * X[0]) fx2 -= X[0];
                    if (fy2 >= 0.8 * Y[0]) fy2 -= Y[0];
                    Layer = new double[] { X[0], Y[0], fx2, fy2, X[1], Y[1] };
                }
            }
        }
        var list = new System.Collections.Generic.List<System.Collections.Generic.KeyValuePair<uint, long>>(n);
        list.Sort(delegate(System.Collections.Generic.KeyValuePair<uint, long> a, System.Collections.Generic.KeyValuePair<uint, long> c) {
            int r = c.Value.CompareTo(a.Value); return r != 0 ? r : a.Key.CompareTo(c.Key);
        });
        var kept = new System.Collections.Generic.List<uint>();
        foreach (var e in list) {
            // Nearly identical shades (within 18) are one colour scattered by noise, unless the
            // source is clean (97% of the cell middles one exact colour): then they are colours
            uint into = 0; int bd = (ncell > 0 && nuni >= 0.97 * ncell) ? 0 : 19; bool found = false;
            foreach (uint k in kept) {
                if ((k & 255) != (e.Key & 255)) continue;
                int d = Dist(e.Key, k); if (d < bd) { bd = d; into = k; found = true; }
            }
            if (!found) { kept.Add(e.Key); into = e.Key; }
            to[e.Key] = into; tot[into] = Tot(into) + e.Value;
        }
    }

    // The second grid cell (i, j): the most common colour in its middle (any: false if none)
    System.Collections.Generic.Dictionary<int, uint> O = new System.Collections.Generic.Dictionary<int, uint>();
    System.Collections.Generic.HashSet<int> Onone = new System.Collections.Generic.HashSet<int>();
    uint OCell(int i, int j, out bool any) {
        int key = j * 65536 + i; uint v;
        if (O.TryGetValue(key, out v)) { any = true; return v; }
        if (Onone.Contains(key) || oxs[i] < 0 || oys[j] < 0) { Onone.Add(key); any = false; return 0; }
        var cc = new System.Collections.Generic.Dictionary<uint, int>();
        for (int y = oys[j]; y <= oye[j]; y++) for (int x = oxs[i]; x <= oxe[i]; x++) {
            uint c = px[y * w + x]; int m; cc.TryGetValue(c, out m); cc[c] = m + 1;
        }
        v = Pick(cc, out any);
        if (any) O[key] = v; else Onone.Add(key);
        return v;
    }
    // How far all the pixels of main cell (r, c) are from its colour (em) and from the second
    // grid cells over them (eo)
    System.Collections.Generic.Dictionary<int, long[]> E = new System.Collections.Generic.Dictionary<int, long[]>();
    void Errs(int r, int c, out long em, out long eo) {
        long[] v;
        if (E.TryGetValue(Key(r, c), out v)) { em = v[0]; eo = v[1]; return; }
        em = 0; eo = 0; uint bc = B[r * bw + c];
        for (int y = ys[r]; y <= ye[r]; y++) {
            int j = Fl((y + 0.5 - gy) / Q2);
            for (int x = xs[c]; x <= xe[c]; x++) {
                uint col = px[y * w + x]; em += Dist(col, bc);
                int i = Fl((x + 0.5 - gx) / P2); uint o = bc;
                if (i >= 0 && i < ow && j >= 0 && j < oh) { bool any; uint t = OCell(i, j, out any); if (any) o = t; }
                eo += Dist(col, o);
            }
        }
        E[Key(r, c)] = new long[] { em, eo };
    }
    bool Side(System.Collections.Generic.HashSet<int> U, int r, int c, int dr, int dc) {
        for (int d = 1; d <= 3; d++) if (U.Contains(Key(r + d * dr, c + d * dc))) return true;
        return false;
    }
    // Cell (i, j) of grid id, with its origin at X0, Y0 and cells pp by qq: the most common
    // colour in its middle (any: false if none)
    System.Collections.Generic.Dictionary<long, uint> GC = new System.Collections.Generic.Dictionary<long, uint>();
    System.Collections.Generic.HashSet<long> GCnone = new System.Collections.Generic.HashSet<long>();
    uint GCol(int id, double X0, double Y0, double pp, double qq, int i, int j, out bool any) {
        long key = ((long)id * 65536 + j) * 65536 + i; uint v;
        if (GC.TryGetValue(key, out v)) { any = true; return v; }
        if (GCnone.Contains(key)) { any = false; return 0; }
        int x0 = Fl(X0 + i * pp), x1 = Fl(X0 + (i + 1) * pp), y0 = Fl(Y0 + j * qq), y1 = Fl(Y0 + (j + 1) * qq);
        if (x0 < 0) x0 = 0; if (x1 >= w) x1 = w - 1; if (y0 < 0) y0 = 0; if (y1 >= h) y1 = h - 1;
        var cc = new System.Collections.Generic.Dictionary<uint, int>();
        for (int y = y0; y <= y1; y++) {
            double t = (y + 0.5 - Y0) / qq - j; if (t <= 0.2 || t >= 0.8) continue;
            for (int x = x0; x <= x1; x++) {
                t = (x + 0.5 - X0) / pp - i;
                if (t > 0.2 && t < 0.8) { uint c = px[y * w + x]; int m; cc.TryGetValue(c, out m); cc[c] = m + 1; }
            }
        }
        v = Pick(cc, out any);
        if (any) GC[key] = v; else GCnone.Add(key);
        return v;
    }
    // How far all the pixels of main cell (r, c) are from the cells of grid id (n by m of them)
    // over them
    long FErr(int id, double X0, double Y0, double pp, double qq, int n, int m, int r, int c) {
        long e = 0; uint bc = B[r * bw + c];
        for (int y = ys[r]; y <= ye[r]; y++) {
            int j = Fl((y + 0.5 - Y0) / qq);
            for (int x = xs[c]; x <= xe[c]; x++) {
                int i = Fl((x + 0.5 - X0) / pp); uint o = bc;
                if (i >= 0 && i < n && j >= 0 && j < m) { bool any; uint t = GCol(id, X0, Y0, pp, qq, i, j, out any); if (any) o = t; }
                e += Dist(px[y * w + x], o);
            }
        }
        return e;
    }
    // The main cells within 2 of the region U
    System.Collections.Generic.HashSet<int> Around(System.Collections.Generic.HashSet<int> U) { return Around(U, 2); }
    System.Collections.Generic.HashSet<int> Around(System.Collections.Generic.HashSet<int> U, int d) {
        var C = new System.Collections.Generic.HashSet<int>();
        foreach (int key in U) {
            int r0 = key / 65536, c0 = key % 65536;
            for (int i = -d; i <= d; i++) for (int j = -d; j <= d; j++) {
                int r = r0 + j, c = c0 + i;
                if (r >= 0 && r < bh && c >= 0 && c < bw) C.Add(Key(r, c));
            }
        }
        return C;
    }
    // Learning a third grid: the cells of the second grid 1, 1.5 or 2 times as big, moved by any
    // number of half pixels. Each is tried around the region of up to 3 frames (RGBA), adding
    // up for each cell how badly the best of the three grids explains it, and of the first
    // two. The best one (the first of equals) becomes Frame if it leaves the badly explained
    // colours at least 10% lower. Speech bubbles can have their frame drawn at another size
    // and position than their text.
    public void LearnFrame(byte[] rgba) {
        Frame = null;
        var G = new System.Collections.Generic.List<double[]>();
        for (int kk = 0; kk < 3; kk++) {
            double k = 1 + kk * 0.5, pp = k * P2, qq = k * Q2;
            for (int dx = 0; dx * 0.5 < pp; dx++) for (int dy = 0; dy * 0.5 < qq; dy++) {
                double X0 = gx + dx * 0.5; while (X0 >= 0.8 * pp) X0 -= pp;
                double Y0 = gy + dy * 0.5; while (Y0 >= 0.8 * qq) Y0 -= qq;
                G.Add(new double[] { pp, qq, X0, Y0, (int)((w - X0) / pp + 0.2), (int)((h - Y0) / qq + 0.2) });
            }
        }
        var FT = new long[G.Count]; long FB = 0; int fdone = 0, frame = w * h * 4;
        for (int b = 0; b + frame <= rgba.Length && fdone < 3; b += frame) {
            Cells(rgba, b, true, null, false); O.Clear(); Onone.Clear(); E.Clear(); GC.Clear(); GCnone.Clear();
            var U = Region();
            if (U.Count == 0) continue;
            var LC = new System.Collections.Generic.List<int>(); var LM = new System.Collections.Generic.List<long>();
            foreach (int key in Around(U)) {
                long em, eo; Errs(key / 65536, key % 65536, out em, out eo);
                long m = Math.Min(em, eo); if (m > 0) { LC.Add(key); LM.Add(m); FB += m; }
            }
            if (LC.Count == 0) continue;
            fdone++;
            for (int g = 0; g < G.Count; g++) {
                double[] d = G[g];
                for (int t = 0; t < LC.Count; t++) {
                    long e = FErr(g + 1, d[2], d[3], d[0], d[1], (int)d[4], (int)d[5], LC[t] / 65536, LC[t] % 65536);
                    FT[g] += Math.Min(e, LM[t]);
                }
            }
        }
        O.Clear(); Onone.Clear(); E.Clear(); GC.Clear(); GCnone.Clear();
        int best = -1;
        for (int g = 0; g < G.Count; g++) if (best < 0 || FT[g] < FT[best]) best = g;
        if (best >= 0 && FT[best] < 0.9 * FB) Frame = new double[] { G[best][0], G[best][1], G[best][2], G[best][3] };
    }

    // A speech bubble around the text (region U), kept exactly as drawn: plain nearest
    // neighbour, as its outline is often drawn at another size and position than the text and
    // everything else. Its inside is the area of the colour most common in the text cells (its
    // background) that the text cells touch, with the text in it; it must be closed (not reach
    // the edge of the picture). Its outline is the colour most common within 3 pixels around
    // it, up to 6 pixels away, with whatever that encloses. Sets RG: the outline and the pixels
    // next to it (which are the source as drawn), IN: the inside, and changes the main cells
    // under RG to the colour most common in them away from it. Returns false if there is none.
    System.Collections.Generic.HashSet<int> RG = new System.Collections.Generic.HashSet<int>(), IN = new System.Collections.Generic.HashSet<int>();
    // SH: the whole bubble (outline, what it encloses and the inside), BG: its background, PB:
    // its real colours (those that fill a 2 by 2 square of pixels in it)
    System.Collections.Generic.HashSet<int> SH = new System.Collections.Generic.HashSet<int>();
    System.Collections.Generic.HashSet<uint> PB = new System.Collections.Generic.HashSet<uint>();
    uint BG;
    bool Bubble(System.Collections.Generic.HashSet<int> U) {
        RG.Clear(); IN.Clear(); SH.Clear(); PB.Clear();
        var cnt = new System.Collections.Generic.Dictionary<uint, int>();
        foreach (int key in U) {
            int r = key / 65536, c = key % 65536;
            for (int y = ys[r]; y <= ye[r]; y++) for (int x = xs[c]; x <= xe[c]; x++) { uint v = px[y * w + x]; int m; cnt.TryGetValue(v, out m); cnt[v] = m + 1; }
        }
        bool any; uint bg = Pick(cnt, out any); BG = bg;
        var I = new System.Collections.Generic.HashSet<int>(); var q = new System.Collections.Generic.List<int>();
        foreach (int key in U) {
            int r = key / 65536, c = key % 65536;
            for (int y = ys[r]; y <= ye[r]; y++) for (int x = xs[c]; x <= xe[c]; x++) if (px[y * w + x] == bg && I.Add(y * w + x)) q.Add(y * w + x);
        }
        if (q.Count == 0) return false;
        int x0 = w, x1 = -1, y0 = h, y1 = -1;
        for (int k = 0; k < q.Count; k++) {
            int y = q[k] / w, x = q[k] % w;
            if (x == 0 || y == 0 || x == w - 1 || y == h - 1) return false;
            x0 = Math.Min(x0, x); x1 = Math.Max(x1, x); y0 = Math.Min(y0, y); y1 = Math.Max(y1, y);
            int[] n4 = { y * w + x + 1, y * w + x - 1, (y + 1) * w + x, (y - 1) * w + x };
            foreach (int p in n4) if (!I.Contains(p) && px[p] == bg) { I.Add(p); q.Add(p); }
        }
        // The inside, with its holes (the text): all but what the outside reaches
        var OUT = Fill(I, x0 - 1, x1 + 1, y0 - 1, y1 + 1);
        for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) if (!OUT.Contains(y * w + x)) IN.Add(y * w + x);
        // How far (8 ways) the pixels around it are, up to 6
        var D = new System.Collections.Generic.Dictionary<int, int>();
        q = new System.Collections.Generic.List<int>(IN);
        for (int k = 0; k < q.Count; k++) {
            int y = q[k] / w, x = q[k] % w, d; if (!D.TryGetValue(q[k], out d)) d = 0;
            if (d >= 6) continue;
            for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) {
                if (y + j < 0 || y + j >= h || x + i < 0 || x + i >= w) continue;
                int p = (y + j) * w + x + i;
                if (IN.Contains(p) || D.ContainsKey(p)) continue;
                D[p] = d + 1; q.Add(p);
            }
        }
        cnt.Clear();
        foreach (var e in D) if (e.Value <= 3) { uint v = px[e.Key]; int m; cnt.TryGetValue(v, out m); cnt[v] = m + 1; }
        uint ol = Pick(cnt, out any);
        I = new System.Collections.Generic.HashSet<int>(IN);
        foreach (var e in D) if (px[e.Key] == ol) I.Add(e.Key);
        // The outline and what it encloses, and the pixels next to them
        OUT = Fill(I, x0 - 8, x1 + 8, y0 - 8, y1 + 8);
        for (int y = y0 - 7; y <= y1 + 7; y++) for (int x = x0 - 7; x <= x1 + 7; x++) {
            if (y < 0 || y >= h || x < 0 || x >= w || OUT.Contains(y * w + x)) continue;
            SH.Add(y * w + x);
            if (IN.Contains(y * w + x)) continue;
            for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++)
                if (y + j >= 0 && y + j < h && x + i >= 0 && x + i < w && !IN.Contains((y + j) * w + x + i)) RG.Add((y + j) * w + x + i);
        }
        foreach (int p in SH) {
            int y = p / w, x = p % w; if (y + 1 >= h || x + 1 >= w) continue;
            uint a = px[p]; if (px[p + 1] == a && px[p + w] == a && px[p + w + 1] == a) PB.Add(a);
        }
        // The main cells under it take the colour most common in their pixels outside it, away
        // from it if they have any, else in the cells around them (where they show beside it,
        // they then match what is there)
        var CL = new System.Collections.Generic.HashSet<int>(); var ADJ = new System.Collections.Generic.HashSet<long>();
        foreach (int p in SH) {
            int y = p / w, x = p % w;
            if (ry[y] >= 0 && rx[x] >= 0) CL.Add(Key(ry[y], rx[x]));
            for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) ADJ.Add((long)(y + j) * 65536 + x + i);
        }
        var cn2 = new System.Collections.Generic.Dictionary<uint, int>();
        foreach (int key in CL) {
            int r0 = key / 65536, c0 = key % 65536, k = 0, d = 0; cnt.Clear(); cn2.Clear();
            for (int y = ys[r0]; y <= ye[r0]; y++) for (int x = xs[c0]; x <= xe[c0]; x++) {
                if (SH.Contains(y * w + x)) continue;
                uint v = px[y * w + x]; int m; cn2.TryGetValue(v, out m); cn2[v] = m + 1; d++;
                if (!ADJ.Contains((long)y * 65536 + x)) { cnt.TryGetValue(v, out m); cnt[v] = m + 1; k++; }
            }
            if (d == 0) for (int r = r0 - 1; r <= r0 + 1; r++) for (int c = c0 - 1; c <= c0 + 1; c++) {
                if (r < 0 || r >= bh || c < 0 || c >= bw) continue;
                for (int y = ys[r]; y <= ye[r]; y++) for (int x = xs[c]; x <= xe[c]; x++) {
                    if (SH.Contains(y * w + x)) continue;
                    uint v = px[y * w + x]; int m; cn2.TryGetValue(v, out m); cn2[v] = m + 1; d++;
                }
            }
            if (k > 0) B[r0 * bw + c0] = Pick(cnt, out any); else if (d > 0) B[r0 * bw + c0] = Pick(cn2, out any);
        }
        return true;
    }
    // Cell (i, j) of the third grid in the bubble: the colour most common in its middle among
    // its real colours, else in all of it, else its background
    uint BCol(int i, int j) {
        int x0 = Math.Max(Fl(hx + i * P3), 0), x1 = Math.Min(Fl(hx + (i + 1) * P3), w - 1);
        int y0 = Math.Max(Fl(hy + j * Q3), 0), y1 = Math.Min(Fl(hy + (j + 1) * Q3), h - 1);
        var cc = new System.Collections.Generic.Dictionary<uint, int>(); var cd = new System.Collections.Generic.Dictionary<uint, int>();
        for (int y = y0; y <= y1; y++) {
            double t = (y + 0.5 - hy) / Q3 - j;
            for (int x = x0; x <= x1; x++) {
                uint v = px[y * w + x]; if (!PB.Contains(v)) continue;
                double m = (x + 0.5 - hx) / P3 - i; int n;
                if (t > 0.2 && t < 0.8 && m > 0.2 && m < 0.8) { cc.TryGetValue(v, out n); cc[v] = n + 1; }
                else if (t > 0 && t < 1 && m > 0 && m < 1) { cd.TryGetValue(v, out n); cd[v] = n + 1; }
            }
        }
        bool any;
        if (cc.Count > 0) return Pick(cc, out any);
        if (cd.Count > 0) return Pick(cd, out any);
        return BG;
    }
    // The pixels of box x0-x1, y0-y1 (within the picture) that its edge reaches (4 ways)
    // without crossing S
    System.Collections.Generic.HashSet<int> Fill(System.Collections.Generic.HashSet<int> S, int x0, int x1, int y0, int y1) {
        x0 = Math.Max(x0, 0); y0 = Math.Max(y0, 0); x1 = Math.Min(x1, w - 1); y1 = Math.Min(y1, h - 1);
        var OUT = new System.Collections.Generic.HashSet<int>(); var q = new System.Collections.Generic.List<int>();
        for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++)
            if ((y == y0 || y == y1 || x == x0 || x == x1) && !S.Contains(y * w + x) && OUT.Add(y * w + x)) q.Add(y * w + x);
        for (int k = 0; k < q.Count; k++) {
            int y = q[k] / w, x = q[k] % w;
            int[] dx = { 1, -1, 0, 0 }, dy = { 0, 0, 1, -1 };
            for (int d = 0; d < 4; d++) {
                int i = x + dx[d], j = y + dy[d];
                if (i < x0 || i > x1 || j < y0 || j > y1 || S.Contains(j * w + i) || !OUT.Add(j * w + i)) continue;
                q.Add(j * w + i);
            }
        }
        return OUT;
    }

    // This frame's region where the second grid fits clearly better
    System.Collections.Generic.HashSet<int> Region() {
        long em, eo;
        var bs = BadSet();
        // Seeds: badly explained cells the second grid explains at least twice as well...
        var S = new System.Collections.Generic.HashSet<int>();
        foreach (int key in bs) {
            int r = key / 65536, c = key % 65536;
            if (Near(bs, r, c) == 0) continue;
            Errs(r, c, out em, out eo); if (eo < 0.5 * em) S.Add(key);
        }
        // ...in clusters (text), not alone (blurred sprite edges)
        var U = new System.Collections.Generic.HashSet<int>(); var seen = new System.Collections.Generic.Dictionary<int, int>();
        var q = new System.Collections.Generic.List<int>();
        foreach (int key in S) if (Near(S, key / 65536, key % 65536) >= 2) { U.Add(key); seen[key] = 0; q.Add(key); }
        // Grow into the cells around them where the second grid is better, and across up to 3
        // cells where both fit equally (flat areas), so that what surrounds the text, such as
        // the frame of a speech bubble, joins it on the same grid (across flat cells, only a
        // clearly better fit counts as part of it again)
        for (int k = 0; k < q.Count; k++) {
            int r0 = q[k] / 65536, c0 = q[k] % 65536, d0 = seen[q[k]];
            for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) {
                int r = r0 + j, c = c0 + i, d, sd;
                if ((i == 0 && j == 0) || r < 0 || r >= bh || c < 0 || c >= bw) continue;
                Errs(r, c, out em, out eo);
                if (eo < em && (d0 == 0 || eo < 0.5 * em)) d = 0; else if (eo <= em) d = d0 + 1; else continue;
                if (d > 3 || (seen.TryGetValue(Key(r, c), out sd) && sd <= d)) continue;
                U.Add(Key(r, c)); seen[Key(r, c)] = d; q.Add(Key(r, c));
            }
        }
        // Those flat cells must not touch content that fits the main grid better (a sprite
        // beside the bubble): its second-grid pixels would overlap that content
        var drop = new System.Collections.Generic.List<int>();
        foreach (int key in U) {
            if (seen[key] == 0) continue;
            int r0 = key / 65536, c0 = key % 65536; bool touch = false;
            for (int i = -1; i <= 1 && !touch; i++) for (int j = -1; j <= 1; j++) {
                int r = r0 + j, c = c0 + i;
                if ((i == 0 && j == 0) || r < 0 || r >= bh || c < 0 || c >= bw || U.Contains(Key(r, c))) continue;
                Errs(r, c, out em, out eo); if (eo > em) { touch = true; break; }
            }
            if (touch) drop.Add(key);
        }
        foreach (int key in drop) U.Remove(key);
        // Fill gaps: cells with region cells within 3 on both sides, left and right or above
        // and below, unless the second grid fits them more than twice as badly
        for (int it = 0; it < 2; it++) {
            var cand = new System.Collections.Generic.HashSet<int>();
            foreach (int key in U) {
                int r0 = key / 65536, c0 = key % 65536;
                for (int d = 1; d <= 3; d++) {
                    if (c0 - d >= 0) cand.Add(Key(r0, c0 - d)); if (c0 + d < bw) cand.Add(Key(r0, c0 + d));
                    if (r0 - d >= 0) cand.Add(Key(r0 - d, c0)); if (r0 + d < bh) cand.Add(Key(r0 + d, c0));
                }
            }
            var add = new System.Collections.Generic.List<int>();
            foreach (int key in cand) {
                if (U.Contains(key)) continue;
                int r = key / 65536, c = key % 65536;
                if (!((Side(U, r, c, 0, -1) && Side(U, r, c, 0, 1)) || (Side(U, r, c, -1, 0) && Side(U, r, c, 1, 0)))) continue;
                Errs(r, c, out em, out eo); if (eo <= 2 * em) add.Add(key);
            }
            foreach (int key in add) U.Add(key);
        }
        return U;
    }
    // This frame of the second layer: its cells that overlap the main cells where it fits
    // clearly better (covering those entirely), transparent elsewhere; and a speech bubble
    // around it (fo, on the third grid if there is one, else at the source size, transparent
    // where there is none)
    byte[] LayerFrame(out byte[] fo) {
        O.Clear(); Onone.Clear(); E.Clear();
        var o = new byte[ow * oh * 4];
        fo = ov3 ? new byte[ow3 * oh3 * 4] : new byte[w * h * 4];
        var U = Region();
        if (U.Count == 0) return o;
        // The second layer is then only drawn over its inside: TI, the second-grid cells all
        // inside it
        bool n = Bubble(U);
        var TI = new System.Collections.Generic.HashSet<long>();
        if (n) {
            foreach (int p in IN) TI.Add((long)Fl((p / w + 0.5 - gy) / Q2) * 65536 + Fl((p % w + 0.5 - gx) / P2));
            foreach (int p in RG) TI.Remove((long)Fl((p / w + 0.5 - gy) / Q2) * 65536 + Fl((p % w + 0.5 - gx) / P2));
            // With a third grid (the size its outline is drawn at), on that grid: each of its
            // cells whose middle is in the bubble, of the colour most common in its middle (the
            // background inside), so that its pixels are whole and the same size. Otherwise its
            // outline as drawn in the source.
            if (ov3) for (int j = 0; j < oh3; j++) {
                int y = Fl(hy + (j + 0.5) * Q3);
                for (int i = 0; i < ow3; i++) {
                    int x = Fl(hx + (i + 0.5) * P3);
                    if (x < 0 || x >= w || y < 0 || y >= h || !SH.Contains(y * w + x)) continue;
                    uint col = IN.Contains(y * w + x) ? BG : BCol(i, j); int p = (j * ow3 + i) * 4;
                    fo[p] = (byte)(col >> 24); fo[p + 1] = (byte)(col >> 16); fo[p + 2] = (byte)(col >> 8); fo[p + 3] = (byte)col;
                }
            }
            else foreach (int p in RG) { uint col = px[p]; fo[p * 4] = (byte)(col >> 24); fo[p * 4 + 1] = (byte)(col >> 16); fo[p * 4 + 2] = (byte)(col >> 8); fo[p * 4 + 3] = (byte)col; }
        }
        for (int j = 0; j < oh; j++) for (int i = 0; i < ow; i++) {
            if (n && !TI.Contains((long)j * 65536 + i)) continue;
            int hit = -1;
            for (int r = or0[j]; r <= or1[j] && hit < 0; r++)
                for (int c = oc0[i]; c <= oc1[i]; c++) if (r >= 0 && r < bh && c >= 0 && c < bw && U.Contains(Key(r, c))) { hit = r * bw + c; break; }
            if (hit < 0) continue;
            bool any; uint col = OCell(i, j, out any); if (!any) col = B[hit];
            int p = (j * ow + i) * 4;
            o[p] = (byte)(col >> 24); o[p + 1] = (byte)(col >> 16); o[p + 2] = (byte)(col >> 8); o[p + 3] = (byte)col;
        }
        return o;
    }

    public byte[] RestoreFrame(byte[] f, out byte[] layer, out byte[] frameLayer) {
        Cells(f, 0, true, null, true);
        // (the layers first: a speech bubble changes the main cells under it)
        frameLayer = null;
        layer = ov ? LayerFrame(out frameLayer) : null;
        var o = new byte[bw * bh * 4];
        for (int i = 0; i < bw * bh; i++) { uint c = B[i]; o[i * 4] = (byte)(c >> 24); o[i * 4 + 1] = (byte)(c >> 16); o[i * 4 + 2] = (byte)(c >> 8); o[i * 4 + 3] = (byte)c; }
        return o;
    }

    static System.Diagnostics.Process Spawn(string exe, string args, bool input, bool output) {
        var psi = new System.Diagnostics.ProcessStartInfo(exe, args);
        psi.UseShellExecute = false; psi.CreateNoWindow = true;
        psi.RedirectStandardInput = input; psi.RedirectStandardOutput = output; psi.RedirectStandardError = true;
        var p = System.Diagnostics.Process.Start(psi);
        p.ErrorDataReceived += delegate(object s, System.Diagnostics.DataReceivedEventArgs e) { };
        p.BeginErrorReadLine();
        return p;
    }
    static bool ReadFull(System.IO.Stream s, byte[] b) {
        int got = 0;
        while (got < b.Length) { int n = s.Read(b, got, b.Length - got); if (n <= 0) return false; got += n; }
        return true;
    }
    // Restores every frame from one ffmpeg (decodeArgs, RGBA out) into another (encodeArgs),
    // the second layer, if any, into a third (layerArgs), and a speech bubble around it into a
    // fourth (frameArgs)
    public void Start(string ffmpeg, string decodeArgs, string encodeArgs, string layerArgs, string frameArgs) {
        thread = new System.Threading.Thread(delegate() {
            try {
                dec = Spawn(ffmpeg, decodeArgs, false, true); enc = Spawn(ffmpeg, encodeArgs, true, false);
                if (ov) enc2 = Spawn(ffmpeg, layerArgs, true, false);
                if (ov) enc3 = Spawn(ffmpeg, frameArgs, true, false);
                var f = new byte[w * h * 4];
                var src = dec.StandardOutput.BaseStream; var dst = enc.StandardInput.BaseStream;
                var dst2 = ov ? enc2.StandardInput.BaseStream : null;
                var dst3 = ov ? enc3.StandardInput.BaseStream : null;
                while (ReadFull(src, f)) {
                    byte[] l, fl; var o = RestoreFrame(f, out l, out fl);
                    dst.Write(o, 0, o.Length);
                    if (ov) dst2.Write(l, 0, l.Length);
                    if (ov) dst3.Write(fl, 0, fl.Length);
                }
                dst.Close(); if (ov) { dst2.Close(); dst3.Close(); }
                dec.WaitForExit(); enc.WaitForExit(); if (ov) { enc2.WaitForExit(); enc3.WaitForExit(); }
                if (dec.ExitCode != 0 || enc.ExitCode != 0 || (ov && (enc2.ExitCode != 0 || enc3.ExitCode != 0))) throw new Exception("ffmpeg failed");
            } catch (Exception e) { Error = e.Message; }
            Done = true;
        });
        thread.IsBackground = true; thread.Start();
    }
    public void Cancel() {
        foreach (var p in new[] { dec, enc, enc2, enc3 }) { try { if (p != null && !p.HasExited) p.Kill(); } catch { } }
    }
}
'@

$LevelDbReader = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

public static class UpscaylLocalStorage {
    class Entry { public byte[] Key; public ulong Seq; public bool Live; public byte[] Value; }

    static int Varint(byte[] b, ref int i) {
        int r = 0, s = 0;
        while (true) {
            byte c = b[i++];
            r |= (c & 0x7f) << s; s += 7;
            if (c < 0x80) return r;
        }
    }

    static byte[] Unsnappy(byte[] b) {
        int i = 0;
        byte[] o = new byte[Varint(b, ref i)];
        int op = 0;
        while (i < b.Length) {
            int t = b[i++], n, off;
            if ((t & 3) == 0) {
                n = t >> 2;
                if (n >= 60) {
                    int w = n - 59; n = 0;
                    for (int k = 0; k < w; k++) n |= b[i + k] << (8 * k);
                    i += w;
                }
                n += 1;
                Buffer.BlockCopy(b, i, o, op, n); i += n; op += n;
                continue;
            }
            if ((t & 3) == 1) { n = ((t >> 2) & 7) + 4; off = ((t >> 5) << 8) | b[i]; i += 1; }
            else if ((t & 3) == 2) { n = (t >> 2) + 1; off = b[i] | (b[i + 1] << 8); i += 2; }
            else { n = (t >> 2) + 1; off = BitConverter.ToInt32(b, i); i += 4; }
            for (int k = 0; k < n; k++, op++) o[op] = o[op - off];
        }
        return o;
    }

    static byte[] Slice(byte[] b, int off, int len) {
        byte[] r = new byte[len];
        Buffer.BlockCopy(b, off, r, 0, len);
        return r;
    }

    static byte[] Block(byte[] f, int off, int size) {
        byte[] d = Slice(f, off, size);
        return f[off + size] == 1 ? Unsnappy(d) : d;
    }

    static List<KeyValuePair<byte[], byte[]>> Entries(byte[] b) {
        var list = new List<KeyValuePair<byte[], byte[]>>();
        int end = b.Length - 4 - 4 * BitConverter.ToInt32(b, b.Length - 4);
        int i = 0;
        byte[] key = new byte[0];
        while (i < end) {
            int shared = Varint(b, ref i), fresh = Varint(b, ref i), vlen = Varint(b, ref i);
            byte[] k = new byte[shared + fresh];
            Buffer.BlockCopy(key, 0, k, 0, shared);
            Buffer.BlockCopy(b, i, k, shared, fresh);
            key = k; i += fresh;
            list.Add(new KeyValuePair<byte[], byte[]>(key, Slice(b, i, vlen)));
            i += vlen;
        }
        return list;
    }

    static byte[] ReadShared(string path) {
        using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) {
            byte[] data = new byte[fs.Length];
            int read = 0;
            while (read < data.Length) {
                int n = fs.Read(data, read, data.Length - read);
                if (n <= 0) break;
                read += n;
            }
            return data;
        }
    }

    static List<Entry> Table(string path) {
        var result = new List<Entry>();
        byte[] f = ReadShared(path);
        byte[] foot = Slice(f, f.Length - 48, 48);
        int i = 0;
        Varint(foot, ref i); Varint(foot, ref i);
        int ioff = Varint(foot, ref i), isize = Varint(foot, ref i);
        foreach (var h in Entries(Block(f, ioff, isize))) {
            int j = 0;
            int boff = Varint(h.Value, ref j), bsize = Varint(h.Value, ref j);
            foreach (var e in Entries(Block(f, boff, bsize))) {
                ulong tag = BitConverter.ToUInt64(e.Key, e.Key.Length - 8);
                var entry = new Entry();
                entry.Key = Slice(e.Key, 0, e.Key.Length - 8); entry.Seq = tag >> 8;
                entry.Live = (tag & 0xff) == 1; entry.Value = e.Value;
                result.Add(entry);
            }
        }
        return result;
    }

    static List<Entry> Log(string path) {
        var result = new List<Entry>();
        byte[] data = ReadShared(path);
        int pos = 0;
        var rec = new MemoryStream();
        while (pos + 7 <= data.Length) {
            int left = 32768 - pos % 32768;
            if (left < 7) { pos += left; continue; }
            int n = data[pos + 4] | data[pos + 5] << 8, kind = data[pos + 6];
            if (pos + 7 + n > data.Length) break;
            if (kind == 1 || kind == 2) rec.SetLength(0);
            else if (kind != 3 && kind != 4) break;
            rec.Write(data, pos + 7, n);
            pos += 7 + n;
            if (kind != 1 && kind != 4) continue;
            byte[] r = rec.ToArray();
            ulong seq = BitConverter.ToUInt64(r, 0);
            int count = BitConverter.ToInt32(r, 8), i = 12;
            for (int c = 0; c < count; c++) {
                var entry = new Entry();
                entry.Live = r[i++] == 1;
                int kl = Varint(r, ref i);
                entry.Key = Slice(r, i, kl); i += kl;
                entry.Value = new byte[0];
                if (entry.Live) { int vl = Varint(r, ref i); entry.Value = Slice(r, i, vl); i += vl; }
                entry.Seq = seq + (ulong)c;
                result.Add(entry);
            }
        }
        return result;
    }

    static bool EndsWith(byte[] a, byte[] b) {
        if (a.Length < b.Length) return false;
        for (int i = 0; i < b.Length; i++) if (a[a.Length - b.Length + i] != b[i]) return false;
        return true;
    }

    // Values are JSON (jotai atomWithStorage); only strings and numbers are needed
    static string FromJson(string s) {
        s = s.Trim();
        if (s.Length < 2 || s[0] != '"') return s == "null" ? "" : s;
        var o = new StringBuilder();
        for (int i = 1; i < s.Length - 1; i++) {
            char c = s[i];
            if (c != '\\') { o.Append(c); continue; }
            c = s[++i];
            switch (c) {
                case 'b': o.Append('\b'); break;
                case 'f': o.Append('\f'); break;
                case 'n': o.Append('\n'); break;
                case 'r': o.Append('\r'); break;
                case 't': o.Append('\t'); break;
                case 'u': o.Append((char)Convert.ToInt32(s.Substring(i + 1, 4), 16)); i += 4; break;
                default: o.Append(c); break;
            }
        }
        return o.ToString();
    }

    public static string[] Read(string dir, string[] names) {
        Encoding latin1 = Encoding.GetEncoding(28591);
        var files = new List<string>();
        files.AddRange(Directory.GetFiles(dir, "*.ldb"));
        files.AddRange(Directory.GetFiles(dir, "*.sst"));
        int tables = files.Count;
        files.AddRange(Directory.GetFiles(dir, "*.log"));
        // localStorage keys are "_<origin>\0\1<name>"
        var suffixes = new byte[names.Length][];
        for (int n = 0; n < names.Length; n++) {
            byte[] nb = latin1.GetBytes(names[n]);
            suffixes[n] = new byte[nb.Length + 2];
            suffixes[n][1] = 1;
            Buffer.BlockCopy(nb, 0, suffixes[n], 2, nb.Length);
        }
        var best = new Entry[names.Length];
        for (int fi = 0; fi < files.Count; fi++) {
            List<Entry> entries;
            try { entries = fi < tables ? Table(files[fi]) : Log(files[fi]); }
            catch (Exception) { continue; }
            foreach (var e in entries) {
                if (e.Key.Length == 0 || e.Key[0] != (byte)'_') continue;
                for (int n = 0; n < names.Length; n++)
                    if (EndsWith(e.Key, suffixes[n]) && (best[n] == null || e.Seq > best[n].Seq)) best[n] = e;
            }
        }
        var result = new string[names.Length];
        for (int n = 0; n < names.Length; n++) {
            result[n] = "";
            var e = best[n];
            if (e == null || !e.Live || e.Value.Length == 0) continue;
            // A \0 prefix marks UTF-16 text, \1 Latin-1
            string s = e.Value[0] == 0
                ? Encoding.Unicode.GetString(e.Value, 1, e.Value.Length - 1)
                : latin1.GetString(e.Value, 1, e.Value.Length - 1);
            try { result[n] = FromJson(s).Replace("\n", " "); } catch (Exception) { }
        }
        return result;
    }
}
'@
function Get-UpscaylSettings([string[]]$Names) {
    $dirs = @(Join-Path ((Get-AppData)) 'Upscayl')
    if ($OnWindows) {
        $dirs += @(Get-ChildItem "$env:LOCALAPPDATA\Packages\*Upscayl*\LocalCache\Roaming\Upscayl" -Directory -ErrorAction SilentlyContinue |
            ForEach-Object { $_.FullName })
    }
    foreach ($d in $dirs) {
        $db = Join-Path $d 'Local Storage/leveldb'
        if (-not (Test-Path -LiteralPath $db -PathType Container)) { continue }
        try {
            if (-not ('UpscaylLocalStorage' -as [type])) { Add-Type -TypeDefinition $LevelDbReader -Language CSharp }
            return [UpscaylLocalStorage]::Read($db, $Names)
        } catch { }
    }
    return @($Names | ForEach-Object { '' })
}

# --- Models and GPUs -------------------------------------------------------------------
# Same rule as Upscayl: names with x2/2x or x3/3x are 2x/3x models, everything else 4x
# The scale upscayl-bin runs a model at: the first of x1/1x, x2/2x, x3/3x, x4/4x, x8/8x and
# x16/16x in its name, as written (so "x16" counts as x1, as there). Only for a name with
# none does it use -z: then the same in any case, else 4x.
function Get-ModelScale([string]$Name) {
    foreach ($n in $Name, $Name.ToLowerInvariant()) {
        foreach ($s in 1, 2, 3, 4, 8, 16) { if ($n.Contains("x$s") -or $n.Contains("${s}x")) { return $s } }
    }
    return 4
}
function Add-Models([string]$Dir) {
    foreach ($p in @(Get-ChildItem -LiteralPath $Dir -Filter '*.param' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
        $n = $p.BaseName
        if ((Test-Path -LiteralPath (Join-Path $Dir "$n.bin")) -and -not $script:ModelDir.Contains($n)) {
            $script:ModelDir[$n] = $Dir; $script:ModelList.Add($n)
        }
    }
}
function Test-Custom([string]$Name) { $script:CustomModels -and $script:ModelDir[$Name] -eq $script:CustomModels -and -not $Desc.Contains($Name) }
function Test-KnownModel([string]$Name) { $ModelOrder -contains $Name }
# The headings of the model list, in order ($ModelOrder's groups and the pixel-art choices)
$ModelGroups = 'General', 'Photos', 'Compressed or noisy pictures', 'Anime, cartoons and digital art', 'Pixel art'
$OtherGroup = 'Other models'
# A "Key: value" line from the <model>.txt next to a model (any case, first one wins)
function Get-ModelInfo([string]$Name, [string]$Key) {
    $d = $script:ModelDir[$Name]
    if (-not $d -or $d -eq '-') { return '' }
    $f = Join-Path $d "$Name.txt"
    if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return '' }
    foreach ($l in [IO.File]::ReadAllLines($f)) { if ($l -match "^\s*$Key\s*:\s*(.*?)\s*$") { return $Matches[1] } }
    return ''
}
# The heading for a model that isn't in $ModelOrder: the "group:" in its .txt (one of
# $ModelGroups in any case, or a new heading), else the first match among words in its
# name, else $OtherGroup
function Get-ModelGroup([string]$Name) {
    $g = Get-ModelInfo $Name 'group'
    if ($g) {
        foreach ($k in @($ModelGroups) + $OtherGroup) { if ($g -eq $k) { return $k } }
        return $g
    }
    $n = $Name.ToLowerInvariant()
    if ($n -match 'anime|cartoon|toon|manga|comic|illustr|drawing|digitalart|digital-art|digital_art') { return $ModelGroups[3] }
    if ($n -match 'pixel') { return $ModelGroups[4] }
    if ($n -match 'jpeg|jpg|compress|artifact|artefact|noise|h264|webp|deblock') { return $ModelGroups[2] }
    if ($n -match 'photo|face|portrait|skin') { return $ModelGroups[1] }
    if ($n -match 'general|sharp|universal') { return $ModelGroups[0] }
    return $OtherGroup
}
function Test-Bundled { $script:Upscayl -and (Split-Path $script:Upscayl) -eq $BundleBin }
# GPUs as upscayl-bin numbers them ("id name" per line): it lists them before failing on
# the missing input.
function Get-Gpus {
    if ($script:ModelList.Count -eq 0) { return @() }
    $m = $script:ModelList[0]
    $missing = Join-Path ([IO.Path]::GetTempPath()) 'upscale-gif-probe/missing.png'
    $r = Invoke-Tool $script:Upscayl @('-i', $missing, '-o', $missing, '-m', $script:ModelDir[$m], '-n', $m) -Capture -TimeoutSec 30
    @(Lines ($r.Out + "`n" + $r.Err) | ForEach-Object { if ($_ -match '^\[(\d+) (.*)\]  queueC=') { "$($Matches[1]) $($Matches[2])" } })
}
# Software Vulkan drivers run on the CPU: they work, but extremely slowly
function Test-SoftwareGpu([string]$Line) { $Line -match 'llvmpipe|lavapipe|swiftshader' }
$NoGpuHelp = if ($OnWindows) {
    "No GPU with a Vulkan driver was found, and the AI models need one.`n" +
    "Install or update the driver for your graphics card from AMD, NVIDIA or Intel (the basic " +
    "driver from Windows Update may not include Vulkan). Virtual machines and Remote Desktop " +
    "sessions usually have no Vulkan GPU."
} else {
    "No GPU with a Vulkan driver was found, and the AI models need one.`n" +
    "Install the Vulkan driver for your graphics card (Mesa for AMD and Intel, NVIDIA's own " +
    "driver for NVIDIA). Virtual machines and remote sessions usually have no Vulkan GPU."
}
# Why the bundled upscaler can't run, or $null
function Get-BundleError {
    if ($script:Upscayl -or $env:UPSCAYL_BIN) { return $null }
    $b = @((Join-Path $BundleBin 'upscayl-bin.exe'), (Join-Path $BundleBin 'upscayl-bin') | Where-Object { Test-Path -LiteralPath $_ })
    if (-not $b) { return $null }
    try { $r = Invoke-Tool $b[0] @('-h') -Capture -TimeoutSec 10 } catch { return "the bundled upscaler can't start: $($_.Exception.Message)" }
    # 0xC0000135: a DLL is missing; the only one not shipped or part of Windows is vulkan-1.dll
    if ($r.Code -eq -1073741515) {
        return "the bundled upscaler can't start because vulkan-1.dll is missing. It comes with the " +
            'graphics driver: install or update the driver for your graphics card from AMD, NVIDIA or Intel.'
    }
    $first = @(Lines ($r.Err + "`n" + $r.Out))[0]
    "the bundled upscaler can't start: $(if ($first) { $first } else { "exit code $($r.Code)" })"
}

function Get-Encoders {
    $set = New-Object 'Collections.Generic.HashSet[string]'
    if ($script:FFmpeg) {
        foreach ($l in (Lines (Invoke-Tool $script:FFmpeg @('-hide_banner', '-encoders') -Capture).Out)) {
            $t = -split $l
            if ($t.Count -ge 2 -and $t[0] -match '^[VAS][F.][S.][X.][B.][D.]$') { [void]$set.Add($t[1]) }
        }
    }
    , $set
}

# Prints the detected setup; returns whether everything needed was found
function Show-Check {
    $ok = $true
    $builtin = @(); $app = @(); $custom = @()
    foreach ($m in $script:ModelList) {
        $s = Get-ModelScale $m; $p = @(); if ($s -ne 4) { $p += "${s}x" }
        if (-not (Test-KnownModel $m)) { $p += "listed under $(Get-ModelGroup $m)" }
        $f = $m; if ($p) { $f += " ($($p -join ', '))" }
        if ($script:ModelDir[$m] -eq $script:Models) { $builtin += $f }
        elseif ($script:ModelDir[$m] -eq $script:AppModels) { $app += $f }
        else { $custom += $f }
    }
    if (Test-Bundled) { Write-Host "Upscayl binary: $script:Upscayl (bundled)" }
    elseif ($script:Upscayl) { Write-Host "Upscayl binary: $script:Upscayl" }
    elseif (Get-BundleError) { Write-Host "Upscayl binary: NOT WORKING, $(Get-BundleError)"; $ok = $false }
    else { Write-Host 'Upscayl binary: NOT FOUND (install Upscayl or set UPSCAYL_BIN)'; $ok = $false }
    if ($script:Models) { Write-Host "Models folder:  $script:Models"; Write-Host "Models:         $($builtin -join ' ')" }
    else { Write-Host 'Models folder:  NOT FOUND (set UPSCAYL_MODELS)'; $ok = $false }
    Write-Host "                (also, with no AI or GPU needed: ${Nearest}, plain nearest neighbour for pixel art;"
    Write-Host "                ${Restore}, pixel art restored to its own pixels first; ${Convert}, convert only;"
    Write-Host "                ${DenoiseTask}, grain and noise reduction only)"
    if ($script:AppModels) { Write-Host "Upscayl app:    $script:AppModels"; Write-Host "                $($app -join ' ')" }
    $src = if ($env:UPSCAYL_CUSTOM_MODELS) { 'UPSCAYL_CUSTOM_MODELS' } else { 'Upscayl settings' }
    if (-not $script:CustomModels) { Write-Host "Custom models:  none (choose a folder in Upscayl's settings, or set UPSCAYL_CUSTOM_MODELS)" }
    elseif (-not (Test-Path -LiteralPath $script:CustomModels -PathType Container)) { Write-Host "Custom models:  $script:CustomModels (from $src) is missing" }
    else {
        Write-Host "Custom models:  $script:CustomModels (from $src)"
        if ($custom) { foreach ($c in $custom) { Write-Host "                $c" } } else { Write-Host '                no usable .param/.bin pairs' }
    }
    if ($script:Upscayl -and $script:Models) {
        Write-Host 'GPUs:'
        $gpuList = @(Get-Gpus)
        if (-not $gpuList) {
            Write-Host '  NONE FOUND'
            foreach ($l in ($NoGpuHelp -split "`n")) { Write-Host "  $l" }
            $ok = $false
        } else {
            foreach ($g in $gpuList) {
                Write-Host "  $g"
                if (Test-SoftwareGpu $g) { Write-Host '    (software renderer on the CPU: works, but very slowly)' }
            }
            Write-Host "  default: $(if ($script:UpscaylGpu) { "$script:UpscaylGpu (from Upscayl settings)" } else { 'auto' })"
        }
    }
    if ($script:FFmpeg) {
        $v = (-split ((Lines (Invoke-Tool $script:FFmpeg @('-version') -Capture).Out) | Select-Object -First 1))[2]
        Write-Host "ffmpeg:         $script:FFmpeg ($v)"
        if (-not $script:FFprobe) { Write-Host 'ffprobe:        NOT FOUND (it should be next to ffmpeg)'; $ok = $false }
        foreach ($f in 'gif', 'webp', 'mp4', 'webm', 'avif', 'png', 'jpg') {
            $e = if ($f -eq 'webp') { 'libwebp_anim' } else { $Encoder[$f] }
            if ($script:Encoders.Contains($e)) { Write-Host ('  {0,-14} yes ({1})' -f "$f output:", $e) }
            else { Write-Host ('  {0,-14} no (ffmpeg lacks {1})' -f "$f output:", $e); $ok = $false }
        }
    } else {
        Write-Host 'ffmpeg:         NOT FOUND (install it with "winget install Gyan.FFmpeg", or put ffmpeg.exe and ffprobe.exe next to this script)'
        $ok = $false
    }
    $ok
}

# ffmpeg doesn't pass the last frame's length to libwebp, which then uses the average frame
# length (or none). The delay is a 24-bit millisecond field in each ANMF chunk, 20 bytes after
# the chunk's start, so the last one is set here directly: to the total length minus the frames
# before it, because libwebp merges identical frames and the last one may stand for several.
# With -Replace every frame's flags byte (the one after the delay) becomes "don't blend": the
# frames are then complete pictures that replace the previous one, also where transparent.
function Edit-WebpTiming([string]$File, [long]$TotalMs, [switch]$Replace) {
    $fs = New-Object IO.FileStream($File, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite)
    try {
        $h = New-Object byte[] 8; $d = New-Object byte[] 3
        $off = 12L; $last = -1L; $before = 0L; $prev = 0L
        while ($off + 8 -le $fs.Length) {
            [void]$fs.Seek($off, 'Begin')
            if ($fs.Read($h, 0, 8) -lt 8) { break }
            $len = [long][BitConverter]::ToUInt32($h, 4)
            if ([Text.Encoding]::ASCII.GetString($h, 0, 4) -eq 'ANMF') {
                [void]$fs.Seek($off + 20, 'Begin'); [void]$fs.Read($d, 0, 3)
                $before += $prev; $prev = [long]$d[0] + ([long]$d[1] -shl 8) + ([long]$d[2] -shl 16); $last = $off
                if ($Replace) { [void]$fs.Seek($off + 23, 'Begin'); $fs.WriteByte(2) }
            }
            $off += 8 + $len + ($len -band 1)
        }
        if ($last -lt 0) { return }
        $Ms = [math]::Min([math]::Max($TotalMs - $before, 1), 16777215)
        [void]$fs.Seek($last + 20, 'Begin')
        $fs.Write([byte[]]@(($Ms -band 255), (($Ms -shr 8) -band 255), (($Ms -shr 16) -band 255)), 0, 3)
    } finally { $fs.Dispose() }
}

# The frames are on a 1/90000 s grid, so ffmpeg writes a WebM DefaultDuration of 11 us
# ("90000 fps", which mpv and others show). WebM times every frame from its own timestamp
# anyway, so such a too-short one (under 1 ms, the WebM timestamp step) becomes an EBML Void
# element of the same size: players then work the rate out from the timestamps.
function Edit-WebmDefaultDuration([string]$File) {
    $fs = New-Object IO.FileStream($File, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite)
    try {
        $b = New-Object byte[] ([math]::Min($fs.Length, 65536))
        $n = $fs.Read($b, 0, $b.Length)
        for ($i = 0; $i + 4 -lt $n; $i++) {
            if ($b[$i] -ne 0x23 -or $b[$i + 1] -ne 0xE3 -or $b[$i + 2] -ne 0x83 -or $b[$i + 3] -lt 0x80) { continue }
            $l = $b[$i + 3] - 0x80
            if ($l -gt 8 -or $i + 4 + $l -gt $n) { continue }
            $v = 0.0; for ($k = 0; $k -lt $l; $k++) { $v = $v * 256 + $b[$i + 4 + $k] }
            if ($v -ge 1000000) { continue }
            $void = New-Object byte[] (4 + $l)
            $void[0] = 0xEC; $void[1] = [byte](0x80 + $l + 2)
            [void]$fs.Seek($i, 'Begin'); $fs.Write($void, 0, $void.Length)
        }
    } finally { $fs.Dispose() }
}

# Pixel grid of enlarged pixel art (see $PixelGridCode): @(sizeX, sizeY, offsetX, offsetY) or
# $null. Looks at up to 6 frames and the middle 480x480 pixels.
function Get-PixelGrid([string]$File, [int]$Stream, [long]$W, [long]$H, [string]$TempDir) {
    $cw = [math]::Min($W, 480); $ch = [math]::Min($H, 480)
    $cx = [math]::Floor(($W - $cw) / 2); $cy = [math]::Floor(($H - $ch) / 2)
    $raw = Join-Path $TempDir ('upscale-gif-grid.' + [IO.Path]::GetRandomFileName() + '.rgb')
    try {
        $r = Invoke-Tool $script:FFmpeg @('-nostdin', '-v', 'error', '-i', $File, '-map', "0:$Stream", '-frames:v', '6',
            '-vf', "crop=${cw}:${ch}:${cx}:${cy}", '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-y', $raw) -Capture
        if ($r.Code -ne 0 -or -not (Test-Path -LiteralPath $raw)) { return $null }
        if (-not ('UpscaleGifPixelGrid' -as [type])) { Add-Type -TypeDefinition $PixelGridCode -Language CSharp }
        $g = [UpscaleGifPixelGrid]::Detect([IO.File]::ReadAllBytes($raw), [int]$cw, [int]$ch)
        if (-not $g) { return $null }
        # Offsets relative to the whole picture, rounded like the Linux version's
        $inv = [Globalization.CultureInfo]::InvariantCulture
        $r3 = { param($v) [double]::Parse(([double]$v).ToString('F3', $inv), $inv) }
        $fx = ($g[2] + $cx) % $g[0]; $fy = ($g[3] + $cy) % $g[1]
        # A strip at the picture edge that is nearly a whole cell is one (its edge with the
        # outside can't be seen): one with as many pixels as a cell can show (a cell of 2.5 px
        # shows 2 or 3), or 80% of one
        if ([UpscaleGifPixelGrid]::Edge($fx, $g[0])) { $fx -= $g[0] }
        if ([UpscaleGifPixelGrid]::Edge($fy, $g[1])) { $fy -= $g[1] }
        return , @((& $r3 $g[0]), (& $r3 $g[1]), (& $r3 $fx), (& $r3 $fy))
    } catch { return $null }
    finally { Remove-Item -LiteralPath $raw -Force -ErrorAction SilentlyContinue }
}

# --- Main --------------------------------------------------------------------------------
function Invoke-Main {
    if ($Help) {
        # PowerShell options ignore case, so -H is -Help here rather than the height
        if ($Path -or $Model -or $Width -or $Format -or $Output) { Fail 'for the output height use -Height (-h shows the help)' }
        Write-Host $Usage; return 0
    }
    if ($Extra) { Fail "unexpected argument '$($Extra[0])' (choose one file at a time)" }

    $script:FFmpeg, $script:FFprobe = Find-FFmpeg
    $script:Upscayl = Find-Upscayl
    $script:Models = if ($script:Upscayl) { Find-Models $script:Upscayl } else { $null }
    # With the bundled upscaler, an installed Upscayl app still contributes its own models
    $script:AppModels = $null
    if ($script:Models -and (Test-Bundled) -and -not $env:UPSCAYL_MODELS) {
        $app = Find-Upscayl -Installed
        if ($app) { $script:AppModels = Find-Models $app }
        if ($script:AppModels -eq $script:Models) { $script:AppModels = $null }
    }
    $settings = Get-UpscaylSettings @('customModelsPath', 'gpuId')
    $script:UpscaylGpu = $settings[1]
    $script:CustomModels = if ($env:UPSCAYL_CUSTOM_MODELS) { $env:UPSCAYL_CUSTOM_MODELS } else { $settings[0] }
    $script:ModelDir = @{ $Nearest = '-'; $Restore = '-'; $Convert = '-'; $DenoiseTask = '-' }
    $script:ModelList = New-Object Collections.Generic.List[string]
    if ($script:Models) { Add-Models $script:Models }
    if ($script:AppModels) { Add-Models $script:AppModels }
    if ($script:CustomModels -and (Test-Path -LiteralPath $script:CustomModels -PathType Container)) { Add-Models $script:CustomModels }
    $script:Encoders = Get-Encoders

    if ($Check) { if (Show-Check) { return 0 } else { return 1 } }

    if (-not $script:FFmpeg) { Fail 'ffmpeg not found. Install it (for example "winget install Gyan.FFmpeg") or put ffmpeg.exe and ffprobe.exe next to this script.' }
    if (-not $script:FFprobe) { Fail "found $script:FFmpeg but no ffprobe next to it" }
    $gpu = if ($Gpu) { $Gpu.ToLowerInvariant() } else { '' }
    # The output name's extension picks the format when -f isn't given
    $format = if ($Format) { $Format.ToLowerInvariant() -replace '^jpeg$', 'jpg' } else { '' }
    if ($Output) {
        $ext = [IO.Path]::GetExtension($Output).TrimStart('.').ToLowerInvariant() -replace '^jpeg$', 'jpg'
        if ($ext -match '^(gif|mp4|webm|avif|png|jpg|webp)$') {
            if ($format -and $format -ne $ext) { Fail "output name ends in .$ext but the format is $format" }
            $format = $ext
        }
    }
    if ($gpu -and $gpu -notmatch '^(auto|\d+(,\d+)*)$') { Fail 'GPU must be auto, a number or a list like 0,1 (see -c)' }
    $steadyMode = if ($Steady) { $Steady.ToLowerInvariant() } else { '' }
    if ($steadyMode -and $steadyMode -notmatch '^(on|off)$') { Fail '-s must be on or off' }
    # -n is the Denoise task's denoiser and/or strength, so on its own it chooses that task
    # (read first: $denoise below is the same variable as the -Denoise parameter)
    $denoiseOpt = $Denoise; $denoise = ''; $denoiser = ''
    if ($denoiseOpt) {
        foreach ($d in ($denoiseOpt.ToLowerInvariant() -split '[:,]' | Where-Object { $_ })) {
            if ($Denoisers -contains $d) { $denoiser = $d }
            elseif ($Denoises -contains $d) { $denoise = $d }
            else { Fail "-n takes a denoiser ($($Denoisers -join ' ')) and/or a strength ($($Denoises -join ' ')), like nlmeans:medium" }
        }
        if ($model -and $model -ne $DenoiseTask) { Fail "-n is for -m $DenoiseTask, not for other models" }
        $model = $DenoiseTask
    }
    # Check the upscaler and GPU before asking for anything, rather than failing after
    # extracting the frames. Without them only pixel-art scaling, converting and denoising are possible.
    $upscalerError = ''
    $script:GpuList = @()
    if (-not (Test-NoAi $Model)) {
        $upscalerError = Get-BundleError
        if (-not $upscalerError -and -not $script:Upscayl) {
            $upscalerError = 'Upscayl not found. Install it from upscayl.org, or set UPSCAYL_BIN to the path of upscayl-bin.exe (run with -c for details).'
        }
        if (-not $upscalerError -and -not $script:Models) { $upscalerError = "found $script:Upscayl but no models folder next to it; set UPSCAYL_MODELS" }
        if (-not $upscalerError) { $script:GpuList = @(Get-Gpus); if (-not $script:GpuList) { $upscalerError = $NoGpuHelp } }
    }
    if ($upscalerError) {
        if ($Model) { Fail "$upscalerError`n(-m $Nearest or -m $Restore for pixel art, -m $Convert to convert only and -m $DenoiseTask to denoise only work without it.)" }
        # The settings window then offers only those, and says why
        $script:ModelDir = @{ $Nearest = '-'; $Restore = '-'; $Convert = '-'; $DenoiseTask = '-' }; $script:ModelList.Clear()
    }
    if ($script:GpuList) { foreach ($g in @($gpu -split ',' | Where-Object { $_ -and $_ -ne 'auto' })) {
        if (-not @($script:GpuList | Where-Object { ($_ -split ' ', 2)[0] -eq $g })) {
            Fail "there is no GPU $g. Available: $($script:GpuList -join '; ')"
        }
    } }
    $gpuWarn = ''
    if ($script:GpuList -and -not @($script:GpuList | Where-Object { -not (Test-SoftwareGpu $_) })) {
        $gpuWarn = "Only a software Vulkan driver was found ($((($script:GpuList[0]) -split ' ', 2)[1])): upscaling runs on the CPU " +
            "and is very slow. Install your graphics card's driver to use the GPU."
    }
    $quality = $Quality -replace '%$', ''
    if ($quality -and ($quality -notmatch '^\d+$' -or [int]$quality -lt 1 -or [int]$quality -gt 100)) { Fail 'quality must be 1 to 100' }
    $downsampler = if ($Downsampler) { $Downsampler.ToLowerInvariant() } else { '' }
    if ($downsampler -and $Downsamplers -notcontains $downsampler) { Fail "downsampler must be one of: $($Downsamplers -join ' ')" }

    # Remembered choices from the last run
    $confDir = Join-Path ((Get-AppData)) 'upscale-gif'
    $conf = Join-Path $confDir 'settings.json'
    $last = @{ task = 'upscale'; model = ''; format = 'gif'; imageFormat = ''; quality = '80'; downsampler = 'lanczos'; denoiser = 'nlmeans'; denoise = 'medium'; steady = 'off'; dir = [Environment]::GetFolderPath('MyPictures') }
    if (Test-Path -LiteralPath $conf) {
        try {
            $saved = Get-Content -LiteralPath $conf -Raw | ConvertFrom-Json
            foreach ($k in 'task', 'model', 'format', 'imageFormat', 'quality', 'downsampler', 'denoiser', 'denoise', 'steady', 'dir') { if ($saved.PSObject.Properties[$k] -and $saved.$k) { $last[$k] = [string]$saved.$k } }
        } catch { }
    }
    if (-not $script:ModelDir.Contains($last.model) -or $last.model -eq $Convert -or $last.model -eq $DenoiseTask) {
        $last.model = @(@($ModelOrder | Where-Object { $script:ModelDir.Contains($_) }) + @($script:ModelList))[0]
    }

    # --- Choose file ---
    $inputFile = $Path
    if (-not $inputFile) {
        $inputFile = Select-InputFile $last.dir
        if (-not $inputFile) { return 0 }
    }
    if (-not (Test-Path -LiteralPath $inputFile -PathType Leaf)) { Fail "file not found: $inputFile" }
    $inputFile = (Resolve-Path -LiteralPath $inputFile).ProviderPath
    $name = Split-Path $inputFile -Leaf

    # --- Probe ---
    # Use the video stream with the most frames: AVIF files also carry a still image (and
    # alpha) as separate streams, and the animation is the longer one.
    $streams = @(Lines (Invoke-Tool $script:FFprobe @('-v', 'error', '-select_streams', 'v', '-show_entries', 'stream=index,nb_frames',
        '-of', 'csv=p=0:s=|', $inputFile) -Capture).Out | ForEach-Object {
        $p = $_.Split('|'); $n = 0L
        if ($p.Count -lt 2 -or -not [long]::TryParse($p[1], [ref]$n)) { $n = 0L }
        New-Object PSObject -Property @{ Index = [int]$p[0]; Frames = $n }
    })
    if (-not $streams) { Fail "no video found in $name" }
    $best = $streams[0]
    foreach ($s in $streams) { if ($s.Frames -gt $best.Frames) { $best = $s } }
    $vidx = $best.Index; $aidx = $null

    # Animated AVIF keeps transparency in a second track with the same frame count
    $brand = ((Invoke-Tool $script:FFprobe @('-v', 'error', '-show_entries', 'format_tags=major_brand', '-of', 'csv=p=0', $inputFile) -Capture).Out).Trim()
    if ($brand -match '^avi[fs]$' -and $best.Frames -gt 0) {
        $alpha = $streams | Where-Object { $_.Index -gt $vidx -and $_.Frames -eq $best.Frames } | Select-Object -First 1
        if ($alpha) { $aidx = $alpha.Index }
    }

    $info = @{}
    foreach ($l in (Lines (Invoke-Tool $script:FFprobe @('-v', 'error', '-select_streams', "$vidx", '-of', 'default=nw=1', '-show_entries',
        'stream=width,height,avg_frame_rate,sample_aspect_ratio:stream_side_data=rotation', $inputFile) -Capture).Out)) {
        $p = $l.Split([char[]]'=', 2)
        if ($p.Count -eq 2 -and -not $info.Contains($p[0])) { $info[$p[0]] = $p[1].Trim() }
    }
    $srcW = 0L; $srcH = 0L
    if (-not ([long]::TryParse([string]$info['width'], [ref]$srcW) -and [long]::TryParse([string]$info['height'], [ref]$srcH)) -or $srcW -le 0 -or $srcH -le 0) {
        Fail "can't read the picture size of $name"
    }
    # Work with the size as displayed: non-square pixels (anamorphic video; viewers ignore
    # the GIF header's aspect field) and phone videos stored sideways with a rotation flag,
    # which ffmpeg turns upright when decoding.
    $formatName = ((Invoke-Tool $script:FFprobe @('-v', 'error', '-show_entries', 'format=format_name', '-of', 'csv=p=0', $inputFile) -Capture).Out).Trim()
    $sarFixed = $false
    if ([string]$info['sample_aspect_ratio'] -match '^(\d+):(\d+)$' -and [long]$Matches[1] -gt 0 -and [long]$Matches[2] -gt 0 -and $formatName -ne 'gif') {
        $srcW = [long][math]::Round($srcW * [long]$Matches[1] / [long]$Matches[2], [MidpointRounding]::AwayFromZero)
        $sarFixed = $Matches[1] -ne $Matches[2]
    }
    $rotation = ToNum ([string]$info['rotation'])
    # Photos keep their orientation (EXIF) on the frame instead of the stream
    if (-not $rotation) {
        $rotation = ToNum ((Lines (Invoke-Tool $script:FFprobe @('-v', 'error', '-select_streams', "$vidx", '-read_intervals', '%+#1',
            '-show_entries', 'frame_side_data=rotation', '-of', 'default=nw=1:nk=1', $inputFile) -Capture).Out) | Select-Object -First 1)
    }
    if ($null -ne $rotation -and ([long]$rotation) % 180 -ne 0) { $t = $srcW; $srcW = $srcH; $srcH = $t }
    $fallback = 0.1
    $rate = ([string]$info['avg_frame_rate']).Split('/')
    if ($rate.Count -eq 2) {
        $num = ToNum $rate[0]; $den = ToNum $rate[1]
        if ($num -gt 0 -and $den -gt 0) { $fallback = $den / $num }
    }

    # Per-frame durations: gap to the next frame's timestamp, else the frame's own
    # duration, else the average frame time. Zero GIF delays play at 0.1 s in browsers.
    $ts = New-Object Collections.Generic.List[object]; $du = New-Object Collections.Generic.List[object]
    foreach ($l in (Lines (Invoke-Tool $script:FFprobe @('-v', 'error', '-select_streams', "$vidx", '-show_entries',
        'frame=best_effort_timestamp_time,duration_time', '-of', 'compact=p=0', $inputFile) -Capture).Out)) {
        $t = $null; $d = $null
        foreach ($kv in $l.Split('|')) {
            $p = $kv.Split([char[]]'=', 2)
            if ($p[0] -eq 'best_effort_timestamp_time') { $t = ToNum $p[1] }
            if ($p[0] -eq 'duration_time') { $d = ToNum $p[1] }
        }
        $ts.Add($t); $du.Add($d)
    }
    $count = $ts.Count
    if ($count -eq 0) { Fail "no frames found in $name" }
    $durations = New-Object 'double[]' $count
    for ($i = 0; $i -lt $count; $i++) {
        $g = 0.0
        if ($i -lt $count - 1 -and $null -ne $ts[$i] -and $null -ne $ts[$i + 1]) { $g = $ts[$i + 1] - $ts[$i] }
        if ($g -le 0) { $g = if ($null -ne $du[$i] -and $du[$i] -gt 0) { $du[$i] } else { $fallback } }
        if ($g -le 0) { $g = 0.1 }
        $durations[$i] = [double](Num $g)
    }
    $totalSec = ($durations | Measure-Object -Sum).Sum
    $total = Num $totalSec 'F1'
    $fps = Num $(if ($totalSec -gt 0) { $count / $totalSec } else { 0 }) 'F1'
    $maxH = $srcH * 4

    # Temporary space: PNG frames compress to roughly half of raw RGBA; original + upscaled copies
    $workRoot = if ($env:UPSCALE_GIF_TEMP) { $env:UPSCALE_GIF_TEMP } else { [IO.Path]::GetTempPath() }
    if (-not (Test-Path -LiteralPath $workRoot -PathType Container)) { Fail "temporary folder not found: $workRoot" }
    $workRoot = (Resolve-Path -LiteralPath $workRoot).ProviderPath
    $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($workRoot))).AvailableFreeSpace
    $spaceFor = { param($s) [long]($count * $srcW * $srcH * 4 * (1 + $s * $s) / 2) }
    # Until the model is chosen, assume a 4x model (the largest)
    $need = & $spaceFor 4
    $spaceNote = "Needs ~$(Human $need) of temporary space ($(Human $free) free)"

    $model = $Model; $width = $Width; $height = $Height
    $x = [char]0xD7   # multiplication sign

    # A single frame is a still image: it can also be saved as png, jpg or webp
    $still = $count -eq 1
    if (-not $still) {
        $Encoder['webp'] = 'libwebp_anim'
        $FmtDesc['webp'] = 'Animated WebP (full colour, keeps transparency, smaller than GIF)'
    }
    if ($still) {
        $formats = $ImageFormats
        $inExt = [IO.Path]::GetExtension($inputFile).TrimStart('.').ToLowerInvariant() -replace '^jpeg$', 'jpg'
        $defaultFormat = if ($last.imageFormat) { $last.imageFormat } elseif ($ImageFormats -contains $inExt) { $inExt } else { 'png' }
        $about = "$srcW $x $srcH, still image"
    } else {
        $formats = $AnimFormats
        $defaultFormat = $last.format
        $about = "$srcW $x $srcH, $count frames, ${total}s, ~$fps fps"
    }
    if ($formats -notcontains $defaultFormat) { $defaultFormat = $formats[0] }

    # --- Settings window (only for what wasn't given on the command line) ---
    if (-not $model -or -not $format -or (-not $width -and -not $height -and -not (Test-SameSize $model))) {
        # Upscale, or only convert to another format or denoise, at the same size
        $taskValues = @(); $taskItems = @()
        foreach ($t in @($last.task, 'upscale', 'convert', 'denoise')) {
            if ($taskValues -contains $t) { continue }
            if ($t -eq 'upscale') { $taskItems += 'Upscale - make it bigger with the model below' }
            elseif ($t -eq 'convert') { $taskItems += 'Convert - change the format, optionally smaller: no AI' }
            elseif ($t -eq 'denoise') { $taskItems += 'Denoise - reduce grain and noise: same size, no AI' }
            else { continue }
            $taskValues += $t
        }

        # Every model under a heading for its group; a heading can't stay selected, but if it
        # were, it would mean the first model under it. Other models follow a group's own
        # (Get-ModelGroup); new headings come before $OtherGroup.
        $extra = @{}; $extraGroups = @()
        foreach ($m in $script:ModelList) {
            if (Test-KnownModel $m) { continue }
            $g = Get-ModelGroup $m
            if (-not $extra.Contains($g)) { $extra[$g] = @(); $extraGroups += $g }
            $extra[$g] += $m
        }
        $order = @(); $group = ''
        foreach ($m in @($ModelOrder) + @("@$($ModelGroups[4])", $Restore, $Nearest, '@')) {
            if (-not $m.StartsWith('@')) { $order += $m; continue }
            if ($group -and $extra.Contains($group)) { $order += $extra[$group] }
            $group = $m.Substring(1); if ($group) { $order += $m }
        }
        foreach ($g in $extraGroups) {
            if ((@($ModelGroups) + $OtherGroup) -contains $g) { continue }
            $order += "@$g"; $order += $extra[$g]
        }
        $order += "@$OtherGroup"; if ($extra.Contains($OtherGroup)) { $order += $extra[$OtherGroup] }
        $modelValues = @(); $modelItems = @(); $modelHeads = @(); $group = ''
        foreach ($m in $order) {
            if ($m.StartsWith('@')) { $group = $m.Substring(1); continue }
            if (-not $script:ModelDir.Contains($m) -or $m -eq $Convert -or $m -eq $DenoiseTask -or $modelValues -contains $m) { continue }
            if ($group) { $modelHeads += $modelItems.Count; $modelValues += $m; $modelItems += "-- $group --"; $group = '' }
            if ($m -eq $Nearest) { $item = "$m - $NearestDesc" }
            elseif ($m -eq $Restore) { $item = "$m - $RestoreDesc" }
            elseif ($Desc.Contains($m)) { $item = "$m - $($Desc[$m])" }
            else {
                $item = $m; $d = Get-ModelInfo $m 'description'
                if ($d) { $item += " - $d" } elseif (Test-Custom $m) { $item += ' - Custom model' }
                $s = Get-ModelScale $m; if ($s -ne 4) { $item += $(if ($item -ne $m) { ', ' } else { ' - ' }) + "$s$x" }
            }
            $modelValues += $m; $modelItems += $item
        }

        $sizeValues = @(); $sizeItems = @()
        foreach ($f in 4, 3, 2) {
            $sizeValues += (Even ($srcW * $f)); $sizeItems += "$(Even ($srcW * $f)) $x $(Even ($srcH * $f))  ($f$x)"
        }
        foreach ($target in 720, 1080, 1440, 2160) {
            if ($target -le $srcH -or $target -ge $maxH) { continue }
            $w = Even ([math]::Floor($srcW * $target / $srcH))
            $sizeValues += $w; $sizeItems += "$w $x $target  (fits ${target}p)"
        }
        # (for 1x models, which clean up without enlarging)
        $sizeValues += (Even $srcW); $sizeItems += "$(Even $srcW) $x $(Even $srcH)  (1$x, original size)"

        # Convert: the original size ('' keeps it exactly), or smaller ones (largest first; one
        # per width)
        $convertSizeValues = @(''); $convertSizeItems = @("$srcW $x $srcH  (original size)")
        $smaller = @()
        foreach ($p in 75, 50, 33, 25) {
            $w = if ($p -eq 33) { Even ([math]::Floor($srcW / 3)) } else { Even ([math]::Floor($srcW * $p / 100)) }
            $smaller += [pscustomobject]@{ W = $w; H = (Even ([math]::Floor($w * $srcH / $srcW))); L = "$p%"; I = $smaller.Count }
        }
        foreach ($target in 1080, 720, 480, 360) {
            if ($target -ge $srcH) { continue }
            $w = Even ([math]::Floor($srcW * $target / $srcH))
            $smaller += [pscustomobject]@{ W = $w; H = (Even ([math]::Floor($w * $srcH / $srcW))); L = "fits ${target}p"; I = $smaller.Count }
        }
        foreach ($o in ($smaller | Where-Object { $_.W -ge 16 -and $_.H -ge 16 -and $_.W -lt $srcW } | Sort-Object -Property @{ Expression = 'W'; Descending = $true }, @{ Expression = 'I'; Descending = $false })) {
            if ($convertSizeValues -contains $o.W) { continue }
            $convertSizeValues += $o.W; $convertSizeItems += "$($o.W) $x $($o.H)  ($($o.L))"
        }

        $formatValues = @(); $formatItems = @()
        foreach ($f in @($defaultFormat) + @($formats)) {
            if (-not $Encoder.Contains($f) -or -not $script:Encoders.Contains($Encoder[$f]) -or $formatValues -contains $f) { continue }
            $formatValues += $f; $formatItems += "$f - $($FmtDesc[$f])"
        }
        if (-not $formatValues) { Fail 'this ffmpeg build has none of the needed encoders (run with -c)' }

        # Only offer a GPU choice when there is one to make; the default comes first
        $gpuValues = @(); $gpuItems = @()
        if (-not $gpu -and -not $upscalerError) {
            $gpuList = $script:GpuList
            if ($gpuList.Count -gt 1) {
                $first = if ($script:UpscaylGpu) { $script:UpscaylGpu } else { 'auto' }
                foreach ($g in @($first, 'auto') + @($gpuList | ForEach-Object { ($_ -split ' ', 2)[0] })) {
                    if ($gpuValues -contains $g) { continue }
                    if ($g -eq 'auto') { $item = 'auto - Let Upscayl choose' }
                    else {
                        $item = "$g - Upscayl setting"
                        foreach ($l in $gpuList) { $p = $l -split ' ', 2; if ($p[0] -eq $g) { $item = "$g - $($p[1])" } }
                    }
                    $gpuValues += $g; $gpuItems += $item
                }
            }
        }

        $warn = ''
        if ($count -gt 500) { $warn += "`n$count frames: this will take a while. Long videos are better served by a video upscaler such as Video2X." }
        if ($gpuWarn) { $warn += "`n$gpuWarn" }
        if ($upscalerError) { $warn += "`nNo AI upscaling is available, only pixel-art scaling and converting: $upscalerError" }
        if ($need -gt $free) { $warn += "`nNot enough free space in $workRoot." }
        $customHelp = "Custom width: type a width in pixels, e.g. $(Even ($srcW * 3)), to use instead of Output size. " +
            'Height follows the original aspect ratio, and both are rounded to even numbers. ' +
            "Up to $($srcW * 4) px (4$x the original) stays sharp with 4$x models; beyond a model's scale it's stretched. " +
            "$Nearest and $Restore use whole multiples (2$x, 3$x...) of the original, rounding down, with no upper limit. " +
            'When converting, it resizes without AI with the downsampler: sharp when smaller, blurry when larger. Leave empty to use Output size.'
        # Only ask for what the command line didn't settle
        $fields = @(); $keys = @()
        $askSize = -not $width -and -not $height -and -not (Test-SameSize $model)
        # Convert keeps the original size or shrinks it (with the downsampler)
        $askConvertSize = -not $width -and -not $height -and (-not $model -or $model -eq $Convert)
        $sizeTasks = @(); if ($askSize) { $sizeTasks += 'upscale' }; if ($askConvertSize) { $sizeTasks += 'convert' }
        # Convert and Denoise hide what only upscaling uses
        if (-not $model) {
            $fields += @{ Label = 'Task'; Items = $taskItems; Tasks = $taskValues }; $keys += 'task'
            # (the last-used model is selected; item 0 is always a heading)
            $modelSel = [array]::LastIndexOf($modelValues, $last.model); if ($modelSel -lt 1) { $modelSel = 1 }
            $fields += @{ Label = 'Model'; Items = $modelItems; UpscaleOnly = $true; Headers = $modelHeads; Selected = $modelSel }; $keys += 'model'
        }
        if ($askSize) { $fields += @{ Label = 'Output size'; Items = $sizeItems; UpscaleOnly = $true }; $keys += 'size' }
        if ($askConvertSize) {
            $label = if ($askSize) { 'Output size (Convert)' } else { 'Output size' }
            $fields += @{ Label = $label; Items = $convertSizeItems; Shown = @('convert') }; $keys += 'csize'
        }
        if ($sizeTasks) {
            $fields += @{ Label = 'Custom width in pixels (optional)'; Tip = $customHelp; Shown = $sizeTasks }; $keys += 'custom'
            $fields += @{ Note = $customHelp; Shown = $sizeTasks }
        }
        if (-not $format) { $fields += @{ Label = 'Format'; Items = $formatItems; FormatBox = $true }; $keys += 'format' }
        $qualityValues = @()
        if (-not $quality -and $format -ne 'png') {
            foreach ($q in @([int]$last.quality) + @($Qualities)) { if ($qualityValues -notcontains $q) { $qualityValues += $q } }
            $label = 'Quality (higher is better but larger)'; if ($still) { $label += ', not used for PNG' }
            $fields += @{ Label = $label; Items = @($qualityValues | ForEach-Object { "$_%" }); QualityBox = $true }; $keys += 'quality'
        }
        # Only for animated WebP, MP4 and WebM below quality 100 (hidden for other choices)
        $steadyValues = @()
        if (-not $steadyMode -and -not $still -and (-not $format -or @('webp', 'mp4', 'webm') -contains $format) -and $quality -ne '100') {
            foreach ($t in @($last.steady, 'off', 'on')) { if (@('off', 'on') -contains $t -and $steadyValues -notcontains $t) { $steadyValues += $t } }
            $steadyDesc = @{ off = 'each frame compressed as it is'; on = 'still areas kept the same: less shimmer in smooth gradients, slower' }
            $fields += @{ Label = 'Steady still areas (WebP, MP4, WebM below 100%)'; SteadyOnly = $true
                Items = @($steadyValues | ForEach-Object { "$_ - $($steadyDesc[$_])" }) }; $keys += 'steady'
        }
        $downsamplerValues = @()
        if (-not $downsampler -and (-not (Test-NoAi $model) -or $model -eq $Convert)) {
            foreach ($d in @($last.downsampler) + @($Downsamplers)) {
                if ($DownsamplerDesc.Contains($d) -and $downsamplerValues -notcontains $d) { $downsamplerValues += $d }
            }
            $fields += @{ Label = 'Downsampler'; Shown = @('upscale', 'convert')
                Items = @($downsamplerValues | ForEach-Object { "$_ - $($DownsamplerDesc[$_])" }) }; $keys += 'downsampler'
        }
        $denoiserValues = @()
        if (-not $denoiser -and (-not $model -or $model -eq $DenoiseTask)) {
            foreach ($d in @($last.denoiser) + @($Denoisers)) {
                if ($DenoiserDesc.Contains($d) -and $denoiserValues -notcontains $d) { $denoiserValues += $d }
            }
            $fields += @{ Label = 'Denoiser'; DenoiseOnly = -not $model
                Items = @($denoiserValues | ForEach-Object { "$_ - $($DenoiserDesc[$_])" }) }; $keys += 'denoiser'
        }
        $denoiseValues = @()
        if (-not $denoise -and (-not $model -or $model -eq $DenoiseTask)) {
            foreach ($d in @($last.denoise) + @($Denoises)) {
                if ($DenoiseDesc.Contains($d) -and $denoiseValues -notcontains $d) { $denoiseValues += $d }
            }
            $fields += @{ Label = 'Denoise strength'; DenoiseOnly = -not $model
                Items = @($denoiseValues | ForEach-Object { "$_ - $($DenoiseDesc[$_])" }) }; $keys += 'denoise'
        }
        if ($gpuItems) { $fields += @{ Label = 'GPU'; Items = $gpuItems; UpscaleOnly = $true }; $keys += 'gpu' }
        $text = "$name`n$about`n$spaceNote$warn"
        $result = Show-Settings $text $fields
        if ($null -eq $result) { return 0 }
        $answer = @{}
        for ($i = 0; $i -lt $keys.Count; $i++) { $answer[$keys[$i]] = $result[$i] }

        if ($keys -contains 'task') {
            $last.task = $taskValues[$answer.task]
            if ($last.task -eq 'convert') { $model = $Convert }
            if ($last.task -eq 'denoise') { $model = $DenoiseTask }
        }
        if (-not $model) { $model = $modelValues[$answer.model] }
        if (-not $format) { $format = $formatValues[$answer.format] }
        if ($gpuItems) { $gpu = $gpuValues[$answer.gpu] }
        if ($qualityValues) { $quality = [string]$qualityValues[$answer.quality] }
        if ($downsamplerValues) { $downsampler = $downsamplerValues[$answer.downsampler] }
        if ($steadyValues) { $steadyMode = $steadyValues[$answer.steady] }
        if ($denoiserValues) { $denoiser = $denoiserValues[$answer.denoiser] }
        if ($denoiseValues) { $denoise = $denoiseValues[$answer.denoise] }
        if ($askConvertSize -and $model -eq $Convert) {
            $custom = [string]$answer.custom -replace '\s', ''
            if ($custom) { $width = $custom } else { $width = [string]$convertSizeValues[$answer.csize] }
        } elseif ($askSize -and -not (Test-SameSize $model)) {
            $custom = [string]$answer.custom -replace '\s', ''
            if ($custom) { $width = $custom } else { $width = [string]$sizeValues[$answer.size] }
        }
    }

    # (remembered only when chosen)
    if ($steadyMode) { $last.steady = $steadyMode } else { $steadyMode = 'off' }

    # --- Validate and work out the final size ---
    if (-not $script:ModelDir.Contains($model)) { Fail "unknown model '$model'. Available: $($script:ModelList -join ' ') $Nearest $Restore $Convert $DenoiseTask" }
    # nearestMode: whole multiples with nearest neighbour; restoreMode: pixel art brought back
    # to its own pixels first; convertMode: no upscaling
    $nearestMode = $model -eq $Nearest -or $model -eq $Restore
    $restoreMode = $model -eq $Restore
    $convertMode = Test-SameSize $model
    if (-not $gpu) { $gpu = if ($script:UpscaylGpu) { $script:UpscaylGpu } else { 'auto' } }
    if ($nearestMode -or $convertMode) {
        $scale = 1; $maxW = 0; $need = & $spaceFor 0; $gpuWarn = ''
    } else {
        $scale = Get-ModelScale $model
        $maxW = $srcW * $scale; $need = & $spaceFor $scale
    }
    if ($model -eq $DenoiseTask) {
        if (-not $denoise) { $denoise = 'medium' }
        if (-not $denoiser) { $denoiser = 'nlmeans' }
        # (a denoised copy of the frames, as $spaceFor counts them)
        $need += [long]$count * $srcW * $srcH * 2
    } else { $denoise = ''; $denoiser = '' }
    $spaceNote = "Needs ~$(Human $need) of temporary space ($(Human $free) free)"
    if (-not $format) { $format = $defaultFormat }
    if (-not $quality) { $quality = '80' }
    if (-not $downsampler) { $downsampler = 'lanczos' }
    $q = [int]$quality
    if ($format -notmatch '^(gif|mp4|webm|avif|png|jpg|webp)$') { Fail "unsupported format: $format" }
    if (-not $still -and $format -match '^(png|jpg)$') {
        Fail "$format output is for single images, and $name has $count frames (use gif, webp, webm, avif or mp4)"
    }
    if (-not $script:Encoders.Contains($Encoder[$format])) { Fail "this ffmpeg build can't encode $format (missing $($Encoder[$format]))" }
    $pad = ''; $fit = ''
    if ($width) {
        if ($width -notmatch '^\d+$' -or [long]$width -le 0) { Fail 'width must be a whole number' }
        $outW = Even $width; $outH = Even ([math]::Floor([long]$width * $srcH / $srcW))
    } elseif ($height) {
        if ($height -notmatch '^\d+$' -or [long]$height -le 0) { Fail 'height must be a whole number' }
        $outH = Even $height; $outW = Even ([math]::Floor([long]$height * $srcW / $srcH))
    } else {
        # Converting keeps the size as shown. MP4 and WebM need even sizes: an odd one gets a
        # 1-pixel transparent (MP4: black) edge.
        $outW = [long]$srcW; $outH = [long]$srcH; $fit = "${srcW}:${srcH}"
        if ($format -match '^(mp4|webm)$' -and ($outW % 2 -or $outH % 2)) {
            $pad = ",pad=$(Even $outW):$(Even $outH):0:0:black@0"
            $outW = Even $outW; $outH = Even $outH
        }
    }
    $outW = [math]::Max($outW, 2); $outH = [math]::Max($outH, 2)
    $grid = $null; $layer = $null; $frameGrid = $null; $frameA = 0; $frameB = 1; $baseW = $srcW; $baseH = $srcH
    if ($restoreMode -and -not $sarFixed) {
        # Pixel art that was already enlarged is first brought back to its own pixels: each grid
        # cell becomes one pixel, of the colour most common in the cell's middle
        $grid = Get-PixelGrid $inputFile $vidx $srcW $srcH $workRoot
        if ($grid) {
            # (a last cell counts if it shows as many pixels as a cell can, or 80% of one)
            $baseW = [UpscaleGifPixelGrid]::Count($srcW, $grid[2], $grid[0]); $baseH = [UpscaleGifPixelGrid]::Count($srcH, $grid[3], $grid[1])
            $restorer = New-Object UpscaleGifGridRestore ([int]$srcW), ([int]$srcH), $grid[0], $grid[1], $grid[2], $grid[3], ([int]$baseW), ([int]$baseH)
            # Learn the colours from frames spread over the whole animation (up to 2 million
            # pixels), and whether part of it is on a second grid
            $n = [math]::Min([math]::Max([math]::Floor(2000000 / ($srcW * $srcH)), 1), 60)
            $sel = "select=not(mod(n\,$([math]::Floor(($count + $n - 1) / $n))))"
            $f = if ($null -ne $aidx) { @('-filter_complex', "[0:$vidx][0:$aidx]alphamerge,format=rgba,$sel") } else { @('-map', "0:$vidx", '-vf', $sel, '-pix_fmt', 'rgba') }
            $raw = Join-Path $workRoot ('upscale-gif-learn.' + [IO.Path]::GetRandomFileName() + '.rgba')
            $sample = $null
            try {
                $r = Invoke-Tool $script:FFmpeg (@('-nostdin', '-v', 'error', '-i', $inputFile) + $f + @('-fps_mode', 'passthrough', '-frames:v', "$n",
                    '-f', 'rawvideo', '-pix_fmt', 'rgba', '-y', $raw)) -Capture
                if ($r.Code -eq 0 -and (Test-Path -LiteralPath $raw)) { $sample = [IO.File]::ReadAllBytes($raw); $restorer.Learn($sample) }
            } finally { Remove-Item -LiteralPath $raw -Force -ErrorAction SilentlyContinue }
            $enlarged = '{0:0.##}' -f $grid[0]
            $layer = $null; $layerA = 0; $layerB = 1
            # Rounded like the Linux version's
            $inv = [Globalization.CultureInfo]::InvariantCulture
            $f3 = { param($v) @($v | ForEach-Object { [double]::Parse(([double]$_).ToString('F3', $inv), $inv) }) }
            # "A, B" where grid p by q is A/B of the main one (B up to 8, within 1%), or 0, 1
            $fraction = { param($p, $q)
                $ratio = ($p + $q) / ($grid[0] + $grid[1])
                for ($b = 1; $b -le 8; $b++) {
                    $a = [math]::Floor($ratio * $b + 0.5)
                    if ($a -ge 1 -and [math]::Abs($a / $b - $ratio) -le 0.01 * $ratio) { return @($a, $b) }
                }
                return @(0, 1)
            }
            if ($restorer.Layer) {
                $l = & $f3 $restorer.Layer
                # A clear second grid (with square cells of 1.5 px or more) that isn't the main
                # one: not the same size, a whole multiple of it or a whole fraction of it (1/2,
                # 1/3...) with lines on the main grid's lines (a fraction there is what
                # compression in blocks leaves, such as JPEG or lossy WebP of pixel art enlarged 4x)
                $ratio = $l[0] / $grid[0]; $k = [math]::Floor($ratio + 0.5); $same = $false
                if ($k -ge 1 -and [math]::Abs($ratio - $k) -lt 0.03 * $ratio) {
                    $d = ($l[2] - $grid[2]) / $grid[0]; $d -= [math]::Truncate($d); if ($d -lt 0) { $d += 1 }; if ($d -gt 0.5) { $d = 1 - $d }
                    $same = $d -lt 0.15
                }
                $ratio = $grid[0] / $l[0]; $k = [math]::Floor($ratio + 0.5)
                if ($k -ge 2 -and [math]::Abs($ratio - $k) -lt 0.03 * $ratio) {
                    $d = ($l[2] - $grid[2]) / $l[0]; $d -= [math]::Truncate($d); if ($d -lt 0) { $d += 1 }; if ($d -gt 0.5) { $d = 1 - $d }
                    if ($d -lt 0.15) { $same = $true }
                }
                if ($l[4] -ge 0.25 -and $l[5] -ge 0.25 -and $l[0] -ge 1.5 -and [math]::Abs($l[0] - $l[1]) -lt 0.02 * $l[0] -and -not $same) { $layer = $l }
            }
            if ($layer) {
                $ow = [long][math]::Floor(($srcW - $layer[2]) / $layer[0] + 0.2); $oh = [long][math]::Floor(($srcH - $layer[3]) / $layer[1] + 0.2)
                $restorer.SetLayer($layer[0], $layer[1], $layer[2], $layer[3], [int]$ow, [int]$oh)
                # Both layers get whole pixels when the output scale is a multiple of B, where the
                # second grid is A/B of the main one (B up to 8, within 1%): e.g. 3.01/3.49 = 6/7,
                # so at 14x the main pixels are 14 px and the second layer's 12 px
                $layerA, $layerB = & $fraction $layer[0] $layer[1]
                # A speech bubble around that part can have its outline drawn at yet another size
                # and position: the grid it is on, if it gets whole pixels too
                if ($layerA -and $sample) {
                    $restorer.LearnFrame($sample)
                    if ($restorer.Frame) {
                        $g3 = & $f3 $restorer.Frame
                        $fa, $fb = & $fraction $g3[0] $g3[1]
                        if ($fa) {
                            $frameGrid = $g3; $frameA = $fa; $frameB = $fb
                            $ow3 = [long][math]::Floor(($srcW - $g3[2]) / $g3[0] + 0.2); $oh3 = [long][math]::Floor(($srcH - $g3[3]) / $g3[1] + 0.2)
                            $restorer.SetFrame($g3[0], $g3[1], $g3[2], $g3[3], [int]$ow3, [int]$oh3)
                        }
                    }
                }
                Write-Host "Note: this looks like pixel art that was enlarged ${enlarged}x, with a part such as text at $('{0:0.##}' -f $layer[0])x; restoring the original pixels of both."
            } else {
                Write-Host "Note: this looks like pixel art that was enlarged ${enlarged}x; restoring its original ${baseW}x${baseH} pixels."
            }
        }
    }
    if ($nearestMode) {
        # Whole multiples only, so every source pixel becomes the same size square. MP4 and
        # WebM need even sizes: an odd one gets a 1-pixel transparent (MP4: black) edge.
        $scale = if ($width) { [math]::Floor($outW / $baseW) } else { [math]::Floor($outH / $baseH) }
        $scale = [long][math]::Max($scale, 1)
        $step = if ($layer -and $layerA) { $layerB } else { 1 }
        # (with a speech bubble on a grid of its own, a multiple of both)
        $k = $step; while ($k % $frameB) { $k += $step }; $step = $k
        # (with a third grid, a multiple of both)
        $scale = [long][math]::Max([math]::Floor($scale / $step) * $step, $step)
        $req = "${outW}x${outH}"
        $outW = $baseW * $scale; $outH = $baseH * $scale
        if ($format -match '^(mp4|webm)$' -and ($outW % 2 -or $outH % 2)) {
            $pad = ",pad=$(Even $outW):$(Even $outH):0:0:black@0"
            $outW = Even $outW; $outH = Even $outH
        }
        if ($req -ne "${outW}x${outH}") {
            $why = if ($step -gt 1) { " (here of ${step}x, so that the layers have whole pixels)" } else { '' }
            Write-Host "Note: nearest neighbour uses whole multiples of ${baseW}x${baseH}${why}: ${outW}x${outH} (${scale}x) instead of $req."
        }
    }
    if ($need -gt $free) { Fail "not enough space in ${workRoot}: $spaceNote" }
    if ($convertMode) {
        if ($outW -gt $srcW) { Write-Host "Note: converting without upscaling: ${outW}px is wider than the original, so it's stretched." }
    } elseif (-not $nearestMode -and $outW -gt $maxW) {
        Write-Host "Note: ${outW}px is wider than the model's ${scale}x (${maxW}px); the last step will enlarge."
    }
    if (-not $nearestMode -and -not $convertMode -and $scale -gt 4) {
        Write-Host "Note: Upscayl keeps transparency only with models up to 4x; with this ${scale}x model, transparent areas become black."
    }

    $outFile = $Output
    if (-not $outFile) {
        $outFile = Join-Path (Split-Path $inputFile) ('{0}_{1}x{2}.{3}' -f [IO.Path]::GetFileNameWithoutExtension($inputFile), $outW, $outH, $format)
    }
    $outFile = [IO.Path]::GetFullPath([IO.Path]::Combine((Get-Location).ProviderPath, $outFile))
    $same = if ($OnWindows) { $outFile -ieq $inputFile } else { $outFile -ceq $inputFile }
    if ($same) { Fail 'output would overwrite the input' }
    $outDir = Split-Path $outFile
    if (-not (Test-Path -LiteralPath $outDir -PathType Container)) { Fail "folder not found: $outDir" }

    try {
        if (-not (Test-Path -LiteralPath $confDir)) { [void](New-Item -ItemType Directory -Path $confDir) }
        if ($still) { $last.imageFormat = $format } else { $last.format = $format }
        if ($format -ne 'png') { $last.quality = $quality }
        if (-not $nearestMode -and (-not $convertMode -or $width -or $height)) { $last.downsampler = $downsampler }
        if ($denoise) { $last.denoise = $denoise; $last.denoiser = $denoiser }
        if (-not $convertMode) { $last.model = $model }
        @{ task = $last.task; model = $last.model; format = $last.format; imageFormat = $last.imageFormat; quality = $last.quality; downsampler = $last.downsampler; denoiser = $last.denoiser; denoise = $last.denoise; steady = $last.steady; dir = (Split-Path $inputFile) } |
            ConvertTo-Json | Set-Content -LiteralPath $conf -Encoding UTF8
    } catch { }

    Write-Host "Input:  $($about -replace " $x ", 'x')"
    $qNote = if ($format -eq 'png') { '' } else { ", quality $q%" }
    $steadyApplies = $steadyMode -eq 'on' -and @('webp', 'mp4', 'webm') -contains $format -and $count -ge 2 -and -not $nearestMode -and $q -lt 100
    if ($steadyApplies) { $qNote += ', steady still areas' }
    if ($nearestMode) {
        if ($format -eq 'webp') { $qNote = ', lossless' }
        $how = if ($restoreMode) { 'pixel art restore' } else { 'nearest neighbour' }
        Write-Host "Output: ${outW}x${outH} $format$qNote, $how (${scale}x)"
    } elseif ($denoise) {
        Write-Host "Output: ${outW}x${outH} $format$qNote, $denoise $denoiser denoising without upscaling"
    } elseif ($convertMode) {
        $how = if ($width -or $height) { ", $downsampler scaling" } else { '' }
        Write-Host "Output: ${outW}x${outH} $format$qNote, converted without upscaling$how"
    } else {
        Write-Host "Output: ${outW}x${outH} $format$qNote, model $model (${scale}x), $downsampler downsampling, GPU $gpu"
    }
    if ($gpuWarn) { Write-Host "Note: $gpuWarn" }

    # Remove work folders left behind by runs that were killed (e.g. the window was closed)
    Get-ChildItem -LiteralPath $workRoot -Directory -Filter 'upscale-gif.*' -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-2) } |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }

    $work = Join-Path $workRoot ('upscale-gif.' + [IO.Path]::GetRandomFileName().Replace('.', ''))
    $frames = Join-Path $work 'frames'; $upscaled = Join-Path $work 'upscaled'
    [void](New-Item -ItemType Directory -Path $frames, $upscaled)
    # Nearest neighbour and converting scale the original frames while encoding
    if ($nearestMode -or $convertMode) { $upscaled = $frames }
    try {
        if ($Dialogs -and $OnWindows) { Open-ProgressWindow $name }
        # --- Extract (lossless PNG, every frame, transparency kept) ---
        Write-Host 'Extracting frames...'
        $pattern = Join-Path $frames '%06d.png'
        if ($null -ne $aidx) {
            $a = @('-nostdin', '-v', 'error', '-i', $inputFile, '-filter_complex', "[0:$vidx][0:$aidx]alphamerge,format=rgba", '-fps_mode', 'passthrough', $pattern)
        } else {
            $a = @('-nostdin', '-v', 'error', '-i', $inputFile, '-map', "0:$vidx", '-fps_mode', 'passthrough', '-pix_fmt', 'rgba', $pattern)
        }
        # upscayl-bin keeps transparency only up to 4x: with an 8x model the result would be
        # fully transparent, so such models get the frames without it (transparent areas black)
        if (-not $nearestMode -and -not $convertMode -and $scale -gt 4) {
            $merge = if ($null -ne $aidx) { "[0:$aidx]alphamerge," } else { '' }
            $a = @('-nostdin', '-v', 'error', '-i', $inputFile, '-filter_complex', "[0:$vidx]${merge}format=rgba,premultiply=inplace=1,format=rgb24", '-fps_mode', 'passthrough', $pattern)
        }
        $w = New-Watch 0 3 'Reading frame {0} of {1}' $count -Dir $frames
        if ((Invoke-Tool $script:FFmpeg $a -Watch $w).Code -ne 0) { Fail 'ffmpeg could not read the frames' }
        $extracted = @(Get-ChildItem -LiteralPath $frames -Filter '*.png').Count
        if ($extracted -ne $count) {
            Write-Host "Note: decoded $extracted frames (probe saw $count); spacing them evenly over ${total}s."
            if ($extracted -eq 0) { Fail "no frames could be decoded from $name" }
            $d = [double](Num ($totalSec / $extracted))
            $durations = New-Object 'double[]' $extracted
            for ($i = 0; $i -lt $extracted; $i++) { $durations[$i] = $d }
            $count = $extracted
        }

        # --- Denoise task (colour only; the original alpha is put back unchanged) ---
        $pre = 3
        if ($denoise) {
            Write-Host "Denoising $count frames ($denoiser, $denoise)..."
            # The progress bar's share for denoising, by how slow the filter is next to encoding
            $pre = if ($denoiser -ne 'nlmeans') { 30 } elseif ($denoise -eq 'strong') { 60 } else { 45 }
            $dn = Join-Path $work 'denoised'
            [void](New-Item -ItemType Directory -Path $dn)
            $script:UpClock = [Diagnostics.Stopwatch]::StartNew()
            $a = @('-nostdin', '-v', 'error', '-framerate', '25', '-i', (Join-Path $frames '%06d.png'), '-filter_complex',
                "format=rgba,split[c][a];[c]format=yuv444p,$($DenoiseFilter["${denoiser}:$denoise"]),format=rgba[d];[a]alphaextract[m];[d][m]alphamerge",
                '-fps_mode', 'passthrough', '-start_number', '1', (Join-Path $dn '%06d.png'))
            $w = New-Watch 3 $pre 'Denoising frame {0} of {1}' $count -Dir $dn -Eta 'eta'
            if ((Invoke-Tool $script:FFmpeg $a -Watch $w).Code -ne 0) { Fail 'ffmpeg could not denoise the frames' }
            $done = @(Get-ChildItem -LiteralPath $dn -Filter '*.png').Count
            if ($done -ne $count) { Fail "denoised $done of $count frames" }
            Remove-Item -LiteralPath $frames -Recurse -Force
            Move-Item -LiteralPath $dn -Destination $frames
        }

        # --- Restore enlarged pixel art ---
        if ($grid) {
            Write-Host 'Restoring the original pixels...'
            $restored = Join-Path $work 'upscaled'
            $framesIn = Join-Path $frames '%06d.png'
            $job = $restorer
            $layerDir = Join-Path $work 'layer'
            $layerArgs = $null
            if ($layer) {
                [void](New-Item -ItemType Directory -Path $layerDir)
                $layerArgs = (@('-nostdin', '-v', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', "${ow}x${oh}", '-i', '-',
                    '-start_number', '1', (Join-Path $layerDir '%06d.png')) | ForEach-Object { Format-Arg $_ }) -join ' '
            }
            $frameDir = Join-Path $work 'frame'
            $frameArgs = $null
            # "width, height, x, y" of a layer at the output size
            $rnd = { param($v) [long][math]::Round($v, [MidpointRounding]::AwayFromZero) }
            $place = { param($g, $n, $m, $la, $lb)
                if ($la) { $t = $scale * $la / $lb; $pw = $n * $t; $ph = $m * $t }
                else { $pw = & $rnd ($n * $g[0] * $scale / $grid[0]); $ph = & $rnd ($m * $g[1] * $scale / $grid[1]) }
                @($pw, $ph, (& $rnd (($g[2] + $n * $g[0] / 2 - $grid[2]) * $scale / $grid[0] - $pw / 2)),
                    (& $rnd (($g[3] + $m * $g[1] / 2 - $grid[3]) * $scale / $grid[1] - $ph / 2)))
            }
            if ($layer) {
                [void](New-Item -ItemType Directory -Path $frameDir)
                # (on its own grid with whole pixels, or else the source at the output's pixels per
                # source pixel)
                if ($frameGrid) { $fw, $fh, $fx3, $fy3 = & $place $frameGrid $ow3 $oh3 $frameA $frameB; $fs = "${ow3}x${oh3}" }
                else { $fw, $fh, $fx3, $fy3 = & $place @(1, 1, 0, 0) $srcW $srcH 0 1; $fs = "${srcW}x${srcH}" }
                $frameArgs = (@('-nostdin', '-v', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', $fs, '-i', '-',
                    '-start_number', '1', (Join-Path $frameDir '%06d.png')) | ForEach-Object { Format-Arg $_ }) -join ' '
            }
            $job.Start($script:FFmpeg,
                ((@('-nostdin', '-v', 'error', '-i', $framesIn, '-f', 'rawvideo', '-pix_fmt', 'rgba', '-') | ForEach-Object { Format-Arg $_ }) -join ' '),
                ((@('-nostdin', '-v', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', "${baseW}x${baseH}", '-i', '-',
                    '-start_number', '1', (Join-Path $restored '%06d.png')) | ForEach-Object { Format-Arg $_ }) -join ' '), $layerArgs, $frameArgs)
            $script:UpClock = [Diagnostics.Stopwatch]::StartNew()
            $w = New-Watch 3 $(if ($layer) { 42 } else { 50 }) 'Restoring pixels, frame {0} of {1}' $count -Dir $restored -Eta 'eta'
            $next = [DateTime]::MinValue
            try {
                while (-not $job.Done) {
                    if ($script:ProgressWindow) { [Windows.Forms.Application]::DoEvents() }
                    if ($script:Cancelled) { Fail 'cancelled' }
                    if ([DateTime]::UtcNow -ge $next) { Update-Watch $w; $next = [DateTime]::UtcNow.AddMilliseconds(500) }
                    Start-Sleep -Milliseconds 100
                }
            } finally { if (-not $job.Done) { $job.Cancel() } }
            if ($job.Error) { Fail "could not restore the pixel art's original pixels: $($job.Error)" }
            $done = @(Get-ChildItem -LiteralPath $restored -Filter '*.png').Count
            if ($done -ne $count) { Fail "restored $done of $count frames" }
            $upscaled = $restored
            if ($layer) {
                # Both layers at the output size, each with its own whole pixels: the second
                # layer's pixels are its grid size times the output's pixels per source pixel
                $lw, $lh, $lx, $ly = & $place $layer $ow $oh $layerA $layerB
                $combined = Join-Path $work 'combined'
                [void](New-Item -ItemType Directory -Path $combined)
                # A speech bubble around it goes between the two (transparent where there is none)
                $a = @('-nostdin', '-v', 'error', '-framerate', '25', '-i', (Join-Path $restored '%06d.png'), '-framerate', '25', '-i', (Join-Path $frameDir '%06d.png'),
                    '-framerate', '25', '-i', (Join-Path $layerDir '%06d.png'),
                    '-filter_complex', "[0:v]scale=$($baseW * $scale):$($baseH * $scale):flags=neighbor[a];[1:v]scale=${fw}:${fh}:flags=neighbor[f];[a][f]overlay=x=${fx3}:y=${fy3}:format=rgb[m];[2:v]scale=${lw}:${lh}:flags=neighbor[b];[m][b]overlay=x=${lx}:y=${ly}:format=rgb,format=rgba",
                    '-fps_mode', 'passthrough', '-start_number', '1', (Join-Path $combined '%06d.png'))
                $w = New-Watch 42 50 'Adding the second layer, frame {0} of {1}' $count -Dir $combined
                if ((Invoke-Tool $script:FFmpeg $a -Watch $w).Code -ne 0) { Fail 'could not combine the layers' }
                $upscaled = $combined
            }
        }

        # --- Upscale ---
        if (-not $nearestMode -and -not $convertMode) {
            Write-Host "Upscaling $count frames with $model..."
            $log = Join-Path $work 'upscayl.log'
            $a = @('-i', $frames, '-o', $upscaled, '-m', $script:ModelDir[$model], '-n', $model, '-z', "$scale", '-s', "$scale")
            if ($gpu -ne 'auto') { $a += '-g', $gpu }
            # Saving the PNGs is the slow part with Upscayl's default of 2 saving threads; one per
            # CPU thread made upscaling 2-5x faster without using more memory. -j takes one GPU
            # thread count per GPU.
            $procs = if ($gpu -eq 'auto') { '2' } else { (@($gpu.Split(',') | ForEach-Object { '2' })) -join ',' }
            $savers = [math]::Min([math]::Max([Environment]::ProcessorCount, 2), 16)
            $a += '-j', "2:${procs}:$savers", '-f', 'png'
            # Upscayl keeps every upscaled frame in memory until it's saved, and saving is slower
            # than upscaling, so a long run of large frames can fill the memory (about 9 bytes per
            # output pixel per frame were measured). The frames then go in batches that fit in a
            # third of the memory available now; each batch restarts Upscayl (a few seconds). Each
            # batch is moved to its own folder, so the disk space taken is freed as it goes.
            $avail = Get-AvailableMemory
            $batch = [long][math]::Floor($avail / 3 / ([double]$srcW * $scale * $srcH * $scale * 9))
            if ($batch -lt 2) { $batch = 2 }
            if ($batch -lt $count) { Write-Host "Upscaling in batches of $batch frames, to fit in memory." }
            $script:UpClock = [Diagnostics.Stopwatch]::StartNew()
            $w = New-Watch 3 85 'Upscaling frame {0} of {1}' $count -Dir $upscaled -Eta 'eta'
            if ($batch -ge $count) {
                $r = Invoke-Tool $script:Upscayl $a -Log $log -Watch $w
            } else {
                $b = Join-Path $work 'batch'
                for ($i = 1; $i -le $count; $i += $batch) {
                    if (Test-Path -LiteralPath $b) { Remove-Item -LiteralPath $b -Recurse -Force }
                    [void](New-Item -ItemType Directory -Path $b)
                    for ($n = $i; $n -lt $i + $batch -and $n -le $count; $n++) {
                        $f = '{0:D6}.png' -f $n
                        Move-Item -LiteralPath (Join-Path $frames $f) -Destination (Join-Path $b $f)
                    }
                    $ab = @($a); $ab[1] = $b
                    $r = Invoke-Tool $script:Upscayl $ab -Log $log -Watch $w
                    if ($r.Code -ne 0) { break }
                }
                Remove-Item -LiteralPath $b -Recurse -Force -ErrorAction SilentlyContinue
            }
            $tail = { (Get-Content -LiteralPath $log -Tail 20) -join "`n" }
            if ($r.Code -ne 0) { Write-Host (& $tail); Fail 'Upscayl failed' }
            $done = @(Get-ChildItem -LiteralPath $upscaled -Filter '*.png').Count
            if ($done -ne $count) { Write-Host (& $tail); Fail "Upscayl produced $done of $count frames" }
        }

        # --- Reassemble with each frame's original timing ---
        # The concat demuxer takes its time base from the images (1/25 s by default), which
        # would round every timestamp to 0.04 s; 1/90000 s is exact for all common frame rates.
        # The frames' own lengths aren't kept (each lasts one tick; only the start times count),
        # so the last frame's length is set afterwards: GIF with the final delay, WebP in the
        # file (Edit-WebpTiming), and MP4, WebM and AVIF on its packet ($lastFrameFix).
        $sb = New-Object Text.StringBuilder
        $frame = {
            param($n)
            $p = (Join-Path $upscaled ('{0:D6}.png' -f $n)).Replace('\', '/').Replace("'", "'\''")
            [void]$sb.Append("file '$p'`noption framerate 90000`n")
        }
        $list = Join-Path $work 'frames.txt'
        $writeList = {
            [void]$sb.Clear()
            for ($i = 0; $i -lt $count; $i++) {
                & $frame ($i + 1)
                [void]$sb.Append("duration $(Num $durations[$i])`n")
            }
            [IO.File]::WriteAllText($list, $sb.ToString(), (New-Object Text.UTF8Encoding $false))
        }
        & $writeList
        $finalDelay = [string][long][math]::Round($durations[$count - 1] * 100, [MidpointRounding]::AwayFromZero)
        # The last frame's length goes on the packets that end the video: the last one shown,
        # and in MP4 also the last one stored when that's another one (with H.264 B-frames), so
        # that the length and the average frame rate players report are exact. (When it's the
        # same one, the length wins; the average MP4 reports can then be a little off.) A copy
        # of the last frame added instead made the frame count one too many. setts keeps PTS
        # and DTS as they are.
        $sum = 0.0; foreach ($d in $durations) { $sum += $d }
        $lastStart = Num ($sum - $durations[$count - 1]); $totalS = Num $sum
        $lastFrameFix = @('-bsf:v', "setts=pts=PTS:dts=DTS:duration=if(gte(PTS*TB\,$lastStart-0.0005)\,($totalS-$lastStart)/TB\,if(eq(N\,$($count - 1))\,$totalS/TB-DTS+STARTDTS\,DURATION))")

        Write-Host "Encoding $format..."
        $resize = "scale=$(if ($fit) { $fit } else { "${outW}:${outH}" }):flags=$downsampler,setsar=1$pad"
        $dither = 'sierra2_4a'; $encFrom = 85
        if ($convertMode) { $encFrom = $pre; if (-not $denoise) { $script:UpClock = [Diagnostics.Stopwatch]::StartNew() } }
        if ($nearestMode) {
            $resize = "scale=$($baseW * $scale):$($baseH * $scale):flags=neighbor,setsar=1$pad"
            # Pixel art keeps its colours: no dithering in GIFs, and lossless WebP (lossy WebP
            # smears colour across the hard edges). Encoding is the rest of the work.
            $dither = 'none'
            if ($grid) { $encFrom = 50 } else { $encFrom = 3; $script:UpClock = [Diagnostics.Stopwatch]::StartNew() }
        }
        $progressFile = Join-Path $work 'progress.txt'
        $in = @('-nostdin', '-v', 'error', '-nostats', '-progress', $progressFile, '-stats_period', '0.5', '-y', '-f', 'concat', '-safe', '0', '-i', $list)
        # The frames start at 0; when the picture starts later than the audio, skip that
        # much audio so they stay in sync
        $first = ToNum ((Lines (Invoke-Tool $script:FFprobe @('-v', 'error', '-select_streams', "$vidx", '-read_intervals', '%+#1',
            '-show_entries', 'frame=best_effort_timestamp_time', '-of', 'default=nw=1:nk=1', $inputFile) -Capture).Out) | Select-Object -First 1)
        $start = ToNum ((Invoke-Tool $script:FFprobe @('-v', 'error', '-show_entries', 'format=start_time', '-of', 'default=nw=1:nk=1', $inputFile) -Capture).Out.Trim())
        $audio = @()
        if ($null -ne $first -and $null -ne $start -and $first - $start -gt 0.001) { $audio += '-ss', (Num ($first - $start)) }
        $audio += '-i', $inputFile, '-map', '0:v', '-map', '1:a:0?'
        # Quality (1-100) on each encoder's own scale; 80 gives the earlier defaults. 100 is
        # lossless for WebP, 256 colours for GIF from 80 up.
        $qmap = { param($a, $b, $lo, $hi) [int][math]::Min($hi, [math]::Max($lo, [math]::Floor($a - $q * $b + 0.5))) }
        $crfX264 = & $qmap 51 0.4375 0 51; $crfVp9 = & $qmap 63 0.5625 0 63; $crfAom = & $qmap 63 0.5375 0 63
        $qJpeg = & $qmap 31 0.3 1 31; $gifColors = & $qmap 0 -3.2 2 256
        # GIF stores a pixel that hasn't changed since the last frame almost for free, but AI
        # upscaling redraws still areas slightly differently every frame, and video noise does
        # the same. So below 100, a pixel within a few levels of the previous frame's (4 at 80,
        # up to 20 at 0) keeps that frame's colour: AI output often ends up a third of the size.
        # Pixel art is left exact.
        $hold = & $qmap 20 0.2 0 20   # 80 -> 4
        if ($count -lt 2 -or $nearestMode -or $format -ne 'gif') { $hold = 0 }
        # -s on: lossy WebP compresses every frame on its own, so the slightly different redraws of
        # still areas give slightly different artifacts each frame, a shimmer in smooth gradients;
        # MP4 and WebM reuse the previous frame, but at high quality copy those differences
        # faithfully. A hold of 2 makes still areas the same in every frame, so their artifacts stay
        # put too (and high-quality MP4 often comes out much smaller). AVIF is about as steady without it.
        if ($steadyApplies) { $hold = 2 }
        # Error diffusion also spreads every change into the still pixels around it; below 80 an
        # ordered dither keeps still pixels the same (video often a fifth of the size), at the cost
        # of a fine pattern and a little banding
        if (-not $nearestMode -and $q -lt 80) { $dither = 'bayer:bayer_scale=3' }
        if ($hold) {
            # Each frame at the output size, with the pixels within $hold levels of the previous
            # (already steadied) frame taken from it. Exact: the masks are 0 or 255, applied with and/or.
            $held = Join-Path $work 'held'
            [void](New-Item -ItemType Directory -Path $held)
            $t = "if(gt(abs(x-y)\,$hold)\,255\,0)"
            # (without the padding of odd MP4/WebM sizes: the encoding resizes and pads these frames again)
            $r = $resize; if ($pad -and $r.EndsWith($pad)) { $r = $r.Substring(0, $r.Length - $pad.Length) }
            $g = "[0:v]$r,format=gbrap,split[n1][n2];[1:v]format=gbrap,split[p1][p2];" +
                "[n1][p1]lut2=c0=${t}:c1=${t}:c2=${t}:c3=$t,extractplanes=g+b+r+a[g][b][r][a];" +
                "[g][b]blend=all_mode=lighten[m1];[m1][r]blend=all_mode=lighten[m2];[m2][a]blend=all_mode=lighten,split=4[q0][q1][q2][q3];" +
                "[q0][q1][q2][q3]mergeplanes=format=gbrap:map0s=0:map1s=1:map2s=2:map3s=3:map1p=0:map2p=0:map3p=0,split[ma][mb];" +
                "[mb]lut=c0=255-val:c1=255-val:c2=255-val:c3=255-val[mi];" +
                "[n2][ma]blend=all_mode=and[x];[p2][mi]blend=all_mode=and[y];[x][y]blend=all_mode=or,format=rgba"
            $mid = [int][math]::Floor(($encFrom + 100) / 2)
            $w = New-Watch $encFrom $mid 'Preparing frame {0} of {1}' $count -Dir $held
            $prev = $null
            for ($i = 1; $i -le $count; $i++) {
                if ($script:ProgressWindow) { [Windows.Forms.Application]::DoEvents() }
                if ($script:Cancelled) { Fail 'cancelled' }
                Update-Watch $w
                $f = Join-Path $upscaled ('{0:D6}.png' -f $i); $o = Join-Path $held ('{0:D6}.png' -f $i)
                $a = if ($prev) { @('-nostdin', '-v', 'error', '-i', $f, '-i', $prev, '-filter_complex', $g, '-compression_level', '1', $o) }
                else { @('-nostdin', '-v', 'error', '-i', $f, '-vf', "$r,format=rgba", '-compression_level', '1', $o) }
                if ((Invoke-Tool $script:FFmpeg $a).Code -ne 0) { Fail 'ffmpeg could not prepare the frames' }
                $prev = $o
            }
            $upscaled = $held; $encFrom = $mid
            & $writeList
        }
        $webpOpts = if ($q -lt 100 -and -not $nearestMode) { @('-quality', "$q") } else { @('-lossless', '1', '-quality', '100') }
        $single = if ($still) { @('-frames:v', '1') } else { @() }   # a still AVIF, not a one-frame animation
        switch ($format) {
            'gif' {
                # The palette comes from a first pass over all the frames: done in one pass,
                # ffmpeg keeps every frame in memory until the palette is ready (tens of GB for
                # long or large animations). The result is the same.
                $palette = Join-Path $work 'palette.png'
                $palTo = [int][math]::Floor(($encFrom + 100) / 2)
                $p = $in + @('-filter_complex', "[0:v]$resize,split[a][b];[a]palettegen=reserve_transparent=1:max_colors=$gifColors[p]",
                    '-map', '[b]', '-fps_mode', 'passthrough', '-f', 'null', '-', '-map', '[p]', '-update', '1', $palette)
                $w = New-Watch $encFrom $palTo 'Choosing the GIF colours, frame {0} of {1}' $count -ProgressFile $progressFile -Eta 'eta-started'
                if ((Invoke-Tool $script:FFmpeg $p -Watch $w).Code -ne 0) { Fail "ffmpeg could not encode $format" }
                Remove-Item -LiteralPath $progressFile -ErrorAction SilentlyContinue
                $encFrom = $palTo
                $a = $in + @('-i', $palette, '-fps_mode', 'vfr', '-filter_complex',
                    "[0:v]$resize[v];[v][1:v]paletteuse=dither=${dither}:alpha_threshold=128",
                    '-loop', '0', '-final_delay', $finalDelay, '-f', 'gif', $outFile)
            }
            'mp4' {
                # H.264 has no alpha: transparent areas become black
                $a = $in + $audio + @('-fps_mode', 'vfr', '-vf', "$resize,format=rgba,premultiply=inplace=1,format=yuv420p",
                    '-c:v', 'libx264', '-preset', 'slow', '-crf', "$crfX264") + $lastFrameFix + @('-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart', '-f', 'mp4', $outFile)
            }
            'webm' {
                $opus = if ($script:Encoders.Contains('libopus')) { 'libopus' } else { 'libvorbis' }
                $a = $in + $audio + @('-fps_mode', 'vfr', '-vf', $resize, '-pix_fmt', 'yuva420p',
                    '-c:v', 'libvpx-vp9', '-crf', "$crfVp9", '-b:v', '0', '-row-mt', '1', '-auto-alt-ref', '0') + $lastFrameFix + @('-c:a', $opus, '-b:a', '160k', '-f', 'webm', $outFile)
            }
            'avif' {
                # AVIF stores transparency as a second AV1 stream
                $a = $in + @('-fps_mode', 'vfr', '-filter_complex', "[0:v]$resize,format=yuva444p,split[c][a];[a]alphaextract[al]",
                    '-map', '[c]', '-map', '[al]', '-c:v', 'libaom-av1', '-crf', "$crfAom", '-cpu-used', '6', '-row-mt', '1', '-pix_fmt:0', 'yuv444p') + $single + $lastFrameFix + @('-f', 'avif', $outFile)
            }
            'png' {
                $a = $in + @('-vf', $resize, '-frames:v', '1', '-update', '1', '-f', 'image2', $outFile)
            }
            'jpg' {
                # JPEG has no alpha: transparent areas become white
                $a = $in + @('-filter_complex',
                    "color=white:s=${outW}x${outH},format=rgb24[bg];[0:v]$resize[fg];[bg][fg]overlay=shortest=1:format=auto,scale=out_range=full,format=yuv444p",
                    '-c:v', 'mjpeg', '-q:v', "$qJpeg", '-qmin', '1', '-color_range', 'pc', '-frames:v', '1', '-update', '1', '-f', 'image2', $outFile)
            }
            'webp' {
                if ($still) {
                    $a = $in + @('-vf', $resize, '-c:v', 'libwebp') + $webpOpts + @('-frames:v', '1', '-f', 'webp', $outFile)
                } elseif ($q -lt 100 -and -not $nearestMode) {
                    # Lossy: every frame is encoded whole (libwebp, muxed by ffmpeg). libwebp_anim would
                    # keep 8x8 blocks of the previous frame where the colours differ only a little, and
                    # in smooth gradients those stale blocks show as blockiness at any quality.
                    $a = $in + @('-fps_mode', 'vfr', '-vf', $resize, '-pix_fmt', 'yuva420p', '-c:v', 'libwebp') + $webpOpts + @('-loop', '0', '-f', 'webp', $outFile)
                } else {
                    # Lossless: libwebp_anim stores only what changed, exactly
                    $a = $in + @('-fps_mode', 'vfr', '-vf', $resize, '-pix_fmt', 'bgra', '-c:v', 'libwebp_anim') + $webpOpts + @('-loop', '0', '-f', 'webp', $outFile)
                }
            }
        }
        $w = New-Watch $encFrom 100 "Encoding $format, frame {0} of {1}" $count -ProgressFile $progressFile -Eta 'eta-started'
        if ((Invoke-Tool $script:FFmpeg $a -Watch $w).Code -ne 0) { Fail "ffmpeg could not encode $format" }
        if ($format -eq 'webp' -and -not $still) {
            Edit-WebpTiming $outFile ([long][math]::Round(($durations | Measure-Object -Sum).Sum * 1000, [MidpointRounding]::AwayFromZero)) -Replace:($q -lt 100 -and -not $nearestMode)
        }
        if ($format -eq 'webm') { Edit-WebmDefaultDuration $outFile }
    } finally {
        Close-Progress
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }

    $msg = "Saved $(Split-Path $outFile -Leaf) ($(Human (Get-Item -LiteralPath $outFile).Length))"
    Write-Host $msg
    if ($Dialogs -and $OnWindows) {
        if ((Show-Message "$msg`n`nShow it in its folder?" 'Information' 'YesNo') -eq 'Yes') {
            Start-Process explorer.exe -ArgumentList "/select,`"$outFile`""
        }
    }
    return 0
}

try {
    $code = Invoke-Main
} catch {
    if ($script:Cancelled) {
        Write-Host 'Cancelled.'
        $code = 130
    } else {
        $msg = $_.Exception.Message
        [Console]::Error.WriteLine("upscale-gif: $msg")
        if ($Dialogs -and $OnWindows) { try { [void](Show-Message $msg 'Error') } catch { } }
        $code = 1
    }
}
exit $code
