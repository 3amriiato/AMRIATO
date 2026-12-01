# Upscaler-Patch.ps1 - picks which upscaler the game itself uses.
#
#   -Mode NoAI   The game's own cheap temporal upscaler (the one it uses on Series X).
#                The FSR4 AI upscaler never runs. -Scale is the scene size against the
#                1920x1080 output: 0.5 = 960x540, 0.6667 = 1280x720 (the stock size).
#   -Mode Stock  The original bytes back: FSR4 AI upscaler on Series S, scene 1280x720.
#
# How: the game picks its renderer with "mov eax, 6; cmovne eax, ecx" (6 = its own
# temporal pass, 7 = the FidelityFX/FSR4 path on Series S). NoAI turns the cmovne
# into nops, so it is always 6. The scene scale is the float that pass multiplies
# the output size by. Same spots the foxhound/DexNom forks patch (native_1440p.rs).
# Only those two spots are written, and only after their bytes are checked.
param(
    [ValidateSet('NoAI', 'Stock')][string]$Mode = 'NoAI',
    [double]$Scale = 0.5,
    [string]$GameDir = (Join-Path $PSScriptRoot '..\Game')
)
$ErrorActionPreference = 'Stop'

$exe = Join-Path (Resolve-Path -LiteralPath $GameDir).Path 'game_scarlett_master.exe'
if (-not (Test-Path -LiteralPath $exe)) { Write-Host "Not found: $exe"; exit 2 }
if ((Get-Item -LiteralPath $exe).Length -ne 120181760) {
    Write-Host "This is not the v1.0.2.1 exe this patch knows (size differs). Nothing written."
    exit 3
}
if ($Mode -eq 'NoAI' -and ($Scale -lt 0.3 -or $Scale -gt 1.0)) { Write-Host 'Scale must be between 0.3 and 1.0.'; exit 2 }

$rendOff   = 0x7e8821
$rendStock = [byte[]](0xB8, 0x06, 0x00, 0x00, 0x00, 0x0F, 0x45, 0xC1)
$rendNoAI  = [byte[]](0xB8, 0x06, 0x00, 0x00, 0x00, 0x90, 0x90, 0x90)
$scaleOff  = 0x28f127e
$scaleStock = [BitConverter]::GetBytes([single](2.0 / 3.0))
$fingerOff = 0x28eea9a
$finger    = [byte[]](0x0F, 0xB6, 0xC0, 0x41, 0x89, 0x86, 0x90, 0x00, 0x00, 0x00, 0x84, 0xC0, 0x75, 0x0A)

function Same([byte[]]$a, [byte[]]$b) {
    if ($a.Length -ne $b.Length) { return $false }
    for ($i = 0; $i -lt $a.Length; $i++) { if ($a[$i] -ne $b[$i]) { return $false } }
    return $true
}
function ReadAt($fs, [long]$off, [int]$n) {
    $buf = New-Object byte[] $n
    [void]$fs.Seek($off, [System.IO.SeekOrigin]::Begin)
    [void]$fs.Read($buf, 0, $n)
    return , $buf
}
function WriteAt($fs, [long]$off, [byte[]]$bytes) {
    [void]$fs.Seek($off, [System.IO.SeekOrigin]::Begin)
    $fs.Write($bytes, 0, $bytes.Length)
}

try {
    $fs = [System.IO.File]::Open($exe, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
} catch {
    Write-Host 'The game exe is in use. Close the game first, then run this again.'
    exit 4
}
try {
    # (PowerShell names ignore case: no local may be called $scale, the -Scale parameter is a number.)
    $rendBytes  = ReadAt $fs $rendOff 8
    $scaleBytes = ReadAt $fs $scaleOff 4
    $fpBytes    = ReadAt $fs $fingerOff 14
    $scaleNow = [BitConverter]::ToSingle($scaleBytes, 0)
    $isStock = (Same $rendBytes $rendStock) -and (Same $scaleBytes $scaleStock)
    $isNoAI  = (Same $rendBytes $rendNoAI) -and ($scaleNow -ge 0.3) -and ($scaleNow -le 1.0)
    if (-not (Same $fpBytes $finger) -or -not ($isStock -or $isNoAI)) {
        Write-Host 'The bytes at the patch spots are not the ones this patch knows. Nothing written.'
        exit 3
    }
    $fs.Close(); $fs = $null

    # One backup of the untouched exe, the first time.
    $backup = "$exe.stock"
    if ($isStock -and -not (Test-Path -LiteralPath $backup)) {
        Write-Host 'Saving a backup of the original exe (once)...'
        Copy-Item -LiteralPath $exe -Destination $backup
    }

    $fs = [System.IO.File]::Open($exe, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    if ($Mode -eq 'NoAI') {
        WriteAt $fs $rendOff $rendNoAI
        WriteAt $fs $scaleOff ([BitConverter]::GetBytes([single]$Scale))
        $w = [int][Math]::Round(1920 * $Scale); $h = [int][Math]::Round(1080 * $Scale)
        Write-Host ("AI upscaler OFF: the game's own upscaler, scene {0}x{1} shown at 1920x1080." -f $w, $h)
    } else {
        WriteAt $fs $rendOff $rendStock
        WriteAt $fs $scaleOff $scaleStock
        Write-Host 'Stock upscaler back: FSR4 AI upscaler, scene 1280x720.'
    }
    $fs.Flush()
} finally {
    if ($fs) { $fs.Close() }
}
exit 0
