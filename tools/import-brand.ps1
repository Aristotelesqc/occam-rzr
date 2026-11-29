# Imports a brand export (the occam-rzr-assets folder: svg/ and png/) into the repository:
#   assets/brand/*.svg                 the vector masters, as exported
#   assets/logo.png, logo-64.png       large logo and the editor's favicon
#   site/logo.png, logo.webp, favicon.png
#   docs/banner.png, banner-light.png  README banner (the export's @2x PNGs)
#   assets/occam.ico                   app icon
#   assets/tray-on-dark.ico            tray glyph for a dark taskbar
#   assets/tray-on-light.ico           tray glyph for a light taskbar
# The exported PNGs are used as they are. Sizes the export doesn't ship (20 and 40 px for the app
# icon; 20 to 64 px for the tray glyphs, which come in 16, 24 and 32) are rendered from the SVG
# masters by tools/brand/render.html in headless Microsoft Edge (or Chrome).
#
#   powershell -ExecutionPolicy Bypass -File tools\import-brand.ps1 -From path\to\occam-rzr-assets
param(
    [Parameter(Mandatory = $true)][string]$From,
    [string]$Browser = ""
)
$ErrorActionPreference = "Stop"

$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$From = (Resolve-Path $From).Path
foreach ($dir in "svg", "png\icon-dark", "png\tray", "png\banners") {
    if (-not (Test-Path (Join-Path $From $dir))) { throw "$From has no $dir folder; is it a brand export?" }
}
if (-not $Browser) {
    $Browser = @(
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
    ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if (-not $Browser) { throw "No Edge or Chrome found; pass -Browser." }
}

function Copy-Asset([string]$src, [string]$dest) {
    $d = Join-Path $root $dest
    New-Item -ItemType Directory -Force (Split-Path $d) | Out-Null
    Copy-Item -Force (Join-Path $From $src) $d
    "copied $dest"
}

function Write-Ico([object[]]$entries, [string]$path) {
    # entries: @{ Size = n; Png = bytes }. Every entry is stored as PNG, smallest first.
    $entries = $entries | Sort-Object { $_.Size }
    $out = New-Object IO.MemoryStream
    $w = New-Object IO.BinaryWriter $out
    $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$entries.Count)
    $offset = 6 + 16 * $entries.Count
    foreach ($e in $entries) {
        $s = $e.Size
        $w.Write([byte]($s % 256)); $w.Write([byte]($s % 256)); $w.Write([byte]0); $w.Write([byte]0)
        $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$e.Png.Length); $w.Write([uint32]$offset)
        $offset += $e.Png.Length
    }
    foreach ($e in $entries) { $w.Write($e.Png) }
    [IO.File]::WriteAllBytes((Join-Path $root $path), $out.ToArray())
    "wrote $path ($(($entries | ForEach-Object { $_.Size }) -join ', ') px)"
}
function Get-Png([string]$rel, [int]$size) { @{ Size = $size; Png = [IO.File]::ReadAllBytes((Join-Path $From $rel)) } }

# 1. Files used as they are.
Get-ChildItem (Join-Path $From "svg") -Filter *.svg | ForEach-Object { Copy-Asset "svg\$($_.Name)" "assets\brand\$($_.Name)" }
Copy-Asset "png\icon-dark\occam-icon-dark-1024.png" "assets\logo.png"
Copy-Asset "png\icon-dark\occam-icon-dark-64.png" "assets\logo-64.png"
Copy-Asset "png\icon-dark\occam-icon-dark-256.png" "site\logo.png"
Copy-Asset "png\icon-dark\occam-icon-dark-64.png" "site\favicon.png"
Copy-Asset "png\banners\occam-banner-dark@2x.png" "docs\banner.png"
Copy-Asset "png\banners\occam-banner-light@2x.png" "docs\banner-light.png"

# 2. Missing sizes, rendered from the SVG masters just copied.
$profileDir = Join-Path ([IO.Path]::GetTempPath()) "occam-brand-$PID"
try {
    $page = "file:///" + ((Join-Path $root "tools\brand\render.html") -replace '\\', '/')
    $dom = & $Browser --headless=new --disable-gpu --no-first-run --allow-file-access-from-files "--user-data-dir=$profileDir" --virtual-time-budget=8000 --dump-dom $page 2>$null | Out-String
} finally {
    Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
}
$m = [regex]::Match($dom, '<pre id="out">(.*?)</pre>', 'Singleline')
if (-not $m.Success -or -not $m.Groups[1].Value.StartsWith("{")) { throw "render.html failed: $($m.Groups[1].Value)" }
$rendered = $m.Groups[1].Value | ConvertFrom-Json
$icos = @{ "occam" = @(); "tray-on-dark" = @(); "tray-on-light" = @() }
foreach ($p in $rendered.PSObject.Properties) {
    $bytes = [Convert]::FromBase64String($p.Value)
    if ($p.Name -match '^([a-z-]+)/(\d+)\.png$') { $icos[$Matches[1]] += @{ Size = [int]$Matches[2]; Png = $bytes } }
    else { [IO.File]::WriteAllBytes((Join-Path $root $p.Name), $bytes); "wrote $($p.Name)" }
}

# 3. The .ico files: exported PNGs plus the rendered sizes.
foreach ($n in 16, 24, 32, 48, 64, 128, 256) { $icos["occam"] += Get-Png "png\icon-dark\occam-icon-dark-$n.png" $n }
foreach ($n in 16, 24, 32) {
    $icos["tray-on-dark"] += Get-Png "png\tray\occam-tray-dark-$n.png" $n
    $icos["tray-on-light"] += Get-Png "png\tray\occam-tray-light-$n.png" $n
}
foreach ($name in "occam", "tray-on-dark", "tray-on-light") { Write-Ico $icos[$name] "assets\$name.ico" }
