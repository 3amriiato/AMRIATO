# AMRIATO launcher. Windows PowerShell 5.1 and WPF: nothing to install, no compiler.
#   AMRIATO.exe                (or: powershell -STA -ExecutionPolicy Bypass -File launcher\Launcher.ps1)
#   ... -Snapshot <file.png>   draws every page into PNG files and exits (a self test, no game)
#   ... -Apply                 writes launcher\settings.json out as SAVE would, without a window
#   ... -SelfTest              a real start (welcome window, checks, main window) that closes by itself
# What it writes: launcher-settings.cmd beside Play-FrameGen.cmd, which reads it right before the game
# starts. PLAY runs Play-FrameGen.cmd without a console and shows its steps as a loading screen.
param([string]$Snapshot = '', [switch]$Apply, [switch]$SelfTest)

$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $Here
$Assets = Join-Path $Here 'assets'
$ErrFile = Join-Path $Here 'launcher-error.txt'
$SettingsFile = Join-Path $Here 'settings.json'
$Utf8 = New-Object System.Text.UTF8Encoding($false)
$Version = '1.5'
$GameExeName = 'game_scarlett_master.exe'

function Write-Text([string]$path, [string]$text) { [System.IO.File]::WriteAllText($path, $text, $Utf8) }
# every start writes down where it is (a dozen lines), so a stall can be found
$DebugFlags = @(([string]$env:AMRIATO_DEBUG -split '[,+]') | Where-Object { $_ })
$TraceName = if ($DebugFlags.Count) { 'start-trace-' + ($DebugFlags -join '-') + '.txt' } else { 'start-trace.txt' }
$TraceFile = if ($Snapshot) { Join-Path $Here 'snapshot-trace.txt' } elseif ($Apply) { '' } else { Join-Path $Here $TraceName }
if ($TraceFile) { try { [System.IO.File]::WriteAllText($TraceFile, '') } catch { } }
function Trace([string]$text) {
    if (-not $TraceFile) { return }
    try { [System.IO.File]::AppendAllText($TraceFile, ('{0:HH:mm:ss.fff} {1}' -f (Get-Date), $text) + "`r`n") } catch { }
}

try {
    # The mesh shader patch is a d3d12.dll beside the emulator: the check below must load Windows' own.
    [Environment]::CurrentDirectory = Join-Path $env:SystemRoot 'System32'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    if ($DebugFlags -contains 'soft') { [System.Windows.Media.RenderOptions]::ProcessRenderMode = [System.Windows.Interop.RenderMode]::SoftwareOnly }
    if (Test-Path -LiteralPath $ErrFile) { Remove-Item -LiteralPath $ErrFile -Force -ErrorAction SilentlyContinue }

    # one launcher at a time: a second start brings the first one forward
    $Mutex = $null
    if (-not $Snapshot -and -not $Apply -and -not $SelfTest) {
        $made = $false
        $Mutex = New-Object System.Threading.Mutex($true, 'Local\AMRIATO.Launcher', [ref]$made)
        if (-not $made) {
            try { [void](New-Object -ComObject WScript.Shell).AppActivate('AMRIATO') } catch { }
            exit 0
        }
    }

    # ------------------------------------------------------------------ small tools
    $PumpFrame = $null
    $PumpTimer = New-Object Windows.Threading.DispatcherTimer([Windows.Threading.DispatcherPriority]::Normal)
    $PumpTimer.Add_Tick({ $PumpTimer.Stop(); if ($script:PumpFrame) { $script:PumpFrame.Continue = $false } })
    # lets the windows draw and animate for a while
    function Wait-Ms([int]$ms) {
        $script:PumpFrame = New-Object Windows.Threading.DispatcherFrame
        $PumpTimer.Interval = [TimeSpan]::FromMilliseconds($ms)
        $PumpTimer.Start()
        [Windows.Threading.Dispatcher]::PushFrame($script:PumpFrame)
    }
    function Start-Anim($target, $prop, [double]$from, [double]$to, [int]$ms) {
        $a = New-Object Windows.Media.Animation.DoubleAnimation($from, $to, (New-Object Windows.Duration([TimeSpan]::FromMilliseconds($ms))))
        $ease = New-Object Windows.Media.Animation.CubicEase
        $ease.EasingMode = [Windows.Media.Animation.EasingMode]::EaseOut
        $a.EasingFunction = $ease
        $target.BeginAnimation($prop, $a)
    }
    function Load-Image([string]$name) {
        $file = Join-Path $Assets $name
        if (-not (Test-Path -LiteralPath $file)) { return $null }
        try {
            $bi = New-Object Windows.Media.Imaging.BitmapImage
            $bi.BeginInit()
            $bi.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
            $bi.UriSource = New-Object System.Uri($file)
            $bi.EndInit()
            $bi.Freeze()
            return $bi
        } catch { return $null }
    }
    function Get-FileLength([string]$path) {
        try {
            $fs = [System.IO.File]::Open($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            try { return [long]$fs.Length } finally { $fs.Close() }
        } catch { return [long]-1 }
    }
    function Read-Tail([string]$path, [int]$bytes) {
        try {
            $fs = [System.IO.File]::Open($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            try {
                $take = [int][math]::Min([long]$bytes, $fs.Length)
                if ($take -le 0) { return '' }
                [void]$fs.Seek(-$take, [System.IO.SeekOrigin]::End)
                $buf = New-Object byte[] $take
                [void]$fs.Read($buf, 0, $take)
            } finally { $fs.Close() }
            return [System.Text.Encoding]::UTF8.GetString($buf)
        } catch { return '' }
    }

    # ------------------------------------------------------------------ data
    $Data = Get-Content -LiteralPath (Join-Path $Here 'presets.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $Schema = @($Data.schema)
    $Presets = @($Data.presets)
    $FieldByName = @{}
    foreach ($f in $Schema) { $FieldByName[$f.name] = $f }

    $ResChoices = @(
        @{ tag = 0.33334; text = '360p';  w = 640;  h = 360;  tip = '640 x 360' },
        @{ tag = 0.4;    text = '432p';  w = 768;  h = 432;  tip = '768 x 432' },
        @{ tag = 0.5;    text = '540p';  w = 960;  h = 540;  tip = '960 x 540' },
        @{ tag = 0.6667; text = '720p';  w = 1280; h = 720;  tip = '1280 x 720' },
        @{ tag = 0.83334; text = '900p';  w = 1600; h = 900;  tip = '1600 x 900' },
        @{ tag = 1.0;    text = '1080p'; w = 1920; h = 1080; tip = '1920 x 1080' }
    )
    # Render distance: the engine's hard cut in metres (VICTORY_DRAW_DISTANCE). FULL draws everything.
    $DistChoices = @(
        @{ tag = '30';  text = '30 M';  tip = 'The smallest world. The street right around you.' },
        @{ tag = '50';  text = '50 M';  tip = 'About one block.' },
        @{ tag = '100'; text = '100 M'; tip = 'A few blocks.' },
        @{ tag = '200'; text = '200 M'; tip = 'The near part of the city.' },
        @{ tag = '400'; text = '400 M'; tip = 'Most of what matters while driving.' },
        @{ tag = '0';   text = 'FULL';  tip = 'Everything the game wants to show.' }
    )
    $OutChoices = @(
        @{ tag = '1280x720'; text = '1280 x 720'; tip = '' }, @{ tag = '1600x900'; text = '1600 x 900'; tip = '' }, @{ tag = '1920x1080'; text = '1920 x 1080'; tip = '' }
    )
    $MeshChoices = @(
        @{ tag = 'fast';    text = 'FAST';    tip = 'Does not draw the heavy parts of the world at all: outdoors most of it stays black. For testing speed, not for playing.' },
        @{ tag = 'terrain'; text = 'TERRAIN'; tip = 'Fast, plus the ground and the road surface.' },
        @{ tag = 'objects'; text = 'OBJECTS'; tip = 'Terrain, plus props and street furniture.' },
        @{ tag = 'cars';    text = 'CARS';    tip = 'Objects, plus vehicles and people''s clothes.' },
        @{ tag = 'trees';   text = 'TREES';   tip = 'Cars, plus trees and plants.' },
        @{ tag = 'all';     text = 'ALL';     tip = 'The whole world, nothing held back.' }
    )
    $EmuChoices = @( @{ tag = 'auto'; text = 'AUTO'; tip = '' }, @{ tag = 'on'; text = 'ON'; tip = '' }, @{ tag = 'off'; text = 'OFF'; tip = '' } )
    $UpChoices = @(
        @{ tag = 'native'; text = 'ON';  tip = 'The game''s upscaler builds each picture from past frames.' },
        @{ tag = 'clean';  text = 'OFF'; tip = 'Every frame stands on its own: no trails, rougher edges.' }
    )
    $FgChoices = @( @{ tag = '0'; text = 'OFF'; tip = '' }, @{ tag = '2'; text = '2X'; tip = 'One made frame between each two real ones.' },
                    @{ tag = '3'; text = '3X'; tip = 'Two made frames between each two real ones.' }, @{ tag = '4'; text = '4X'; tip = 'Three made frames between each two real ones.' } )

    # ------------------------------------------------------------------ settings
    $Cfg = [ordered]@{
        preset = 'amriato'; scale = 0.6667; display = '1280x720'; meshGroups = 'cars'; meshEmu = 'auto'
        frameGen = '0'; sharpen = $true; shadows = $false; hud = $true; upscaler = 'native'; distance = '0'; fgEngine = 'ours'
        ambient = '1'; textureMax = '512'; texPass = '8'; build = ''; extraEnv = ''; closeApps = ''; closeExplorer = $false; window = 'maximized'; submitCore = $false; spFirst = $false; spWide = $false; spJoin = $false; spBind = $false; keepPrograms = $false; spBatch = '0'; spLand = $false; ramSaver = $true; spStages = $false
        gameDir = ''; firstRun = $true
        padBuiltin = $true; padSwapAB = $false; padSwapXY = $false; padSwapSticks = $false; padSwapShoulders = $false
        padInvertLY = $false; padInvertRY = $false; padDeadzone = '0'; padTriggerDeadzone = '0'; padRumble = $true
        fxGlow = $true; fxHair = $true; fxMirrors = $true; fxTrails = $true; fxParticles = $true; fxDecals = $true; fxScreen = $true; diag = $false; expert = $false
    }
    function Set-CfgValue([string]$key, $value) {
        if (-not $Cfg.Contains($key) -or $null -eq $value) { return }
        if ($Cfg[$key] -is [bool]) { $Cfg[$key] = [bool]$value }
        elseif ($Cfg[$key] -is [double]) { $Cfg[$key] = [double]$value }
        else { $Cfg[$key] = [string]$value }
    }
    $Overrides = @{}
    $HadSettings = Test-Path -LiteralPath $SettingsFile
    if ($HadSettings) {
        try {
            $saved = Get-Content -LiteralPath $SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
            # a settings file from launcher 1.0 keeps what it had: its world detail and render distance were "all" and "full"
            if (-not $saved.PSObject.Properties['distance']) { $Cfg.distance = '0' }
            # the RAM saver is new in 1.4: on by itself on PCs with under 24 GB, until the user says otherwise
            if (-not $saved.PSObject.Properties['ramSaver']) {
                try { $Cfg.ramSaver = ([double](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory -lt 24GB) } catch { $Cfg.ramSaver = $true }
            }
            foreach ($k in @($Cfg.Keys)) {
                $prop = $saved.PSObject.Properties[$k]
                if ($prop) { Set-CfgValue $k $prop.Value }
            }
            if ($saved.PSObject.Properties['overrides'] -and $saved.overrides) {
                foreach ($prop in $saved.overrides.PSObject.Properties) { if ($FieldByName.ContainsKey($prop.Name)) { $Overrides[$prop.Name] = $prop.Value } }
            }
        } catch { }
    }
    if (-not ($Presets | Where-Object { $_.id -eq $Cfg.preset })) { $Cfg.preset = 'series_s' }
    if (@('0', '2', '3', '4') -notcontains [string]$Cfg.frameGen) { $Cfg.frameGen = if ([string]$Cfg.frameGen -match '^(true|auto|1)$') { '2' } else { '0' } }
    # launcher 1.5 has one upscaler switch: ON is the game's own, OFF is what 1.4 called AMRIATO Clean (Soft goes there too)
    if ([string]$Cfg.upscaler -eq 'soft') { $Cfg.upscaler = 'clean' }
    if (@('native', 'clean', 'fsr4') -notcontains [string]$Cfg.upscaler) { $Cfg.upscaler = 'native' }
    if (@('ours', 'amd') -notcontains [string]$Cfg.fgEngine) { $Cfg.fgEngine = 'ours' }
    if (@('0', '1', '2') -notcontains [string]$Cfg.spBatch) { $Cfg.spBatch = '0' }
    # 360p and 900p were written as 0.3333 and 0.8333, which the game rounds down to 639 x 359 and 1599 x 899
    if ([math]::Abs([double]$Cfg.scale - 0.3333) -lt 0.0002) { $Cfg.scale = 0.33334 }
    if ([math]::Abs([double]$Cfg.scale - 0.8333) -lt 0.0002) { $Cfg.scale = 0.83334 }
    if ([string]$Cfg.distance -eq '25') { $Cfg.distance = '30' }
    if (-not ($DistChoices | Where-Object { $_.tag -eq [string]$Cfg.distance })) { $Cfg.distance = '0' }

    function Get-Preset { $Presets | Where-Object { $_.id -eq $Cfg.preset } | Select-Object -First 1 }

    # (Render distance once moved the game's own lodScale too. It does not any more: what that field does to the
    # number of draws is not known yet, so only the engine's own cut is used.)
    $DistSets = @{}
    function Update-DistSets { $DistSets.Clear() }

    # What a field holds: the user's own change, else the render distance's, else the mode's, else stock.
    function Get-PresetValue($f) {
        if ($DistSets.ContainsKey($f.name)) { return $DistSets[$f.name] }
        $prop = (Get-Preset).sets.PSObject.Properties[$f.name]
        if ($prop) { return $prop.Value }
        return $f.s
    }
    function Get-FieldValue($f) {
        if ($Overrides.ContainsKey($f.name)) { return $Overrides[$f.name] }
        return (Get-PresetValue $f)
    }
    function Test-Same($a, $b) { return ([math]::Abs([double]$a - [double]$b) -lt 0.00005) }

    function ConvertTo-Word($f, $v) {
        if ($f.kind -eq 'float') { return [BitConverter]::ToUInt32([BitConverter]::GetBytes([single]$v), 0) }
        if ($f.kind -eq 'int') { return [BitConverter]::ToUInt32([BitConverter]::GetBytes([int]$v), 0) }
        return [uint32]$v
    }

    # The emulator's VICTORY_SETTINGS_SET: 32-bit words at offsets of the game's settings object,
    # only for fields that differ from what the Series S build ships with.
    function Get-Pokes {
        $words = @{}
        foreach ($f in $Schema) {
            $v = Get-FieldValue $f
            if (Test-Same $v $f.s) { continue }
            if ($f.kind -eq 'bool') {
                $base = [int]$f.off -band (-bnot 3)
                if (-not $words.ContainsKey($base)) {
                    $w = [uint32]0
                    foreach ($g in $Schema) {
                        if ($g.kind -eq 'bool' -and (([int]$g.off -band (-bnot 3)) -eq $base)) {
                            $gv = [uint32]([int](Get-FieldValue $g) -band 255)
                            $w = $w -bor ($gv -shl (8 * ([int]$g.off - $base)))
                        }
                    }
                    $words[$base] = $w
                }
            } else {
                $words[[int]$f.off] = ConvertTo-Word $f $v
            }
        }
        $parts = @()
        foreach ($k in ($words.Keys | Sort-Object)) { $parts += ('{0:x}:{1:x}' -f $k, $words[$k]) }
        $raw = [string](Get-Preset).raw
        if ($raw) { $parts += $raw }
        return ($parts -join ',')
    }

    # ------------------------------------------------------------------ engines (emulator builds in the folder)
    function Load-Engines {
        $list = @()
        $file = Join-Path $Here 'engines.json'
        if (Test-Path -LiteralPath $file) {
            try {
                $doc = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
                foreach ($x in @($doc.engines)) {
                    $name = [string]$x.file
                    if ($name -and -not (Test-Path -LiteralPath (Join-Path $Root $name))) { continue }
                    $list += @{ id = [string]$x.id; file = $name; name = [string]$x.name; note = [string]$x.note; caps = @($x.caps | ForEach-Object { [string]$_ }); replaces = @($x.replaces | Where-Object { $_ } | ForEach-Object { [string]$_ }) }
                }
            } catch { $list = @() }
        }
        if (-not ($list | Where-Object { -not $_.file })) {
            $list = @(@{ id = 'proven'; file = ''; name = 'PROVEN'; note = 'The engine every session so far ran on.'; caps = @() }) + $list
        }
        return , $list
    }
    $Engines = Load-Engines
    # an engine build that a newer one replaces: settings that name the old one move on to the new one
    foreach ($one in $Engines) { if ($Cfg.build -and (@($one.replaces) -contains [string]$Cfg.build)) { $Cfg.build = [string]$one.file } }
    if ($Cfg.build -and -not (Test-Path -LiteralPath (Join-Path $Root ([string]$Cfg.build)))) { $Cfg.build = '' }
    function Get-Engine {
        $one = $Engines | Where-Object { $_.file -eq [string]$Cfg.build } | Select-Object -First 1
        if ($one) { return $one }
        return $Engines[0]
    }
    function Test-Cap([string]$cap) { return (@((Get-Engine).caps) -contains $cap) }

    # ------------------------------------------------------------------ this PC
    $Progress = [hashtable]::Synchronized(@{ stage = 'STARTING' })
    $MeshCheck = @'
using System;
using System.Runtime.InteropServices;
public static class VicD3D12 {
    [DllImport("d3d12.dll", ExactSpelling = true)]
    static extern int D3D12CreateDevice(IntPtr adapter, int minimumLevel, ref Guid riid, out IntPtr device);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    delegate int CheckFeatureSupportFn(IntPtr self, int feature, IntPtr data, int size);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    delegate int ReleaseFn(IntPtr self);
    // 10 = mesh shaders (tier 1), 0 = none, -1 = no Direct3D 12 device at all.
    public static int MeshShaderTier() {
        Guid iid = new Guid("189819f1-1db6-4b57-be54-1821339b85f7");
        IntPtr device;
        int hr = D3D12CreateDevice(IntPtr.Zero, 0xb000, ref iid, out device);
        if (hr < 0 || device == IntPtr.Zero) return -1;
        IntPtr table = Marshal.ReadIntPtr(device);
        try {
            CheckFeatureSupportFn check = (CheckFeatureSupportFn)Marshal.GetDelegateForFunctionPointer(
                Marshal.ReadIntPtr(table, 13 * IntPtr.Size), typeof(CheckFeatureSupportFn));
            IntPtr data = Marshal.AllocHGlobal(8);
            try {
                Marshal.WriteInt64(data, 0);
                hr = check(device, 32, data, 8);
                return hr < 0 ? 0 : Marshal.ReadInt32(data);
            } finally { Marshal.FreeHGlobal(data); }
        } finally {
            ReleaseFn release = (ReleaseFn)Marshal.GetDelegateForFunctionPointer(
                Marshal.ReadIntPtr(table, 2 * IntPtr.Size), typeof(ReleaseFn));
            release(device);
        }
    }
}
public static class VicCrash {
    static string file;
    static string dumpFile;
    public static bool Closed;
    static readonly string[] last = new string[10];
    static int lastAt;
    [ThreadStatic] static bool busy;
    [DllImport("dbghelp.dll", SetLastError = true)]
    static extern bool MiniDumpWriteDump(IntPtr process, uint id, Microsoft.Win32.SafeHandles.SafeFileHandle target, uint kind, IntPtr a, IntPtr b, IntPtr c);
    public static void Note(string text) { try { System.IO.File.AppendAllText(file, DateTime.Now.ToString("HH:mm:ss.fff") + " " + text + "\r\n"); } catch { } }
    // for finding a fault: when the process ends before the window was closed, keep a small picture of its threads
    public static void DumpOnExit(string path) { dumpFile = path; }
    // The last errors raised anywhere in the process stay in memory (most are caught and harmless).
    static void Keep(Exception ex) {
        if (busy || ex == null) return;
        busy = true;
        try {
            string type = ex.GetType().FullName;
            string text = DateTime.Now.ToString("HH:mm:ss.fff") + " " + type + ": " + ex.Message;
            if (!type.StartsWith("System.Management.Automation.")) text += "\r\n" + new System.Diagnostics.StackTrace(2, false).ToString();
            lock (last) { last[lastAt % last.Length] = text; lastAt++; }
        } catch { } finally { busy = false; }
    }
    public static string Recent() {
        System.Text.StringBuilder sb = new System.Text.StringBuilder();
        lock (last) {
            int n = Math.Min(lastAt, last.Length);
            for (int i = lastAt - n; i < lastAt; i++) sb.Append(last[i % last.Length]).Append("\r\n");
        }
        return sb.ToString();
    }
    // Windows PowerShell ends the whole process, without a word, when an error reaches the top.
    // This writes down that the process ended, and what was raised just before, so it can be found.
    public static void Watch(string path) {
        file = path;
        AppDomain.CurrentDomain.FirstChanceException += (s, e) => { Keep(e.Exception); };
        AppDomain.CurrentDomain.UnhandledException += (s, e) => { Note("UNHANDLED: " + e.ExceptionObject); };
        AppDomain.CurrentDomain.ProcessExit += (s, e) => {
            Note("PROCESS EXIT, code " + Environment.ExitCode + (Closed ? ", after the window closed" : ", BEFORE the window closed"));
            if (Closed) return;
            Note("the last errors raised before the end:\r\n" + Recent());
            if (dumpFile == null) return;
            try {
                using (System.IO.FileStream fs = new System.IO.FileStream(dumpFile, System.IO.FileMode.Create, System.IO.FileAccess.ReadWrite, System.IO.FileShare.None)) {
                    System.Diagnostics.Process me = System.Diagnostics.Process.GetCurrentProcess();
                    bool ok = MiniDumpWriteDump(me.Handle, (uint)me.Id, fs.SafeFileHandle, 0x1000, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);
                    Note("dump written: " + ok + (ok ? "" : ", error " + Marshal.GetLastWin32Error()));
                }
            } catch (Exception ex) { Note("dump failed: " + ex.Message); }
        };
    }
}
public static class VicMem {
    [DllImport("kernel32.dll")] static extern bool SetProcessWorkingSetSize(IntPtr process, IntPtr min, IntPtr max);
    // Lets Windows take the launcher's memory for the game; it comes back as the launcher is used again.
    public static void Trim() {
        try {
            GC.Collect(); GC.WaitForPendingFinalizers(); GC.Collect();
            SetProcessWorkingSetSize(System.Diagnostics.Process.GetCurrentProcess().Handle, (IntPtr)(-1), (IntPtr)(-1));
        } catch { }
    }
}
public static class VicHid {
    [StructLayout(LayoutKind.Sequential)]
    struct Entry { public IntPtr Device; public uint Type; }
    [DllImport("user32.dll", SetLastError = true)]
    static extern uint GetRawInputDeviceList([In, Out] Entry[] list, ref uint count, uint size);
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern uint GetRawInputDeviceInfoW(IntPtr device, uint command, IntPtr data, ref uint size);
    // "VID|PID|device path" of each game controller connected now (HID usage page 1, usage 4 or 5)
    public static string[] GamePads() {
        System.Collections.Generic.List<string> found = new System.Collections.Generic.List<string>();
        uint count = 0;
        uint size = (uint)Marshal.SizeOf(typeof(Entry));
        if (GetRawInputDeviceList(null, ref count, size) != 0 || count == 0) return found.ToArray();
        Entry[] list = new Entry[count];
        uint got = GetRawInputDeviceList(list, ref count, size);
        if (got == 0xFFFFFFFF) return found.ToArray();
        for (uint i = 0; i < got && i < list.Length; i++) {
            if (list[i].Type != 2) continue;
            uint n = 32;
            IntPtr info = Marshal.AllocHGlobal(64);
            try {
                Marshal.WriteInt32(info, 32);
                if (GetRawInputDeviceInfoW(list[i].Device, 0x2000000b, info, ref n) == 0xFFFFFFFF) continue;
                int vendor = Marshal.ReadInt32(info, 8), product = Marshal.ReadInt32(info, 12);
                int page = (ushort)Marshal.ReadInt16(info, 20), usage = (ushort)Marshal.ReadInt16(info, 22);
                if (page != 1 || (usage != 4 && usage != 5)) continue;
                string name = "";
                uint chars = 0;
                GetRawInputDeviceInfoW(list[i].Device, 0x20000007, IntPtr.Zero, ref chars);
                if (chars > 0 && chars < 4096) {
                    IntPtr buf = Marshal.AllocHGlobal((int)chars * 2 + 4);
                    try { if (GetRawInputDeviceInfoW(list[i].Device, 0x20000007, buf, ref chars) != 0xFFFFFFFF) name = Marshal.PtrToStringUni(buf); }
                    finally { Marshal.FreeHGlobal(buf); }
                }
                found.Add((vendor & 0xFFFF).ToString("X4") + "|" + (product & 0xFFFF).ToString("X4") + "|" + name);
            } finally { Marshal.FreeHGlobal(info); }
        }
        return found.ToArray();
    }
}
public static class VicPad {
    [StructLayout(LayoutKind.Sequential)]
    struct State { public uint Packet; public ushort Buttons; public byte LT; public byte RT; public short LX; public short LY; public short RX; public short RY; }
    [DllImport("xinput1_4.dll", EntryPoint = "XInputGetState")]
    static extern int XInputGetState(int index, out State state);
    // how many of the four XInput slots hold a controller
    public static int Connected() {
        int n = 0;
        State s;
        for (int i = 0; i < 4; i++) { if (XInputGetState(i, out s) == 0) n++; }
        return n;
    }
    // the first connected pad: buttons, LT, RT, LX, LY, RX, RY, slot; null when there is none
    public static int[] Read() {
        State s;
        for (int i = 0; i < 4; i++) {
            if (XInputGetState(i, out s) == 0) return new int[] { s.Buttons, s.LT, s.RT, s.LX, s.LY, s.RX, s.RY, i };
        }
        return null;
    }
}
'@

    # The two small C# helpers, compiled once and kept beside the launcher (a start is a second quicker).
    function Add-Helpers {
        if ('VicPad' -as [type]) { return }
        $sum = [long]7
        foreach ($ch in $MeshCheck.ToCharArray()) { $sum = ($sum * 31 + [int]$ch) % 1000000007 }
        $dll = Join-Path (Join-Path $Here 'cache') ('helpers-{0}.dll' -f $sum)
        try {
            if (-not (Test-Path -LiteralPath $dll)) {
                [void](New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dll))
                Add-Type -TypeDefinition $MeshCheck -Language CSharp -OutputAssembly $dll -OutputType Library
            }
            Add-Type -Path $dll
            if ('VicPad' -as [type]) { return }
        } catch { }
        Add-Type -TypeDefinition $MeshCheck -Language CSharp
    }

    # Every game controller connected now, Xbox type or not (Windows' raw input list: no waiting).
    function Get-Pads {
        $list = @()
        try {
            Add-Helpers
            foreach ($line in @([VicHid]::GamePads())) {
                $part = ([string]$line).Split('|', 3)
                $vid = $part[0]; $prod = $part[1]; $path = [string]$part[2]
                $kind = if ($path -match 'IG_') { 'xbox' } else { 'other' }
                $name = 'Game controller'
                if ($kind -eq 'xbox') { $name = 'Xbox type controller' }
                elseif ($vid -eq '054C') {
                    $name = 'PlayStation controller'
                    if (@('05C4', '09CC', '0BA0') -contains $prod) { $name = 'DualShock 4' }
                    elseif ($prod -eq '0CE6') { $name = 'DualSense' }
                    elseif ($prod -eq '0DF2') { $name = 'DualSense Edge' }
                    elseif ($prod -eq '0268') { $name = 'DualShock 3' }
                }
                elseif ($vid -eq '057E') { $name = if ($prod -eq '2009') { 'Switch Pro Controller' } else { 'Nintendo controller' } }
                elseif ($vid -eq '045E') { $name = 'Xbox controller' }
                elseif ($vid -eq '28DE') { $name = 'Steam controller' }
                elseif ($vid -eq '2DC8') { $name = '8BitDo controller' }
                elseif ($vid -eq '046D') { $name = 'Logitech controller' }
                if (-not ($list | Where-Object { $_.vid -eq $vid -and $_.prod -eq $prod -and $_.kind -eq $kind })) {
                    $list += @{ name = $name; kind = $kind; vid = $vid; prod = $prod }
                }
            }
        } catch { }
        return , $list
    }

    function Get-Hardware {
        $hw = @{ gpu = 'Not found'; vramGb = 0.0; cpu = 'Not found'; cores = 0; threads = 0; ramGb = 0.0; freeGb = 0.0
                 os = 'Windows'; meshTier = -1; mesh = $false; meshHow = 'name'; gpuCount = 0; pads = -1; ds4 = $false; padList = @() }
        $Progress.stage = 'READING YOUR GRAPHICS CARD'
        try {
            $mem = @{}
            Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue | ForEach-Object {
                try {
                    $item = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction Stop
                    $q = $item.'HardwareInformation.qwMemorySize'
                    if ($item.DriverDesc -and $q) { $mem[[string]$item.DriverDesc] = [double]$q }
                } catch { }
            }
            $cards = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object {
                $_.Name -and $_.Name -notmatch 'Basic (Display|Render)|Remote|Virtual|Parsec|IddCx|Mirror|DisplayLink|Citrix|spacedesk|Meta ' })
            $best = $null; $bestBytes = -1.0
            foreach ($c in $cards) {
                $bytes = 0.0
                if ($mem.ContainsKey([string]$c.Name)) { $bytes = $mem[[string]$c.Name] } elseif ($c.AdapterRAM) { $bytes = [double]$c.AdapterRAM }
                if ($bytes -gt $bestBytes) { $best = $c; $bestBytes = $bytes }
            }
            if ($best) { $hw.gpu = ([string]$best.Name).Trim(); $hw.vramGb = [math]::Round($bestBytes / 1GB, 1); $hw.gpuCount = $cards.Count }
        } catch { }
        $Progress.stage = 'READING PROCESSOR AND MEMORY'
        Trace 'hw: processor'
        try {
            $c = @(Get-CimInstance Win32_Processor -ErrorAction Stop)[0]
            $hw.cpu = (([string]$c.Name) -replace '\(R\)|\(TM\)|CPU |Processor', '' -replace '\s+@.*$', '' -replace '\s+', ' ').Trim()
            $hw.cores = [int]$c.NumberOfCores; $hw.threads = [int]$c.NumberOfLogicalProcessors
        } catch { }
        try {
            $o = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
            $hw.ramGb = [math]::Round([double]$o.TotalVisibleMemorySize / 1MB, 1)
            $hw.freeGb = [math]::Round([double]$o.FreePhysicalMemory / 1MB, 1)
            $name = ([string]$o.Caption) -replace 'Microsoft ', ''
            $ver = ''
            try { $ver = [string](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop).DisplayVersion } catch { }
            $hw.os = ($name + ' ' + $ver).Trim()
        } catch { }
        $Progress.stage = 'CHECKING FOR MESH SHADERS'
        Trace 'hw: mesh shaders'
        $byName = ($hw.gpu -match 'RTX|GTX 16\d\d|RX [6-9]\d{3}|Arc\b|Radeon 8\d\d|TITAN RTX')
        try {
            Add-Helpers
            $hw.meshTier = [VicD3D12]::MeshShaderTier()
        } catch { $hw.meshTier = -1 }
        if ($hw.meshTier -ge 10) { $hw.mesh = $true; $hw.meshHow = 'Direct3D 12' }
        elseif ($hw.meshTier -eq 0) { $hw.mesh = [bool]$byName; $hw.meshHow = if ($byName) { 'name' } else { 'Direct3D 12' } }
        else { $hw.mesh = [bool]$byName; $hw.meshHow = 'name' }
        $Progress.stage = 'LOOKING FOR CONTROLLERS'
        Trace 'hw: controllers'
        try { $hw.pads = [VicPad]::Connected() } catch { }
        $hw.ds4 = [bool](Get-Process -Name 'DS4Windows' -ErrorAction SilentlyContinue)
        $hw.padList = Get-Pads
        $Progress.stage = 'OPENING'
        return $hw
    }

    # The same check on another thread, so the welcome window keeps moving while Windows answers.
    function Start-HardwareJob {
        $rs = [runspacefactory]::CreateRunspace()
        $rs.Open()
        $rs.SessionStateProxy.SetVariable('MeshCheck', $MeshCheck)
        $rs.SessionStateProxy.SetVariable('Progress', $Progress)
        $rs.SessionStateProxy.SetVariable('Here', $Here)
        $rs.SessionStateProxy.SetVariable('TraceFile', '')
        $job = [powershell]::Create()
        $job.Runspace = $rs
        $text = 'function Trace([string]$text) { }' + "`n" + 'function Add-Helpers {' + ${function:Add-Helpers}.ToString() + "}`n" +
                'function Get-Pads {' + ${function:Get-Pads}.ToString() + "}`n" +
                'function Get-Hardware {' + ${function:Get-Hardware}.ToString() + "}`n" + 'Get-Hardware'
        [void]$job.AddScript($text)
        return @{ job = $job; rs = $rs; handle = $job.BeginInvoke() }
    }

    function Get-Suggestion($hw) {
        $why = @()
        $r = @{ preset = 'series_s'; scale = 0.4; meshGroups = 'all'; shadows = $false; textureMax = '1024'; distance = '0' }
        if (-not $hw.mesh) {
            $r.preset = 'amriato'; $r.scale = 0.6667; $r.meshGroups = 'cars'; $r.textureMax = '512'; $r.distance = '0'
            $why += 'No mesh shaders here, so AMRIATO draws them its own way. On this kind of PC the processor is the limit, not the picture size, so 720p costs little.'
        } elseif ($hw.vramGb -ge 15 -and $hw.ramGb -ge 30) {
            $r.preset = 'series_x'; $r.scale = 1.0; $r.shadows = $true; $r.textureMax = '0'
            $why += 'Plenty of video memory and RAM: the console''s top profile at full size.'
        } elseif ($hw.vramGb -ge 11 -and $hw.ramGb -ge 23) {
            $r.scale = 0.6667; $r.shadows = $true; $r.textureMax = '2048'
            $why += 'Enough memory for the console''s own settings at its own 720p.'
        } else {
            $r.scale = 0.5
            $why += 'Mesh shaders are native here; memory decides the rest.'
        }
        if ($hw.mesh -and $hw.vramGb -gt 0 -and $hw.vramGb -lt 9) { $why += ('{0:0.#} GB of video memory: textures capped at 1024.' -f $hw.vramGb) }
        if ($hw.mesh -and (($hw.vramGb -gt 0 -and $hw.vramGb -lt 5.5) -or ($hw.ramGb -gt 0 -and $hw.ramGb -lt 14))) {
            $r.preset = 'low'; $r.textureMax = '512'; $why += 'Very little memory: the lowest texture budgets.'
        }
        if ($hw.ramGb -gt 0 -and $hw.ramGb -lt 20) { $why += ('{0:0} GB of RAM: close other apps before you play (Memory).' -f $hw.ramGb) }
        $r.why = ($why -join ' ')
        return $r
    }

    # ------------------------------------------------------------------ the game: the user's own copy
    function Test-GameDir([string]$dir) { return ([bool]$dir -and (Test-Path -LiteralPath (Join-Path $dir $GameExeName))) }
    function Find-GameDir {
        if (Test-GameDir ([string]$Cfg.gameDir)) { return [string]$Cfg.gameDir }
        $near = Join-Path $Root '..\Game'
        if (Test-Path -LiteralPath $near) {
            $near = (Resolve-Path -LiteralPath $near).Path
            if (Test-GameDir $near) { return $near }
        }
        return ''
    }
    $GameDir = Find-GameDir
    function Get-GameExe {
        if ($GameDir) { return (Join-Path $GameDir $GameExeName) }
        return $null
    }
    function Get-ExeState {
        $exe = Get-GameExe
        if (-not $exe) { return $null }
        try {
            $fs = [System.IO.File]::Open($exe, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            try {
                if ($fs.Length -ne 120181760) { return $null }
                $a = New-Object byte[] 8; $b = New-Object byte[] 4
                [void]$fs.Seek(0x7e8821, 'Begin'); [void]$fs.Read($a, 0, 8)
                [void]$fs.Seek(0x28f127e, 'Begin'); [void]$fs.Read($b, 0, 4)
            } finally { $fs.Close() }
            $native = ($a[5] -eq 0x90 -and $a[6] -eq 0x90 -and $a[7] -eq 0x90)
            return @{ native = $native; scale = [double][BitConverter]::ToSingle($b, 0) }
        } catch { return $null }
    }
    function Test-GameRunning {
        return [bool](Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'victory-foxhound*' -or $_.ProcessName -like 'victory-3d*' })
    }
    function Test-GameWindow {
        foreach ($one in [System.Diagnostics.Process]::GetProcesses()) {
            try { if ($one.ProcessName -like 'victory-foxhound*' -and $one.MainWindowHandle -ne [IntPtr]::Zero) { return $true } } catch { }
        }
        return $false
    }

    # ------------------------------------------------------------------ the last session, from its log
    function Get-LastSession {
        $logs = @('foxhound-fg-run.log', 'foxhound-bench-run.log') | ForEach-Object { Join-Path $Root $_ } | Where-Object { Test-Path -LiteralPath $_ }
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        foreach ($log in ($logs | Sort-Object { (Get-Item -LiteralPath $_).LastWriteTime } -Descending)) {
            try {
                $text = Read-Tail $log 8000000
                $found = [regex]::Matches($text, '([0-9.]+) fps, ([0-9.]+) ms/frame \([^)]*\)[^,]*, ([0-9]+) draws/frame')
                # frames of the world only: menus and loading screens have a few dozen draws
                $rows = @()
                foreach ($x in $found) {
                    $d = [double]::Parse($x.Groups[3].Value, $inv)
                    if ($d -ge 500) { $rows += , @([double]::Parse($x.Groups[1].Value, $inv), [double]::Parse($x.Groups[2].Value, $inv), $d) }
                }
                if ($rows.Count -lt 3) { continue }
                # the middle one of the whole session: what it was like most of the time
                $part = @($rows | Sort-Object { $_[0] })
                $mid = $part[[int][math]::Floor($part.Count / 2)]
                $best = $part[[int][math]::Floor($part.Count * 0.9)]
                return @{ fps = $mid[0]; ms = $mid[1]; draws = $mid[2]; best = $best[0]; when = (Get-Item -LiteralPath $log).LastWriteTime
                          kind = if ($log -like '*bench*') { 'benchmark' } else { 'play' } }
            } catch { }
        }
        return $null
    }

    # ------------------------------------------------------------------ the welcome window
    $Hw = $null
    $Reco = $null
    $Splash = $null
    if (-not $Snapshot -and -not $Apply) {
        Trace 'welcome window'
        try {
            $Splash = [Windows.Markup.XamlReader]::Parse((Get-Content -LiteralPath (Join-Path $Here 'Splash.xaml') -Raw -Encoding UTF8))
            $markImage = Load-Image 'mark.png'
            if ($markImage) { $Splash.FindName('Mark').Source = $markImage }
            $wordImage = Load-Image 'wordmark.png'
            if ($wordImage) { $Splash.FindName('WordImage').Source = $wordImage } else { $Splash.FindName('WordText').Visibility = 'Visible' }
            $iconImage = Load-Image 'icon.png'
            if ($iconImage) { $Splash.Icon = $iconImage }
            $Splash.Show()
            [void]$Splash.Activate()
        } catch { $Splash = $null }
        $hwJob = $null
        try { $hwJob = Start-HardwareJob } catch { $hwJob = $null }
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        while ($true) {
            Wait-Ms 70
            if ($Splash) { try { $Splash.FindName('SplashStatus').Text = [string]$Progress.stage } catch { } }
            $ready = (-not $hwJob) -or $hwJob.handle.IsCompleted
            if ($ready -and $clock.ElapsedMilliseconds -ge 1900) { break }
            if ($clock.ElapsedMilliseconds -gt 25000) { break }
        }
        if ($hwJob -and $hwJob.handle.IsCompleted) {
            try {
                $out = $hwJob.job.EndInvoke($hwJob.handle)
                if ($out -and $out.Count -gt 0) { $Hw = $out[$out.Count - 1] }
            } catch { $Hw = $null }
            try { $hwJob.job.Dispose(); $hwJob.rs.Close() } catch { }
        }
        if ($Hw -isnot [hashtable]) { $Hw = $null }
        Trace ('checks done in {0} ms, on the other thread: {1}' -f $clock.ElapsedMilliseconds, [bool]$Hw)
    }

    # ------------------------------------------------------------------ window
    Trace 'reading the window'
    $xamlName = 'Launcher.xaml'
    if (($DebugFlags -contains 'oldxaml') -and (Test-Path -LiteralPath (Join-Path $Here 'Launcher.shimmer.xaml'))) { $xamlName = 'Launcher.shimmer.xaml' }
    $xamlText = Get-Content -LiteralPath (Join-Path $Here $xamlName) -Raw -Encoding UTF8
    if ($Snapshot -or ($DebugFlags -contains 'noanim')) { $xamlText = [regex]::Replace($xamlText, '(?s)<EventTrigger RoutedEvent="FrameworkElement.Loaded">.*?</EventTrigger>', '') }
    if ($DebugFlags -contains 'noambient') { $xamlText = [regex]::Replace($xamlText, '(?s)<Window\.Triggers>.*?</Window\.Triggers>', '') }
    if ($DebugFlags -contains 'nofx') { $xamlText = [regex]::Replace($xamlText, '(?s)<Border\.Effect>.*?</Border\.Effect>', '') }
    $Win = [Windows.Markup.XamlReader]::Parse($xamlText)
    Trace 'window read'
    function El([string]$name) { return $Win.FindName($name) }
    function Res([string]$key) { return $Win.FindResource($key) }
    $Loading = $true
    $Shell = El 'Shell'
    try { Add-Helpers } catch { }
    if ($TraceFile -and -not $Snapshot) {
        try {
            [VicCrash]::Watch($TraceFile)
            if ($DebugFlags -contains 'dump') { [VicCrash]::DumpOnExit((Join-Path $Here 'exit-dump.dmp')) }
        } catch { Trace ('no crash watch: ' + $_.Exception.Message) }
    }

    $logoMark = Load-Image 'icon.png'
    if ($logoMark) { (El 'LogoMark').Source = $logoMark; $Win.Icon = $logoMark; (El 'WelLogo').Source = $logoMark }
    $logoWord = Load-Image 'wordmark.png'
    if ($logoWord) { (El 'LogoWord').Source = $logoWord } else { (El 'LogoText').Visibility = 'Visible' }

    function New-Text([string]$text, [string]$font, [double]$size, [string]$brush) {
        $t = New-Object Windows.Controls.TextBlock
        $t.Text = $text; $t.FontFamily = Res $font; $t.FontSize = $size; $t.Foreground = Res $brush
        return $t
    }
    function New-Seg([string]$text, [string]$group, $tag, [string]$tip) {
        $r = New-Object Windows.Controls.RadioButton
        $r.Style = Res 'Seg'; $r.Content = $text; $r.GroupName = $group; $r.Tag = $tag
        if ($tip) { $r.ToolTip = $tip }
        return $r
    }
    function New-Switch([bool]$on) {
        $c = New-Object Windows.Controls.CheckBox
        $c.Style = Res 'Switch'; $c.IsChecked = $on; $c.VerticalAlignment = 'Center'
        return $c
    }
    # a row of choices in one of the frames the window has ready
    function Add-Segs([string]$panel, [string]$group, $choices, [scriptblock]$onPick) {
        $list = @()
        foreach ($c in $choices) {
            $b = New-Seg ([string]$c.text) $group $c.tag ([string]$c.tip)
            $b.Add_Checked($onPick)
            [void](El $panel).Children.Add($b)
            $list += $b
        }
        return , $list
    }

    function Set-Status([string]$text, [string]$brush = 'Text2') { (El 'Status').Text = $text; (El 'Status').Foreground = Res $brush }
    function Get-ResChoice { return ($ResChoices | Where-Object { Test-Same $_.tag $Cfg.scale } | Select-Object -First 1) }

    function Update-Summary {
        $p = Get-Preset
        $res = Get-ResChoice
        $resText = if ($Cfg.upscaler -eq 'fsr4') { '720P FSR4' } elseif ($res) { $res.text.ToUpper() } else { ('{0:0.00}X' -f $Cfg.scale) }
        $mesh = ($MeshChoices | Where-Object { $_.tag -eq $Cfg.meshGroups } | Select-Object -First 1).text
        $dist = ($DistChoices | Where-Object { $_.tag -eq [string]$Cfg.distance } | Select-Object -First 1).text
        $n = $Overrides.Count
        $custom = if ($n -gt 0) { '  +{0} CHANGED' -f $n } else { '' }
        $fg = if ([string]$Cfg.frameGen -eq '0') { 'OFF' } else { [string]$Cfg.frameGen + 'X' }
        (El 'Summary').Text = ('{0}{1}  /  {2}  /  {3}  /  VIEW {4}  /  FRAMEGEN {5}' -f $p.name.ToUpper(), $custom, $resText, $mesh, $dist, $fg)
    }

    function Update-Hints {
        $res = Get-ResChoice
        $t = ''
        if ($Cfg.upscaler -eq 'fsr4') { $t = 'FSR 4 AI is on (Graphics): it fixes the render size at 1280 x 720.' }
        elseif ($res) {
            switch ($res.text) {
                '360p'  { $t = '640 x 360, upscaled to 1080p. The lightest picture there is.' }
                '432p'  { $t = '768 x 432, upscaled to 1080p. The fast default.' }
                '540p'  { $t = '960 x 540, upscaled to 1080p. Sharper, about 1 fps less on a GTX 1070.' }
                '720p'  { $t = '1280 x 720, upscaled to 1080p. What the console renders. Heavier.' }
                '900p'  { $t = '1600 x 900, upscaled to 1080p. For fast cards.' }
                '1080p' { $t = '1920 x 1080, no upscaling at all. For fast cards only.' }
            }
        }
        if ($t -and $Cfg.upscaler -ne 'fsr4' -and (Test-Cap 'liveres')) { $t += ' Also live in F5.' }
        (El 'ResHint').Text = $t

        $d = [string]$Cfg.distance
        if ($d -eq '0') { (El 'DistHint').Text = 'Everything the game wants to show.' }
        elseif (Test-Cap 'distance') { (El 'DistHint').Text = ('Nothing past about {0} m is drawn. Also live in F5.' -f $d) }
        else { (El 'DistHint').Text = 'Needs the new engine (Setup). This one draws everything.' }

        $u = ''
        switch ([string]$Cfg.upscaler) {
            'clean'  { $u = 'Off: every frame stands on its own, stretched up from the render size. No trails behind moving things, rougher edges. For no upscaling at all, pick 1080p on the Play page.'
                       if (-not (Test-Cap 'clean')) { $u += ' It needs the new engine (Setup); until then the upscaler stays on.' } }
            'native' { $u = 'On: the game''s upscaler builds each picture from past frames. Smooth edges; at low frame rates moving things leave trails.' }
            'fsr4'   { $u = 'The console''s FSR 4 network: sharp, and heavy. It runs every frame and fixes the render size at 720p.' }
        }
        (El 'UpHint').Text = $u

        $m = ''
        if ($Hw -and $Hw.mesh) { $m = 'This GPU draws meshes natively: keep ALL.' }
        elseif ($Cfg.meshGroups -eq 'all') { $m = 'The whole world is drawn. On a card without mesh shaders that is about 2 fps under FAST.' }
        elseif ($Cfg.meshGroups -eq 'fast') { $m = 'The quickest. The heaviest mesh programs are left out: parts of the road and some clothes stay black.' }
        else { $m = 'Each step to the right draws more of the world and costs a little more.' }
        (El 'MeshHint').Text = $m
        $em = ''
        if ($Hw) {
            $want = if ($Cfg.meshEmu -eq 'auto') { -not $Hw.mesh } else { $Cfg.meshEmu -eq 'on' }
            if ($Cfg.meshEmu -eq 'auto') { $em = if ($Hw.mesh) { 'This GPU has mesh shaders: emulation is off.' } else { 'This GPU has no mesh shaders: emulation is on.' } }
            elseif ($want) { $em = if ($Hw.mesh) { 'On by hand. This GPU does not need it.' } else { 'On. This GPU needs it.' } }
            else { $em = if ($Hw.mesh) { 'Off. This GPU draws meshes itself.' } else { 'Off, on a GPU without mesh shaders: most of the world will be missing.' } }
        }
        (El 'EmuHint').Text = $em
    }

    # ---- modes
    $PresetTiles = @{}
    function Apply-PresetLauncher {
        $prop = (Get-Preset).PSObject.Properties['launcher']
        if ($prop -and $prop.Value) { foreach ($one in $prop.Value.PSObject.Properties) { Set-CfgValue $one.Name $one.Value } }
        Update-DistSets
    }
    function Build-Presets {
        $grid = El 'PresetGrid'
        foreach ($p in $Presets) {
            $tile = New-Object Windows.Controls.RadioButton
            $tile.Style = Res 'Tile'; $tile.GroupName = 'preset'; $tile.Tag = $p.id; $tile.Height = 92
            $sp = New-Object Windows.Controls.StackPanel
            $top = New-Object Windows.Controls.DockPanel
            $pill = New-Object Windows.Controls.Border
            $pill.CornerRadius = [Windows.CornerRadius]::new(6); $pill.Padding = [Windows.Thickness]::new(7, 2, 7, 2)
            $pill.Background = New-Object Windows.Media.SolidColorBrush([Windows.Media.Color]::FromArgb(0x40, 0, 0, 0))
            $pill.VerticalAlignment = 'Center'
            $pillText = New-Text ([string]$p.tag) 'Mono' 9 'Text3'
            $pill.Child = $pillText
            [Windows.Controls.DockPanel]::SetDock($pill, 'Right')
            [void]$top.Children.Add($pill)
            $name = New-Text ([string]$p.name) 'Sans' 16 'Text1'
            $name.FontWeight = [Windows.FontWeights]::SemiBold
            [void]$top.Children.Add($name)
            [void]$sp.Children.Add($top)
            $blurb = New-Text ([string]$p.blurb) 'Sans' 11.5 'Text2'
            $blurb.TextWrapping = 'Wrap'; $blurb.Margin = [Windows.Thickness]::new(0, 7, 0, 0); $blurb.LineHeight = 16
            [void]$sp.Children.Add($blurb)
            $tile.Content = $sp
            $tile.Add_Checked({ param($who, $e)
                if ($script:Loading) { return }
                $Cfg.preset = [string]$who.Tag
                Apply-PresetLauncher
                Sync-Controls
                Set-Status $(if ($Overrides.Count) { 'Mode changed. Your {0} own changes in Advanced are kept (RESET TO MODE there clears them).' -f $Overrides.Count } else { 'Mode changed. Nothing is written until you press SAVE or PLAY.' })
                Ensure-Engine
            })
            [void]$grid.Children.Add($tile)
            $PresetTiles[$p.id] = @{ tile = $tile; pillText = $pillText; tag = [string]$p.tag }
        }
    }
    function Mark-Suggested {
        foreach ($id in $PresetTiles.Keys) {
            $t = $PresetTiles[$id]
            if ($Reco -and $Reco.preset -eq $id) { $t.pillText.Text = 'SUGGESTED'; $t.pillText.Foreground = Res 'CobaltHi' }
            else { $t.pillText.Text = $t.tag; $t.pillText.Foreground = Res 'Text3' }
        }
    }

    # ---- rows shared by several pages
    function New-Row([string]$title, [string]$desc, $control, [bool]$mono = $false) {
        $row = New-Object Windows.Controls.Border
        $row.BorderBrush = Res 'Line'; $row.BorderThickness = [Windows.Thickness]::new(0, 0, 0, 1); $row.Padding = [Windows.Thickness]::new(0, 11, 0, 11)
        $g = New-Object Windows.Controls.Grid
        $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = [Windows.GridLength]::new(1, 'Star')
        $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = [Windows.GridLength]::Auto
        [void]$g.ColumnDefinitions.Add($c0); [void]$g.ColumnDefinitions.Add($c1)
        $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'; $sp.Margin = [Windows.Thickness]::new(0, 0, 18, 0)
        $a = if ($mono) { New-Text $title 'Mono' 12 'Text1' } else { New-Text $title 'Sans' 13 'Text1' }
        if (-not $mono) { $a.FontWeight = [Windows.FontWeights]::SemiBold }
        [void]$sp.Children.Add($a)
        $d = $null
        if ($desc) {
            $d = New-Text $desc 'Sans' 11.5 'Text3'; $d.TextWrapping = 'Wrap'; $d.Margin = [Windows.Thickness]::new(0, 3, 0, 0)
            [void]$sp.Children.Add($d)
        }
        [void]$g.Children.Add($sp)
        $control.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($control, 1)
        [void]$g.Children.Add($control)
        $row.Child = $g
        return @{ row = $row; title = $a; desc = $d }
    }
    function New-Group([string]$text, $stack, [double]$top = 22) {
        $t = New-Text $text 'Mono' 10.5 'CobaltHi'; $t.Margin = [Windows.Thickness]::new(0, $top, 0, 2)
        [void]$stack.Children.Add($t)
    }
    function New-SegFrame($buttons, [double]$width, [double]$height = 36) {
        $f = New-Object Windows.Controls.Border
        $f.Style = Res 'SegFrame'; $f.Width = $width; $f.Height = $height
        $u = New-Object Windows.Controls.Primitives.UniformGrid; $u.Rows = 1
        foreach ($b in $buttons) { [void]$u.Children.Add($b) }
        $f.Child = $u
        return $f
    }
    function New-Field([string]$text, [double]$width, [string]$key) {
        $t = New-Object Windows.Controls.TextBox
        $t.Style = Res 'Field'; $t.Text = $text; $t.Width = $width; $t.Height = 32; $t.Tag = $key
        return $t
    }
    # a row of choices bound to one setting, by its key
    $CfgSegs = @{}
    function New-CfgSegs([string]$key, $choices) {
        $list = @()
        foreach ($c in $choices) {
            $r = New-Seg ([string]$c[1]) ('cfg_' + $key) @($key, [string]$c[0]) ''
            $r.Add_Checked({ param($who, $e)
                if ($script:Loading) { return }
                $Cfg[[string]$who.Tag[0]] = [string]$who.Tag[1]
                Ensure-Engine
                Update-Hints; Update-Summary
            })
            $list += $r
        }
        $CfgSegs[$key] = $list
        return , $list
    }
    # a switch bound to one setting
    $CfgSwitches = @{}
    function New-CfgSwitch([string]$key, [string]$cap = '') {
        $sw = New-Switch ([bool]$Cfg[$key]); $sw.Tag = @($key, $cap)
        $sw.Add_Click({ param($who, $e)
            $Cfg[[string]$who.Tag[0]] = [bool]$who.IsChecked
            Ensure-Engine
            Update-Hints; Update-Summary
            if ([string]$who.Tag[0] -like 'pad*') { Show-Pads }
        })
        $CfgSwitches[$key] = $sw
        return $sw
    }

    # ---- play page: render resolution and render distance
    $ResButtons = @(); $DistButtons = @(); $OutButtons = @(); $MeshButtons = @(); $EmuButtons = @(); $UpButtons = @()
    $ToggleSwitches = @{}
    $AdvControls = @{}
    function Build-Play {
        $script:ResButtons = Add-Segs 'ResSeg' 'res' $ResChoices { param($who, $e) if ($script:Loading) { return }; $Cfg.scale = [double]$who.Tag; Update-Hints; Update-Summary }
        $script:DistButtons = Add-Segs 'DistSeg' 'dist' $DistChoices { param($who, $e)
            if ($script:Loading) { return }
            $Cfg.distance = [string]$who.Tag
            Ensure-Engine
            Update-Hints; Update-Summary }
    }
    function Build-Graphics {
        $script:MeshButtons = Add-Segs 'MeshSeg' 'mesh' $MeshChoices { param($who, $e) if ($script:Loading) { return }; $Cfg.meshGroups = [string]$who.Tag; Update-Hints; Update-Summary }
        $script:EmuButtons = Add-Segs 'EmuSeg' 'meshemu' $EmuChoices { param($who, $e) if ($script:Loading) { return }; $Cfg.meshEmu = [string]$who.Tag; Update-MeshCard; Update-Hints }
        $script:UpButtons = Add-Segs 'UpSeg' 'upscaler' $UpChoices { param($who, $e)
            if ($script:Loading) { return }
            $Cfg.upscaler = [string]$who.Tag
            Ensure-Engine
            Update-Hints; Update-Summary }

        $toggles = @(
            @{ key = 'sharpen'; title = 'Sharpen';         sub = 'A light sharpening pass' },
            @{ key = 'shadows'; title = 'Shadow maps';     sub = 'Off is faster' },
            @{ key = 'hud';     title = 'Stats on screen'; sub = 'FPS and memory, F5 menu' }
        )
        (El 'ToggleGrid').Columns = $toggles.Count
        foreach ($t in $toggles) {
            $card = New-Object Windows.Controls.Border
            $card.CornerRadius = [Windows.CornerRadius]::new(11); $card.Background = Res 'CardBg'; $card.BorderBrush = Res 'Line'
            $card.BorderThickness = [Windows.Thickness]::new(1); $card.Padding = [Windows.Thickness]::new(15, 11, 13, 11)
            $card.Margin = [Windows.Thickness]::new(0, 0, 10, 0)
            $dock = New-Object Windows.Controls.DockPanel
            $sw = New-Switch ([bool]$Cfg[$t.key]); $sw.Tag = $t.key
            [Windows.Controls.DockPanel]::SetDock($sw, 'Right')
            $sw.Add_Click({ param($who, $e) $Cfg[[string]$who.Tag] = [bool]$who.IsChecked; Update-Summary })
            [void]$dock.Children.Add($sw)
            $sp = New-Object Windows.Controls.StackPanel
            $a = New-Text $t.title 'Sans' 12.5 'Text1'; $a.FontWeight = [Windows.FontWeights]::SemiBold
            $b = New-Text $t.sub 'Sans' 10.5 'Text3'; $b.Margin = [Windows.Thickness]::new(0, 3, 0, 0); $b.TextTrimming = 'CharacterEllipsis'
            [void]$sp.Children.Add($a); [void]$sp.Children.Add($b)
            [void]$dock.Children.Add($sp)
            $card.Child = $dock
            [void](El 'ToggleGrid').Children.Add($card)
            $ToggleSwitches[$t.key] = $sw
        }

        $st = El 'AdvStack'
        New-Group 'FRAMES' $st 20
        [void]$st.Children.Add((New-Row 'FrameGen' 'Frame generation for cards that have none of their own. It makes extra frames between the real ones: 2X doubles what you see, 4X shows four for each real one.' (New-SegFrame (New-CfgSegs 'frameGen' @(@('0', 'OFF'), @('2', '2X'), @('3', '3X'), @('4', '4X'))) 250)).row)
        [void]$st.Children.Add((New-Row 'FrameGen engine' 'Who makes the extra frames. AMRIATO is our own. AMD BASED is built on AMD''s FSR 3 frame generation: it needs about a minute after the start to get ready, and ours fills in until then. Needs the NEWEST engine. In the game: F5, Advanced.' (New-SegFrame (New-CfgSegs 'fgEngine' @(@('ours', 'AMRIATO'), @('amd', 'AMD BASED'))) 250)).row)

        New-Group 'EFFECTS' $st
        [void]$st.Children.Add((New-Row 'Lamp glow in the air' 'The haze around lamps and lights, and a reflection pass that finds nothing without ray tracing. Off is a little faster; the air looks clearer.' (New-CfgSwitch 'fxGlow')).row)
        [void]$st.Children.Add((New-Row 'Strand hair' 'Hair drawn strand by strand. Off saves a little; people get flat hair or none.' (New-CfgSwitch 'fxHair')).row)
        [void]$st.Children.Add((New-Row 'Mirrors' 'The world drawn a second time inside mirrors. Off: mirrors stay blank.' (New-CfgSwitch 'fxMirrors')).row)
        [void]$st.Children.Add((New-Row 'Footprints and flattened grass' 'Marks that people and cars leave on soft ground.' (New-CfgSwitch 'fxTrails')).row)
        [void]$st.Children.Add((New-Row 'Particles' 'Smoke, sparks, spray, dust and blood in the air. Off: none of them are drawn. Also live in F5 (Advanced) with the newest engine.' (New-CfgSwitch 'fxParticles')).row)
        [void]$st.Children.Add((New-Row 'Decals' 'Blood, bullet marks and stains painted onto surfaces. The newest engine switches them off by itself the first time they would break the picture. Also live in F5.' (New-CfgSwitch 'fxDecals')).row)
        [void]$st.Children.Add((New-Row 'Screen effects' 'A group of draws the game lays over the whole picture. If the screen glitches when blood or water gets on it, try this off. Also live in F5.' (New-CfgSwitch 'fxScreen')).row)

        New-Group 'SCREEN' $st
        [void]$st.Children.Add((New-Row 'Output size' 'The screen size the game is told it has. Costs nothing measurable. Render resolution, on the Play page, is what costs.' (New-SegFrame (New-CfgSegs 'display' @(@('1280x720', '1280 x 720'), @('1600x900', '1600 x 900'), @('1920x1080', '1920 x 1080'))) 380)).row)
        [void]$st.Children.Add((New-Row 'Game window' 'How the game''s window opens. Maximized fills the screen and keeps the title bar. Full screen has no frame. F6 in the game frees the mouse. Needs the newest engine.' (New-SegFrame (New-CfgSegs 'window' @(@('', 'WINDOW'), @('maximized', 'MAXIMIZED'), @('fullscreen', 'FULL SCREEN'))) 330)).row)

        New-Group 'LIGHT' $st
        $f = New-Field ([string]$Cfg.ambient) 110 'ambient'
        $f.Add_LostFocus({ param($who, $e) $Cfg.ambient = ([string]$who.Text).Trim() })
        $AdvControls['ambient'] = $f
        [void]$st.Children.Add((New-Row 'Indirect light' 'Stands in for the ray-traced bounce light, which the engine leaves out. 1 is the full estimate, 0 turns it off.' $f).row)

        New-Group 'TEXTURES' $st
        [void]$st.Children.Add((New-Row 'Largest texture' 'Bigger textures keep only their smaller levels on the card. 512 is the lightest, 1024 fits 8 GB of video memory.' (New-SegFrame (New-CfgSegs 'textureMax' @(@('512', '512'), @('1024', '1024'), @('2048', '2048'), @('0', 'FULL'))) 250)).row)
        [void]$st.Children.Add((New-Row 'Texture loading' 'How much of each frame may go to bringing textures in: 8, 16 or 24 ms. More fills in blank surfaces sooner after a load and costs frame rate while it does.' (New-SegFrame (New-CfgSegs 'texPass' @(@('8', 'CALM'), @('16', 'QUICK'), @('24', 'EAGER'))) 250)).row)

        $ex = El 'ExtraStack'
        # the engine's test switches: out of sight until asked for
        $dev = New-Object Windows.Controls.StackPanel
        $dev.Visibility = if ($Cfg.expert) { 'Visible' } else { 'Collapsed' }
        $script:DevStack = $dev
        New-Group 'FOR DEVELOPERS' $ex 4
        $devSw = New-CfgSwitch 'expert'
        $devSw.Add_Click({ param($who, $e) if ($script:DevStack) { $script:DevStack.Visibility = if ($who.IsChecked) { 'Visible' } else { 'Collapsed' } } })
        [void]$ex.Children.Add((New-Row 'Developer switches' 'Engine experiments and test switches. They are for finding problems, not for playing. Leave this off.' $devSw).row)
        New-Group 'ENGINE SWITCHES' $dev 14
        $f = New-Field ([string]$Cfg.extraEnv) 380 'extraEnv'
        $f.Height = 84; $f.AcceptsReturn = $true; $f.TextWrapping = 'NoWrap'; $f.VerticalContentAlignment = 'Top'; $f.VerticalScrollBarVisibility = 'Auto'
        $f.Add_LostFocus({ param($who, $e) $Cfg.extraEnv = [string]$who.Text })
        $AdvControls['extraEnv'] = $f
        [void]$dev.Children.Add((New-Row 'Engine report in the log' 'The engine writes down what each frame is made of and what the cuts did. It costs some speed, so switch it on only for a test run.' (New-CfgSwitch 'diag')).row)
        [void]$dev.Children.Add((New-Row 'Own core for the engine''s main worker' 'An experiment for speed: the one engine thread every frame waits on gets a processor core to itself. The picture cannot change. It may help or cost a little: compare the frame rate with it on and off. Needs the newest engine.' (New-CfgSwitch 'submitCore')).row)
        New-Group 'SPEED EXPERIMENTS (NEWEST ENGINE)' $dev
        [void]$dev.Children.Add((New-Row 'Keep built draw programs for the next start' 'Each start rebuilds about two thousand draw programs, and things stay black until theirs is ready. This keeps them: the first start with it on stores, the second loads. If colours come out banded or blocky, switch it off.' (New-CfgSwitch 'keepPrograms')).row)
        [void]$dev.Children.Add((New-Row 'Main worker first' 'The engine''s translating threads step back one priority level so the thread every frame waits on runs first. Timing only.' (New-CfgSwitch 'spFirst')).row)
        [void]$dev.Children.Add((New-Row 'More helper threads' 'Seven helpers for the main worker instead of four. Timing only. May help or cost a little.' (New-CfgSwitch 'spWide')).row)
        [void]$dev.Children.Add((New-Row 'Bigger batches for the card' 'More of a frame is handed to the card in one go. Timing only.' (New-CfgSwitch 'spJoin')).row)
        [void]$dev.Children.Add((New-Row 'Skip repeated calls' 'Leaves out calls that set what is already set. If objects come out with wrong shapes, switch it off.' (New-CfgSwitch 'spBind')).row)
        [void]$dev.Children.Add((New-Row 'Send work in one go' 'Work for the card is collected up to the next point where the game needs an answer back, then sent together. WAIT also holds on a moment for more to arrive: try it at 540p and below, where the card has spare time. Timing only.' (New-SegFrame (New-CfgSegs 'spBatch' @(@('0', 'OFF'), @('1', 'ON'), @('2', 'WAIT'))) 220)).row)
        [void]$dev.Children.Add((New-Row 'Fewer full stops when memory is tight' 'When memory runs short the engine stops everything for a moment to let go of what nothing uses. This does it every 4 seconds, not every 1.5. It holds more memory: if the game starts to hitch badly or closes, switch it off.' (New-CfgSwitch 'spLand')).row)
        [void]$dev.Children.Add((New-Row 'Tidy up on a helper thread' 'The clean-up after work is sent to the card moves off the main worker. Timing only.' (New-CfgSwitch 'spStages')).row)
        [void]$dev.Children.Add((New-Row 'Extra switches' 'For people who know the engine: one NAME=value per line. Written last, so they win over everything else.' $f).row)
        [void]$ex.Children.Add($dev)
    }

    # ---- the game's own settings, one row a field (built when the Advanced page is first opened)
    $GameRows = @{}
    $GameBuilt = $false
    $EnumNames = @('LOW', 'MED', 'HIGH', 'ULTRA')
    function Set-GameValue([string]$name, $value) {
        $f = $FieldByName[$name]
        if (Test-Same $value (Get-PresetValue $f)) { [void]$Overrides.Remove($name) } else { $Overrides[$name] = $value }
        Update-GameRow $name
        Update-Summary
    }
    function Update-GameRow([string]$name) {
        $f = $FieldByName[$name]; $r = $GameRows[$name]
        if (-not $r) { return }
        $v = Get-FieldValue $f
        $changed = -not (Test-Same $v $f.s)
        $r.title.Foreground = if ($Overrides.ContainsKey($name)) { Res 'CobaltHi' } elseif ($changed) { Res 'Text1' } else { Res 'Text2' }
        $old = $script:Loading; $script:Loading = $true
        try {
            if ($r.kind -eq 'enum') { for ($i = 0; $i -lt $r.buttons.Count; $i++) { $r.buttons[$i].IsChecked = ([int]$v -eq $i) } }
            elseif ($r.kind -eq 'bool') { $r.control.IsChecked = ([int]$v -ne 0) }
            elseif ($r.kind -ne 'fixed') { $r.control.Text = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0}', $v) }
        } finally { $script:Loading = $old }
    }
    function Refresh-GameRows { foreach ($n in @($GameRows.Keys)) { Update-GameRow $n } }
    function Build-Game {
        if ($script:GameBuilt) { return }
        $script:GameBuilt = $true
        $st = El 'GameStack'
        $block = ''
        foreach ($f in $Schema) {
            if ($f.block -ne $block) {
                $block = $f.block
                New-Group $(if ($block -eq 'graphics') { 'THE GAME: GRAPHICS' } else { 'THE GAME: ADVANCED GRAPHICS' }) $st 22
            }
            $stock = if ($f.kind -eq 'enum' -and [int]$f.s -lt 4) { $EnumNames[[int]$f.s] } else { [string]$f.s }
            $desc = 'Console: ' + $stock
            $entry = @{ kind = $f.kind }
            if ($f.kind -eq 'enum' -and [int]$f.s -ge 4) {
                $c = New-Text 'SET BY THE GAME' 'Mono' 10.5 'Text3'; $entry.kind = 'fixed'; $entry.control = $c
            } elseif ($f.kind -eq 'enum') {
                $bs = @()
                for ($i = 0; $i -lt 4; $i++) {
                    $rb = New-Seg $EnumNames[$i] ('g_' + $f.name) @($f.name, $i) ''
                    $rb.FontSize = 10.5
                    $rb.Add_Checked({ param($who, $e) if ($script:Loading) { return }; Set-GameValue ([string]$who.Tag[0]) ([int]$who.Tag[1]) })
                    $bs += $rb
                }
                $c = New-SegFrame $bs 250 32; $entry.buttons = $bs; $entry.control = $c
            } elseif ($f.kind -eq 'bool') {
                $c = New-Switch $false; $c.Tag = $f.name
                $c.Add_Click({ param($who, $e) Set-GameValue ([string]$who.Tag) $(if ($who.IsChecked) { 1 } else { 0 }) })
                $entry.control = $c
            } else {
                $c = New-Field '' 110 $f.name
                $c.Add_LostFocus({ param($who, $e)
                    $fld = $FieldByName[[string]$who.Tag]
                    $num = 0.0
                    if ([double]::TryParse(([string]$who.Text).Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$num)) {
                        if ($fld.kind -ne 'float') { $num = [math]::Round($num) }
                        Set-GameValue $fld.name $num
                    } else { Update-GameRow $fld.name }
                })
                $entry.control = $c
            }
            $row = New-Row $f.name $desc $entry.control $true
            $row.row.Padding = [Windows.Thickness]::new(0, 7, 0, 7)
            $entry.title = $row.title
            $GameRows[$f.name] = $entry
            [void]$st.Children.Add($row.row)
        }
        Refresh-GameRows
    }

    # ---- this PC
    function Update-MeshCard {
        if (-not $Hw) { return }
        $patch = (Test-Path -LiteralPath (Join-Path $Root 'd3d12.dll')) -or (Test-Path -LiteralPath (Join-Path $Root 'd3d12.dll.off'))
        $want = if ($Cfg.meshEmu -eq 'auto') { -not $Hw.mesh } else { $Cfg.meshEmu -eq 'on' }
        $dot = 'Bad'; $title = 'Mesh shaders: off'; $text = 'This GPU has none and emulation is off: most of the world will not be drawn.'
        if ($Hw.mesh -and -not $want) {
            $dot = 'Good'; $title = 'Mesh shaders: native'; $text = 'This GPU draws the game''s geometry itself. Emulation stays off.'
        } elseif ($want -and -not $patch) {
            $dot = 'Bad'; $title = 'Mesh shader patch missing'; $text = 'Emulation is asked for, but d3d12.dll is not in the folder.'
        } elseif ($want) {
            $dot = 'Warn'; $title = 'Mesh shaders: emulated'
            $text = if ($Hw.mesh) { 'This GPU has them, but emulation is switched on by hand.' } else { 'This GPU has no mesh shaders, so AMRIATO draws the world through its own conversion. It works, and it costs frame rate.' }
        }
        (El 'MeshDot').Fill = Res $dot; (El 'MeshTitle').Text = $title; (El 'MeshText').Text = $text
        (El 'ChipMeshDot').Fill = Res $dot; (El 'ChipMeshText').Text = $title; (El 'ChipMesh').ToolTip = $text
    }
    function Get-PadSummary {
        if (-not $Hw) { return 'Controller' }
        $list = @($Hw.padList)
        $other = @($list | Where-Object { $_.kind -ne 'xbox' })
        if ($Hw.pads -gt 0 -and $Hw.ds4 -and $other.Count) { return ('{0} through DS4Windows' -f $other[0].name) }
        if ($Hw.pads -gt 0) { return 'Xbox type controller' }
        if ($other.Count) { return $other[0].name }
        return 'No controller'
    }
    function Show-Hardware {
        (El 'HwGpu').Text = $Hw.gpu; (El 'HwGpu').ToolTip = $Hw.gpu
        (El 'HwVram').Text = if ($Hw.vramGb -gt 0) { '{0:0.#} GB' -f $Hw.vramGb } else { 'unknown' }
        (El 'HwCpu').Text = $Hw.cpu; (El 'HwCpu').ToolTip = $Hw.cpu
        (El 'HwThreads').Text = if ($Hw.cores -gt 0) { '{0} cores / {1} threads' -f $Hw.cores, $Hw.threads } else { 'unknown' }
        (El 'HwRam').Text = if ($Hw.ramGb -gt 0) { '{0:0} GB  ({1:0.0} free now)' -f $Hw.ramGb, $Hw.freeGb } else { 'unknown' }
        (El 'HwOs').Text = $Hw.os
        (El 'RailGpu').Text = ($Hw.gpu -replace '^NVIDIA GeForce |^AMD Radeon |^Intel\(R\) ', ''); (El 'RailGpu').ToolTip = $Hw.gpu
        (El 'HeroTitle').Text = $Hw.gpu
        $bits = @()
        if ($Hw.vramGb -gt 0) { $bits += ('{0:0.#} GB video memory' -f $Hw.vramGb) }
        if ($Hw.cpu -ne 'Not found') { $bits += $Hw.cpu }
        if ($Hw.threads -gt 0) { $bits += ('{0} threads' -f $Hw.threads) }
        (El 'HeroSub').Text = ($bits -join '   /   ')
        (El 'ChipRam').Text = if ($Hw.ramGb -gt 0) { '{0:0} GB RAM, {1:0.0} free' -f $Hw.ramGb, $Hw.freeGb } else { 'RAM unknown' }
        (El 'HwPad').Text = Get-PadSummary
        Update-MeshCard
        $script:Reco = Get-Suggestion $Hw
        $p = $Presets | Where-Object { $_.id -eq $Reco.preset } | Select-Object -First 1
        $res = ($ResChoices | Where-Object { Test-Same $_.tag $Reco.scale } | Select-Object -First 1).text
        (El 'RecoTitle').Text = '{0}  /  {1}' -f $p.name, $res
        (El 'RecoText').Text = $Reco.why
        Mark-Suggested
        Update-Hints
        Show-Pads
    }
    function Show-LastSession {
        $l = Get-LastSession
        if (-not $l) { return }
        (El 'LastFps').Text = '{0:0.0}' -f $l.fps
        (El 'LastLine').Text = 'BEST STRETCH {0:0.0}  /  {1:N0} DRAWS' -f $l.best, $l.draws
        (El 'LastWhen').Text = ('{0:yyyy-MM-dd HH:mm}  /  {1}' -f $l.when, $l.kind).ToUpper()
    }
    function Use-Suggestion {
        if (-not $Reco) { return }
        $Cfg.preset = $Reco.preset
        Apply-PresetLauncher
        $Cfg.scale = $Reco.scale; $Cfg.meshGroups = $Reco.meshGroups; $Cfg.shadows = $Reco.shadows; $Cfg.textureMax = $Reco.textureMax; $Cfg.distance = $Reco.distance
        Update-DistSets
        Sync-Controls
        Ensure-Engine
    }

    # ---- controls from settings
    function Sync-Engine {
        $old = $script:Loading; $script:Loading = $true
        try { foreach ($b in $EngineButtons) { $b.IsChecked = ([string]$b.Tag -eq [string]$Cfg.build) } } finally { $script:Loading = $old }
        $one = Get-Engine
        (El 'EngineHint').Text = [string]$one.note
    }
    # An option that only a newer engine understands: switch to an engine that has it, if one is in the folder.
    function Require-Cap([string]$cap) {
        if (Test-Cap $cap) { return $true }
        $other = @($Engines | Where-Object { @($_.caps) -contains $cap }) | Select-Object -Last 1
        if ($other) {
            $Cfg.build = [string]$other.file
            Sync-Engine; Update-Hints
            Set-Status ('This needs the {0} engine: switched to it. Setup changes it back.' -f $other.name) 'Warn'
            return $true
        }
        Set-Status 'Saved. It starts working with the next engine build.' 'Warn'
        return $false
    }
    # What the settings ask of the engine, by name.
    function Get-NeededCaps {
        $need = @()
        if ([string]$Cfg.distance -ne '0') { $need += 'distance' }
        if (@('clean', 'soft') -contains [string]$Cfg.upscaler) { $need += 'clean' }
        if ($Cfg.padSwapAB -or $Cfg.padSwapXY -or $Cfg.padSwapSticks -or $Cfg.padSwapShoulders -or $Cfg.padInvertLY -or $Cfg.padInvertRY -or
            ([int]$Cfg.padDeadzone -gt 0) -or ([int]$Cfg.padTriggerDeadzone -gt 0) -or (-not $Cfg.padRumble)) { $need += 'padedit' }
        if ((-not $Cfg.fxMirrors) -or (-not $Cfg.fxTrails) -or (-not $Cfg.fxParticles) -or (-not $Cfg.fxDecals) -or (-not $Cfg.fxScreen)) { $need += 'draws' }
        if ($Cfg.padBuiltin -and $Hw) {
            $pads = @($Hw.padList)
            if (@($pads | Where-Object { $_.kind -ne 'xbox' }).Count -and -not @($pads | Where-Object { $_.kind -eq 'xbox' }).Count) { $need += 'pads' }
        }
        return , $need
    }
    function Get-MissingCaps {
        $have = @((Get-Engine).caps)
        $need = Get-NeededCaps
        return , @($need | Where-Object { $have -notcontains $_ })
    }
    # A setting that only a newer engine understands switches the launcher to an engine that has it, if one is in the folder.
    function Ensure-Engine {
        $need = Get-NeededCaps
        $miss = Get-MissingCaps
        if (-not $miss.Count) { return }
        $best = $null
        foreach ($one in $Engines) {
            $caps = @($one.caps)
            if (-not @($need | Where-Object { $caps -notcontains $_ }).Count) { $best = $one }
        }
        if ($best) {
            $Cfg.build = [string]$best.file
            Sync-Engine
            Update-Hints
            Set-Status ('These settings need the {0} engine: switched to it. Setup changes it back.' -f $best.name) 'Warn'
        } else {
            Set-Status 'Some of these settings start working with the next engine build.' 'Warn'
        }
    }
    function Sync-Controls {
        $script:Loading = $true
        try {
            foreach ($id in $PresetTiles.Keys) { $PresetTiles[$id].tile.IsChecked = ($id -eq $Cfg.preset) }
            foreach ($b in $ResButtons) { $b.IsChecked = (Test-Same $b.Tag $Cfg.scale) }
            foreach ($b in $DistButtons) { $b.IsChecked = ([string]$b.Tag -eq [string]$Cfg.distance) }
            foreach ($b in $MeshButtons) { $b.IsChecked = ([string]$b.Tag -eq $Cfg.meshGroups) }
            foreach ($b in $EmuButtons) { $b.IsChecked = ([string]$b.Tag -eq $Cfg.meshEmu) }
            foreach ($b in $UpButtons) { $b.IsChecked = ([string]$b.Tag -eq $Cfg.upscaler) }
            foreach ($k in $ToggleSwitches.Keys) { $ToggleSwitches[$k].IsChecked = [bool]$Cfg[$k] }
            foreach ($k in $CfgSegs.Keys) { foreach ($b in $CfgSegs[$k]) { $b.IsChecked = ([string]$b.Tag[1] -eq [string]$Cfg[$k]) } }
            foreach ($k in $CfgSwitches.Keys) { $CfgSwitches[$k].IsChecked = [bool]$Cfg[$k] }
            if ($script:DevStack) { $script:DevStack.Visibility = if ($Cfg.expert) { 'Visible' } else { 'Collapsed' } }
            foreach ($k in @('ambient', 'extraEnv')) { $AdvControls[$k].Text = [string]$Cfg[$k] }
            Sync-Engine
        } finally { $script:Loading = $false }
        Refresh-GameRows
        Update-Hints
        Update-Summary
    }

    # ---- controller page
    $PadBrushOn = $null
    $PadLast = ''
    function Build-Controller {
        $st = El 'PadStack'
        New-Group 'SUPPORT' $st 4
        [void]$st.Children.Add((New-Row 'Built-in support for any controller' 'PlayStation, Switch and other pads work with no extra app. It is used only while no Xbox type pad is seen, so DS4Windows and Steam Input keep working as before.' (New-CfgSwitch 'padBuiltin' 'pads')).row)
        New-Group 'BUTTONS' $st
        [void]$st.Children.Add((New-Row 'Swap A and B' 'For pads with the Nintendo layout, or if confirm and back feel the wrong way round.' (New-CfgSwitch 'padSwapAB' 'padedit')).row)
        [void]$st.Children.Add((New-Row 'Swap X and Y' '' (New-CfgSwitch 'padSwapXY' 'padedit')).row)
        [void]$st.Children.Add((New-Row 'Swap bumpers and triggers' 'LB with LT and RB with RT.' (New-CfgSwitch 'padSwapShoulders' 'padedit')).row)
        New-Group 'STICKS' $st
        [void]$st.Children.Add((New-Row 'Swap the sticks' 'Left stick looks, right stick moves.' (New-CfgSwitch 'padSwapSticks' 'padedit')).row)
        [void]$st.Children.Add((New-Row 'Invert look up and down' '' (New-CfgSwitch 'padInvertRY' 'padedit')).row)
        [void]$st.Children.Add((New-Row 'Invert move up and down' '' (New-CfgSwitch 'padInvertLY' 'padedit')).row)
        [void]$st.Children.Add((New-Row 'Stick dead zone' 'How far a stick must move before it counts. Raise it if the camera drifts by itself.' (New-SegFrame (New-CfgSegs 'padDeadzone' @(@('0', 'OFF'), @('5', '5'), @('10', '10'), @('15', '15'), @('20', '20'), @('30', '30'))) 270)).row)
        [void]$st.Children.Add((New-Row 'Trigger dead zone' 'For triggers that do not come all the way back.' (New-SegFrame (New-CfgSegs 'padTriggerDeadzone' @(@('0', 'OFF'), @('5', '5'), @('10', '10'), @('20', '20'))) 200)).row)
        New-Group 'FEEL' $st
        [void]$st.Children.Add((New-Row 'Rumble' 'The motors in the pad.' (New-CfgSwitch 'padRumble')).row)
        $note = New-Text 'The edits are applied inside the engine, to every kind of pad. The live view shows them too.' 'Sans' 11.5 'Text3'
        $note.TextWrapping = 'Wrap'; $note.Margin = [Windows.Thickness]::new(0, 12, 0, 0)
        [void]$st.Children.Add($note)
    }
    function Show-Pads {
        $st = El 'PadList'; $st.Children.Clear()
        (El 'HwPad').Text = Get-PadSummary
        $list = @(); if ($Hw) { $list = @($Hw.padList) }
        if (-not $list.Count) {
            $t = New-Text 'No controller found. Plug one in or switch it on, then press LOOK AGAIN. Keyboard and mouse always work.' 'Sans' 12 'Text2'
            $t.TextWrapping = 'Wrap'
            [void]$st.Children.Add($t)
            return
        }
        $hasXbox = [bool]($list | Where-Object { $_.kind -eq 'xbox' })
        foreach ($one in $list) {
            $how = ''
            $brush = 'Good'
            if ($one.kind -eq 'xbox') { $how = 'Works as it is.' }
            elseif ($hasXbox -and $Hw.ds4) { $how = 'Through DS4Windows: the game sees it as the Xbox type pad.' }
            elseif ($hasXbox) { $how = 'Seen. The Xbox type pad is the one the game uses.' }
            elseif ($Cfg.padBuiltin -and (Test-Cap 'pads')) { $how = 'Built-in support reads it. No extra app needed.' }
            elseif ($Cfg.padBuiltin) { $how = 'Built-in support is on, but this engine does not have it yet (Setup, Engine).'; $brush = 'Warn' }
            else { $how = 'Needs built-in support switched on, or DS4Windows or Steam Input.'; $brush = 'Warn' }
            $row = New-Object Windows.Controls.DockPanel
            $row.Margin = [Windows.Thickness]::new(0, 5, 0, 5)
            $dot = New-Object Windows.Shapes.Ellipse
            $dot.Width = 8; $dot.Height = 8; $dot.Fill = Res $brush; $dot.VerticalAlignment = 'Top'; $dot.Margin = [Windows.Thickness]::new(1, 6, 11, 0)
            [Windows.Controls.DockPanel]::SetDock($dot, 'Left')
            [void]$row.Children.Add($dot)
            $sp = New-Object Windows.Controls.StackPanel
            $a = New-Text ([string]$one.name) 'Sans' 13 'Text1'; $a.FontWeight = [Windows.FontWeights]::SemiBold
            $b = New-Text $how 'Sans' 11.5 'Text3'; $b.TextWrapping = 'Wrap'; $b.Margin = [Windows.Thickness]::new(0, 2, 0, 0)
            [void]$sp.Children.Add($a); [void]$sp.Children.Add($b)
            [void]$row.Children.Add($sp)
            [void]$st.Children.Add($row)
        }
    }
    # The pad as the game will get it: dead zones, then swaps, then inversions (the engine's own order).
    function Update-PadLive {
        $raw = $null
        try { $raw = [VicPad]::Read() } catch { $raw = $null }
        if (-not $raw) {
            if ($script:PadLast -ne 'none') {
                $script:PadLast = 'none'
                (El 'PadLiveState').Text = 'NO XBOX TYPE PAD'
                (El 'PadLiveText').Text = 'The live view reads Xbox type pads, and PlayStation pads through DS4Windows. Other pads are read inside the game by built-in support.'
                foreach ($n in @('PadA', 'PadB', 'PadX', 'PadY', 'PadLB', 'PadRB', 'PadUp', 'PadDown', 'PadLeft', 'PadRight', 'PadView', 'PadMenu', 'PadLS', 'PadRS')) { (El $n).Fill = Res 'Bg3' }
                (El 'PadLT').Width = 0; (El 'PadRT').Width = 0
                (El 'PadLS').RenderTransform.X = 0; (El 'PadLS').RenderTransform.Y = 0; (El 'PadRS').RenderTransform.X = 0; (El 'PadRS').RenderTransform.Y = 0
            }
            return
        }
        $key = ($raw -join ',')
        if ($key -eq $script:PadLast) { return }
        $script:PadLast = $key
        $bt = [int]$raw[0]
        $lt = $raw[1] / 255.0; $rt = $raw[2] / 255.0
        $lx = [math]::Max(-1.0, $raw[3] / 32767.0); $ly = [math]::Max(-1.0, $raw[4] / 32767.0)
        $rx = [math]::Max(-1.0, $raw[5] / 32767.0); $ry = [math]::Max(-1.0, $raw[6] / 32767.0)
        $dz = [double]$Cfg.padDeadzone / 100.0
        if ($dz -gt 0) {
            $m = [math]::Sqrt($lx * $lx + $ly * $ly)
            if ($m -le $dz) { $lx = 0.0; $ly = 0.0 } else { $k = [math]::Min(1.0, ($m - $dz) / (1 - $dz)) / $m; $lx *= $k; $ly *= $k }
            $m = [math]::Sqrt($rx * $rx + $ry * $ry)
            if ($m -le $dz) { $rx = 0.0; $ry = 0.0 } else { $k = [math]::Min(1.0, ($m - $dz) / (1 - $dz)) / $m; $rx *= $k; $ry *= $k }
        }
        $tz = [double]$Cfg.padTriggerDeadzone / 100.0
        if ($tz -gt 0) { $lt = [math]::Max(0.0, ($lt - $tz) / (1 - $tz)); $rt = [math]::Max(0.0, ($rt - $tz) / (1 - $tz)) }
        $a = [bool]($bt -band 0x1000); $b = [bool]($bt -band 0x2000); $x = [bool]($bt -band 0x4000); $y = [bool]($bt -band 0x8000)
        $lb = [bool]($bt -band 0x0100); $rb = [bool]($bt -band 0x0200); $l3 = [bool]($bt -band 0x0040); $r3 = [bool]($bt -band 0x0080)
        if ($Cfg.padSwapAB) { $t = $a; $a = $b; $b = $t }
        if ($Cfg.padSwapXY) { $t = $x; $x = $y; $y = $t }
        if ($Cfg.padSwapSticks) { $t = $lx; $lx = $rx; $rx = $t; $t = $ly; $ly = $ry; $ry = $t; $t = $l3; $l3 = $r3; $r3 = $t }
        if ($Cfg.padSwapShoulders) {
            $nlb = ($lt -gt 0.5); $nrb = ($rt -gt 0.5)
            $lt = if ($lb) { 1.0 } else { 0.0 }; $rt = if ($rb) { 1.0 } else { 0.0 }
            $lb = $nlb; $rb = $nrb
        }
        if ($Cfg.padInvertLY) { $ly = -$ly }
        if ($Cfg.padInvertRY) { $ry = -$ry }
        $on = $script:PadBrushOn; $off = Res 'Bg3'
        (El 'PadA').Fill = if ($a) { $on } else { $off }; (El 'PadB').Fill = if ($b) { $on } else { $off }
        (El 'PadX').Fill = if ($x) { $on } else { $off }; (El 'PadY').Fill = if ($y) { $on } else { $off }
        (El 'PadLB').Fill = if ($lb) { $on } else { $off }; (El 'PadRB').Fill = if ($rb) { $on } else { $off }
        (El 'PadUp').Fill = if ($bt -band 0x0001) { $on } else { $off }; (El 'PadDown').Fill = if ($bt -band 0x0002) { $on } else { $off }
        (El 'PadLeft').Fill = if ($bt -band 0x0004) { $on } else { $off }; (El 'PadRight').Fill = if ($bt -band 0x0008) { $on } else { $off }
        (El 'PadMenu').Fill = if ($bt -band 0x0010) { $on } else { $off }; (El 'PadView').Fill = if ($bt -band 0x0020) { $on } else { $off }
        (El 'PadLS').Fill = if ($l3) { $on } else { $off }; (El 'PadRS').Fill = if ($r3) { $on } else { $off }
        (El 'PadLT').Width = 72 * $lt; (El 'PadRT').Width = 72 * $rt
        (El 'PadLS').RenderTransform.X = 14 * $lx; (El 'PadLS').RenderTransform.Y = -14 * $ly
        (El 'PadRS').RenderTransform.X = 14 * $rx; (El 'PadRS').RenderTransform.Y = -14 * $ry
        (El 'PadLiveState').Text = 'PAD {0} LIVE' -f ([int]$raw[7] + 1)
        (El 'PadLiveText').Text = 'Press buttons and move the sticks: this is what the game will get, with your edits.'
    }
    $PadTimer = New-Object Windows.Threading.DispatcherTimer
    $PadTimer.Interval = [TimeSpan]::FromMilliseconds(33)
    $PadTimer.Add_Tick({ try { Update-PadLive } catch { } })

    # ---- memory: the apps holding the most of it, and which of them PLAY closes
    $SystemNames = @('system', 'idle', 'registry', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass', 'svchost', 'fontdrvhost', 'dwm', 'explorer',
        'sihost', 'ctfmon', 'conhost', 'dllhost', 'taskhostw', 'runtimebroker',
        'searchindexer', 'useroobebroker', 'smartscreen', 'securityhealthsystray',
        'securityhealthservice', 'msmpeng', 'nissrv', 'audiodg', 'backgroundtaskhost', 'memory compression', 'vmmem', 'vmmemwsl',
        'spoolsv', 'wudfhost', 'dashost', 'wmiprvse', 'unsecapp', 'powershell', 'pwsh', 'cmd', 'windowsterminal', 'openconsole', 'taskmgr', 'nvcontainer',
        'nvdisplay.container', 'amdrsserv', 'radeonsoftware', 'igfxem', 'rtkauduservice64', 'ds4windows', 'amriato')
    $FriendlyNames = @{ chrome = 'Google Chrome'; msedge = 'Microsoft Edge'; firefox = 'Firefox'; opera = 'Opera'; brave = 'Brave'; discord = 'Discord'
        spotify = 'Spotify'; steam = 'Steam'; steamwebhelper = 'Steam (store and friends)'; epicgameslauncher = 'Epic Games Launcher'; claude = 'Claude'
        code = 'Visual Studio Code'; telegram = 'Telegram'; whatsapp = 'WhatsApp'; 'ms-teams' = 'Microsoft Teams'; teams = 'Microsoft Teams'; slack = 'Slack'
        obs64 = 'OBS Studio'; eadesktop = 'EA app'; msedgewebview2 = 'Edge WebView (inside other apps)'; parsecd = 'Parsec'; msiafterburner = 'MSI Afterburner'
        rtss = 'RivaTuner'; xboxpcapp = 'Xbox app'; gamebar = 'Xbox Game Bar'; notion = 'Notion'; anydesk = 'AnyDesk'; onedrive = 'OneDrive' }
    # Parts of Windows that start again by themselves when they are wanted: safe to close for a game.
    $WindowsParts = @{ searchhost = 'Windows Search'; searchapp = 'Windows Search'; widgets = 'Windows Widgets'; widgetservice = 'Windows Widgets (service)'
        phoneexperiencehost = 'Phone Link'; startmenuexperiencehost = 'Start menu'; shellexperiencehost = 'Windows notifications and flyouts'
        textinputhost = 'Touch keyboard and emoji panel'; systemsettings = 'Settings app'; applicationframehost = 'Windows app frames'
        lockapp = 'Lock screen'; crossdeviceresume = 'Cross device resume' }
    function Get-MemoryApps {
        $mine = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
        $groups = @{}
        foreach ($one in [System.Diagnostics.Process]::GetProcesses()) {
            try {
                if ($one.SessionId -ne $mine) { continue }
                $n = [string]$one.ProcessName
                if (($SystemNames -contains $n.ToLower()) -or ($n -like 'victory*')) { continue }
                if (-not $groups.ContainsKey($n)) { $groups[$n] = @{ name = $n; bytes = [double]0; procs = 0 } }
                $groups[$n].bytes += [double]$one.WorkingSet64; $groups[$n].procs++
            } catch { }
        }
        # big things, and small background apps that are known to be safe to close
        $small = @('nearby_share', 'anydesk', 'widgetservice', 'widgetboard', 'microsoftstartfeedprovider', 'spotifylauncher', 'spotify', 'appactions',
                   'xboxpcappft', 'tabtip', 'onedrive', 'phoneexperiencehost', 'ms-teams', 'teams', 'steamwebhelper', 'epicwebhelper', 'crossdeviceservice', 'copilot')
        return @($groups.Values | Where-Object { $_.bytes -ge 100MB -or ($_.bytes -ge 8MB -and ($small -contains ([string]$_.name).ToLower())) } | Sort-Object { $_.bytes } -Descending | Select-Object -First 30)
    }
    # Everything holding memory, for finding what can go: written beside the launcher as memory-report.txt.
    $MemReportDone = $false
    function Write-MemoryReport {
        if ($script:MemReportDone) { return }
        $script:MemReportDone = $true
        try {
            $out = New-Object System.Collections.Generic.List[string]
            $o = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
            $out.Add(('{0:yyyy-MM-dd HH:mm:ss}  total {1:N1} GB, free {2:N1} GB, commit {3:N1} of {4:N1} GB' -f (Get-Date), ($o.TotalVisibleMemorySize / 1MB), ($o.FreePhysicalMemory / 1MB), (($o.TotalVirtualMemorySize - $o.FreeVirtualMemory) / 1MB), ($o.TotalVirtualMemorySize / 1MB)))
            try {
                $m = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory -ErrorAction Stop
                $out.Add(('nonpaged pool {0:N0} MB, paged pool {1:N0} MB, system cache {2:N0} MB, modified {3:N0} MB, standby {4:N0} MB' -f ($m.PoolNonpagedBytes / 1MB), ($m.PoolPagedBytes / 1MB), ($m.CacheBytes / 1MB), ($m.ModifiedPageListBytes / 1MB), (($m.StandbyCacheCoreBytes + $m.StandbyCacheNormalPriorityBytes + $m.StandbyCacheReserveBytes) / 1MB)))
            } catch { }
            $out.Add(''); $out.Add('    MB  private  count  name')
            $groups = @{}
            foreach ($one in [System.Diagnostics.Process]::GetProcesses()) {
                try {
                    $n = [string]$one.ProcessName
                    if (-not $groups.ContainsKey($n)) { $groups[$n] = @{ name = $n; ws = [double]0; pv = [double]0; n = 0 } }
                    $groups[$n].ws += [double]$one.WorkingSet64; $groups[$n].pv += [double]$one.PrivateMemorySize64; $groups[$n].n++
                } catch { }
            }
            $sum = 0.0
            foreach ($g in ($groups.Values | Sort-Object { $_.ws } -Descending)) { $sum += $g.ws; $out.Add(('{0,6:N0} {1,8:N0} {2,6}  {3}' -f ($g.ws / 1MB), ($g.pv / 1MB), $g.n, $g.name)) }
            $out.Add(('{0,6:N0} MB in all processes together' -f ($sum / 1MB)))
            $out.Add(''); $out.Add('services running (process id, name, shown name, private MB of its process):')
            $priv = @{}
            foreach ($one in [System.Diagnostics.Process]::GetProcesses()) { try { $priv[[int]$one.Id] = [double]$one.PrivateMemorySize64 } catch { } }
            foreach ($sv in (Get-CimInstance Win32_Service -Filter "State='Running'" -ErrorAction Stop | Sort-Object ProcessId)) {
                $mb = if ($priv.ContainsKey([int]$sv.ProcessId)) { $priv[[int]$sv.ProcessId] / 1MB } else { 0 }
                $out.Add(('{0,6} {1,5:N0} MB  {2}  ({3})' -f $sv.ProcessId, $mb, $sv.Name, $sv.DisplayName))
            }
            [System.IO.File]::WriteAllLines((Join-Path $Here 'memory-report.txt'), $out, $Utf8)
        } catch { Trace ('no memory report: ' + $_.Exception.Message) }
    }
    function Refresh-Memory {
        Write-MemoryReport
        $st = El 'MemStack'; $st.Children.Clear()
        [void]$st.Children.Add((New-Row 'RAM saver' 'For PCs with 16 GB. The engine keeps smaller reserves of its own and lets go of them sooner, so more memory stays free for the game while you move through the world. Standing still it costs about one frame a second. Needs the NEWEST engine. Works from the next start.' (New-CfgSwitch 'ramSaver')).row)
        $free = 0.0; $total = 0.0
        try { $o = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop; $free = [double]$o.FreePhysicalMemory / 1MB; $total = [double]$o.TotalVisibleMemorySize / 1MB } catch { }
        (El 'MemFree').Text = '{0:0.0}' -f $free
        (El 'MemOf').Text = 'GB FREE OF {0:0}' -f $total
        $level = if ($free -ge 12) { @('GOOD', 'Good') } elseif ($free -ge 9) { @('TIGHT', 'Warn') } else { @('LOW', 'Bad') }
        (El 'MemPillText').Text = $level[0]; (El 'MemPillText').Foreground = Res $level[1]
        if ($total -gt 0) { (El 'MemBarFill').Width = [math]::Max(0.0, [math]::Min(520.0, 520.0 * ($total - $free) / $total)) }
        $hint = New-Text 'The game wants about 11 GB for itself. This is everything big that can be closed right now, and the small background apps that are safe to close. Switch on the ones to close when you press PLAY. Unsaved work in them is lost.' 'Sans' 12 'Text2'
        $hint.TextWrapping = 'Wrap'; $hint.Margin = [Windows.Thickness]::new(0, 0, 0, 4)
        [void]$st.Children.Add($hint)
        $chosen = @(([string]$Cfg.closeApps -split ',') | Where-Object { $_ })
        $listed = 0.0
        $exBytes = [double]0
        foreach ($one in @(Get-Process -Name explorer -ErrorAction SilentlyContinue)) { try { $exBytes += [double]$one.WorkingSet64 } catch { } }
        $exSw = New-Switch ([bool]$Cfg.closeExplorer)
        $exSw.Add_Click({ param($who, $e)
            $Cfg.closeExplorer = [bool]$who.IsChecked
            Set-Status $(if ($Cfg.closeExplorer) { 'PLAY will close Windows Explorer and bring it back when the game ends.' } else { 'Windows Explorer stays open.' })
        })
        $exDesc = $(if ($exBytes -gt 0) { '{0:0} MB now' -f ($exBytes / 1MB) } else { 'not running now' }) + '  /  the desktop and taskbar. It comes back when the game ends. If it ever does not: Ctrl+Shift+Esc, Run new task, explorer'
        [void]$st.Children.Add((New-Row 'Windows Explorer' $exDesc $exSw).row)
        foreach ($a in (Get-MemoryApps)) {
            $gb = $a.bytes / 1GB
            $listed += $gb
            $lv = if ($gb -ge 1) { @('HIGH', 'Bad') } elseif ($gb -ge 0.3) { @('MEDIUM', 'Warn') } else { @('LOW', 'Text2') }
            $panel = New-Object Windows.Controls.StackPanel; $panel.Orientation = 'Horizontal'
            $pill = New-Object Windows.Controls.Border
            $pill.CornerRadius = [Windows.CornerRadius]::new(6); $pill.Padding = [Windows.Thickness]::new(8, 3, 8, 3); $pill.Background = Res 'Bg3'
            $pill.Margin = [Windows.Thickness]::new(0, 0, 16, 0); $pill.VerticalAlignment = 'Center'; $pill.Width = 72
            $pt = New-Text $lv[0] 'Mono' 10.5 $lv[1]; $pt.HorizontalAlignment = 'Center'
            $pill.Child = $pt
            [void]$panel.Children.Add($pill)
            $sw = New-Switch ($chosen -contains $a.name); $sw.Tag = [string]$a.name
            $sw.Add_Click({ param($who, $e)
                $set = @(([string]$Cfg.closeApps -split ',') | Where-Object { $_ -and ($_ -ne [string]$who.Tag) })
                if ($who.IsChecked) { $set += [string]$who.Tag }
                $Cfg.closeApps = ($set -join ',')
                Set-Status $(if ($set.Count) { 'PLAY will close {0} of these first.' -f $set.Count } else { 'PLAY will close nothing.' })
            })
            [void]$panel.Children.Add($sw)
            $size = if ($gb -ge 1) { '{0:0.0} GB' -f $gb } else { '{0:0} MB' -f ($a.bytes / 1MB) }
            $desc = $size + $(if ($a.procs -gt 1) { '  in {0} processes' -f $a.procs } else { '' })
            $key = ([string]$a.name).ToLower()
            $name = if ($FriendlyNames.ContainsKey($key)) { $FriendlyNames[$key] } elseif ($WindowsParts.ContainsKey($key)) { $WindowsParts[$key] } else { [string]$a.name }
            if ($WindowsParts.ContainsKey($key)) { $desc += '  /  part of Windows, it comes back by itself' }
            [void]$st.Children.Add((New-Row $name $desc $panel).row)
        }
        $rest = [math]::Max(0.0, $total - $free - $listed)
        $foot = New-Text ('Everything else, {0:0.0} GB: Windows itself, drivers and small apps. That part stays.' -f $rest) 'Sans' 11.5 'Text3'
        $foot.TextWrapping = 'Wrap'; $foot.Margin = [Windows.Thickness]::new(0, 12, 0, 0)
        [void]$st.Children.Add($foot)
    }
    # Windows Explorer (desktop and taskbar) can be closed while the game runs. A note beside the launcher says we did it,
    # so it is brought back when the game ends, when a start is cancelled, and at the launcher's next start.
    $ExplorerNote = Join-Path $Here 'explorer-closed.txt'
    function Close-Explorer {
        if (-not $Cfg.closeExplorer) { return }
        if (-not @(Get-Process -Name explorer -ErrorAction SilentlyContinue).Count) { return }
        try { Write-Text $ExplorerNote ((Get-Date).ToString('s') + "`r`n") } catch { }
        try {
            $kill = New-Object System.Diagnostics.ProcessStartInfo
            $kill.FileName = Join-Path $env:SystemRoot 'System32\taskkill.exe'
            $kill.Arguments = '/F /IM explorer.exe'
            $kill.UseShellExecute = $false; $kill.CreateNoWindow = $true
            [void][System.Diagnostics.Process]::Start($kill).WaitForExit(5000)
        } catch { }
    }
    function Restore-Explorer {
        if (-not (Test-Path -LiteralPath $ExplorerNote)) { return }
        try {
            if (-not @(Get-Process -Name explorer -ErrorAction SilentlyContinue).Count) {
                Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe')
            }
            Remove-Item -LiteralPath $ExplorerNote -Force -ErrorAction SilentlyContinue
        } catch { }
    }
    # Asked nicely first (a window may want to save), then ended.
    function Close-ChosenApps {
        $names = @(([string]$Cfg.closeApps -split ',') | Where-Object { $_ })
        if (-not $names.Count) { return 0 }
        $mine = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
        $procs = @([System.Diagnostics.Process]::GetProcesses() | Where-Object {
            ($names -contains $_.ProcessName) -and ($_.SessionId -eq $mine) -and ($SystemNames -notcontains $_.ProcessName.ToLower()) })
        foreach ($one in $procs) { try { if ($one.MainWindowHandle -ne [IntPtr]::Zero) { [void]$one.CloseMainWindow() } } catch { } }
        if ($procs.Count) { Start-Sleep -Milliseconds 2500 }
        $n = 0
        foreach ($one in $procs) { try { $one.Refresh(); if (-not $one.HasExited) { $one.Kill() }; $n++ } catch { } }
        return $n
    }

    # ------------------------------------------------------------------ writing it all out
    function Save-Settings {
        $o = [ordered]@{}
        foreach ($k in $Cfg.Keys) { $o[$k] = $Cfg[$k] }
        $o['overrides'] = $Overrides
        Write-Text $SettingsFile ($o | ConvertTo-Json -Depth 4)
    }
    function Set-FileState([string]$on, [string]$off, [bool]$want) {
        if ($want -and -not (Test-Path -LiteralPath $on) -and (Test-Path -LiteralPath $off)) { Move-Item -LiteralPath $off -Destination $on }
        if (-not $want -and (Test-Path -LiteralPath $on)) {
            if (Test-Path -LiteralPath $off) { Remove-Item -LiteralPath $off -Force }
            Move-Item -LiteralPath $on -Destination $off
        }
    }
    # What Play-FrameGen.cmd reads right before it starts the engine.
    function Get-SettingsLines {
        $notes = @()
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $lines = @('@rem Written by the AMRIATO launcher (launcher\Launcher.ps1). Change things there, not here.')
        $lines += 'set "VICTORY_MESH_GROUPS={0}"' -f $Cfg.meshGroups
        $lines += 'set "VICTORY_DISPLAY_MODE={0}"' -f $Cfg.display
        $lines += 'set "VICTORY_DISPLAY={0}"' -f $(if (@('maximized', 'fullscreen', 'borderless') -contains [string]$Cfg.window) { [string]$Cfg.window } else { '' })
        # OFF in the launcher still puts frame generation in the run (switched off), so F5 can turn it on in the game
        $lines += 'set "VICTORY_OWN_FRAMEGEN={0}"' -f $(if ([string]$Cfg.frameGen -eq '0' -and (Test-Cap 'f5pages')) { 'off' } else { [string]$Cfg.frameGen })
        $lines += 'set "VICTORY_FG_MODE={0}"' -f $(if ([string]$Cfg.fgEngine -eq 'amd') { 'amd' } else { '' })
        $lines += 'set "VICTORY_SHARPEN={0}"' -f $(if ($Cfg.sharpen) { '1' } else { '0' })
        $lines += 'set "VICTORY_HUD={0}"' -f $(if ($Cfg.hud) { '1' } else { '0' })
        $lines += 'set "VICTORY_SHADOW_MAPS={0}"' -f $(if ($Cfg.shadows) { '1' } else { '0' })
        $amb = 1.0
        if (-not [double]::TryParse(([string]$Cfg.ambient), [System.Globalization.NumberStyles]::Float, $inv, [ref]$amb)) { $amb = 1.0 }
        $amb = [math]::Max(0.0, [math]::Min(4.0, $amb))
        $lines += 'set "VICTORY_AMBIENT={0}"' -f $amb.ToString($inv)
        $lines += 'set "VICTORY_TEXTURE_MAX_DIM={0}"' -f ([int]$Cfg.textureMax)
        $lines += 'set "VICTORY_TEXSPK_PASS_MS={0}"' -f ([int]$Cfg.texPass)
        $lines += 'set "VICTORY_SETTINGS_SET={0}"' -f (Get-Pokes)
        # the picture and the world's reach (the newer engine reads these; the older one passes them by)
        $lines += 'set "VICTORY_TAA_HISTORY={0}"' -f $(if ($Cfg.upscaler -eq 'clean') { '0' } elseif ($Cfg.upscaler -eq 'soft') { 'frame' } else { '' })
        # whole passes left out (compute passes by name: every engine; draws by name: the newer one)
        $names = @(); if (-not $Cfg.fxGlow) { $names += 'CS_RayMiss'; $names += 'CS_GatherRaymarchedLocalLights' }; if (-not $Cfg.fxHair) { $names += 'smh_' }
        $lines += 'set "VICTORY_LEAVE_OUT_NAMES={0}"' -f ($names -join ',')
        $draws = @(); if (-not $Cfg.fxMirrors) { $draws += 'MirrorReflection' }; if (-not $Cfg.fxTrails) { $draws += 'TrailmapDeform' }
        if (-not $Cfg.fxParticles) { $draws += 'ptfx_' }; if (-not $Cfg.fxDecals) { $draws += 'Decal_Hybrid_Gpu' }; if (-not $Cfg.fxScreen) { $draws += 'draw_screen_space' }
        $lines += 'set "VICTORY_LEAVE_OUT_DRAWS={0}"' -f ($draws -join ',')
        $on = if ($Cfg.diag) { '1' } else { '' }
        $lines += 'set "VICTORY_DRAW_CENSUS={0}"' -f $on
        $lines += 'set "VICTORY_DRAW_PROBE={0}"' -f $on
        $lines += 'set "VICTORY_TAA_DUMP={0}"' -f $on
        $lines += 'set "VICTORY_SUBMIT_CORE={0}"' -f $(if ($Cfg.submitCore) { '1' } else { '' })
        $lines += 'set "VICTORY_SUBMIT_FIRST={0}"' -f $(if ($Cfg.spFirst) { '1' } else { '' })
        $lines += 'set "VICTORY_WIDE_MORE={0}"' -f $(if ($Cfg.spWide) { '1' } else { '' })
        $lines += 'set "VICTORY_JOIN_WIDE={0}"' -f $(if ($Cfg.spJoin) { '1' } else { '' })
        $lines += 'set "VICTORY_BIND_SAME={0}"' -f $(if ($Cfg.spBind) { '1' } else { '' })
        $lines += 'set "VICTORY_LIBRARY_PLACED_SAMPLERS={0}"' -f $(if ($Cfg.keepPrograms) { '1' } else { '' })
        $lines += 'set "VICTORY_BATCH_TO_READBACK={0}"' -f $(if (@('1', '2') -contains [string]$Cfg.spBatch) { [string]$Cfg.spBatch } else { '' })
        $lines += 'set "VICTORY_LAND_LATE={0}"' -f $(if ($Cfg.spLand) { '1' } else { '' })
        $lines += 'set "VICTORY_SMALL_HOST={0}"' -f $(if ($Cfg.ramSaver) { '1' } else { '0' })
        $lines += 'set "VICTORY_SUBMIT_STAGES={0}"' -f $(if ($Cfg.spStages) { '1' } else { '' })
        $lines += 'set "VICTORY_DRAW_DISTANCE={0}"' -f $(if ([string]$Cfg.distance -eq '0') { '' } else { [string]$Cfg.distance })
        # the controller
        $lines += 'set "VICTORY_OTHER_PADS={0}"' -f $(if ($Cfg.padBuiltin) { '1' } else { '0' })
        $swap = @(); if ($Cfg.padSwapAB) { $swap += 'ab' }; if ($Cfg.padSwapXY) { $swap += 'xy' }; if ($Cfg.padSwapSticks) { $swap += 'sticks' }; if ($Cfg.padSwapShoulders) { $swap += 'shoulders' }
        $lines += 'set "VICTORY_PAD_SWAP={0}"' -f ($swap -join ',')
        $flip = @(); if ($Cfg.padInvertLY) { $flip += 'ly' }; if ($Cfg.padInvertRY) { $flip += 'ry' }
        $lines += 'set "VICTORY_PAD_INVERT={0}"' -f ($flip -join ',')
        $lines += 'set "VICTORY_PAD_DEADZONE={0}"' -f $(if ([int]$Cfg.padDeadzone -gt 0) { ([int]$Cfg.padDeadzone / 100.0).ToString($inv) } else { '' })
        $lines += 'set "VICTORY_PAD_TRIGGER_DEADZONE={0}"' -f $(if ([int]$Cfg.padTriggerDeadzone -gt 0) { ([int]$Cfg.padTriggerDeadzone / 100.0).ToString($inv) } else { '' })
        $lines += 'set "VICTORY_PAD_RUMBLE={0}"' -f $(if ($Cfg.padRumble) { '' } else { '0' })
        # what the mode itself asks of the engine
        $envProp = (Get-Preset).PSObject.Properties['env']
        if ($envProp -and $envProp.Value) {
            foreach ($l in @($envProp.Value)) { if ([string]$l -match '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$') { $lines += 'set "{0}={1}"' -f $Matches[1], ($Matches[2] -replace '"', '') } }
        }
        if ($Cfg.build) {
            $exe = Join-Path $Root $Cfg.build
            if ((Test-Path -LiteralPath $exe) -and ($Cfg.build -match '^[\w .\-]+\.exe$')) { $lines += 'set "runner=%~dp0{0}"' -f $Cfg.build }
            else { $notes += ('engine "{0}" not found: the proven one is used' -f $Cfg.build) }
        }
        foreach ($l in ([string]$Cfg.extraEnv -split "`r?`n")) {
            $l = $l.Trim()
            if ($l -match '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$') { $lines += 'set "{0}={1}"' -f $Matches[1], ($Matches[2] -replace '"', '') }
        }
        return @{ lines = $lines; notes = $notes }
    }
    function Apply-Settings {
        $notes = @()
        if (Test-GameRunning) { throw 'The game is running. Close it first.' }
        Save-Settings
        $inv = [System.Globalization.CultureInfo]::InvariantCulture

        # the render size and the upscaler live in the game's exe
        $state = Get-ExeState
        if ($state) {
            if ($Cfg.upscaler -eq 'fsr4') {
                if ($state.native) {
                    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'Upscaler-Patch.ps1') -Mode Stock -GameDir $GameDir 2>&1
                    if ($LASTEXITCODE -ne 0) { throw ('Upscaler: ' + (($out | Out-String).Trim())) }
                    $notes += 'FSR 4 back on'
                }
            } elseif ((-not $state.native) -or (-not (Test-Same $state.scale $Cfg.scale))) {
                $out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'Upscaler-Patch.ps1') -Mode NoAI -Scale ([double]$Cfg.scale).ToString($inv) -GameDir $GameDir 2>&1
                if ($LASTEXITCODE -ne 0) { throw ('Render size: ' + (($out | Out-String).Trim())) }
                $notes += 'render size set (the next start takes about a minute longer)'
            }
        } elseif ($GameDir) { $notes += 'another version of the game: render size left alone' }
        else { $notes += 'no game folder yet' }

        # (my-settings.xml, the game's own settings file, is the user's: left as it is)
        Write-Text (Join-Path $Root 'perf-mode.txt') $(if ($Cfg.upscaler -eq 'fsr4') { "NORMAL`r`n" } else { "FAST`r`n" })

        # the mesh shader patch and its shadow switch
        $wantPatch = if ($Cfg.meshEmu -eq 'auto') { -not ($Hw -and $Hw.mesh) } else { $Cfg.meshEmu -eq 'on' }
        Set-FileState (Join-Path $Root 'd3d12.dll') (Join-Path $Root 'd3d12.dll.off') $wantPatch
        $meshemu = Join-Path $Root 'meshemu'
        if (Test-Path -LiteralPath $meshemu) {
            Set-FileState (Join-Path $meshemu 'skip-shadows.txt') (Join-Path $meshemu 'skip-shadows.txt.off') (-not $Cfg.shadows)
            if (-not $Cfg.shadows -and -not (Test-Path -LiteralPath (Join-Path $meshemu 'skip-shadows.txt'))) { Write-Text (Join-Path $meshemu 'skip-shadows.txt') "1`r`n" }
            if ($Cfg.upscaler -ne 'fsr4') { Set-FileState (Join-Path $meshemu 'skip-nn.txt.off') (Join-Path $meshemu 'skip-nn.txt') $true }
        }

        $made = Get-SettingsLines
        $notes += $made.notes
        [System.IO.File]::WriteAllText((Join-Path $Root 'launcher-settings.cmd'), (($made.lines -join "`r`n") + "`r`n"), [System.Text.Encoding]::ASCII)
        return $notes
    }

    function New-DesktopShortcut {
        $target = Join-Path $Root 'AMRIATO.exe'
        if (-not (Test-Path -LiteralPath $target)) { $target = Join-Path $Root 'AMRIATO Launcher.cmd' }
        $shell = New-Object -ComObject WScript.Shell
        $link = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'AMRIATO.lnk'))
        $link.TargetPath = $target
        $link.WorkingDirectory = $Root
        $link.Description = 'AMRIATO launcher'
        $icon = Join-Path $Assets 'amriato.ico'
        if (Test-Path -LiteralPath $icon) { $link.IconLocation = $icon + ',0' }
        $link.Save()
    }

    # ------------------------------------------------------------------ setup page
    $EngineButtons = @()
    function Build-Setup {
        $list = @()
        foreach ($one in $Engines) {
            $b = New-Seg ([string]$one.name) 'engine' ([string]$one.file) ([string]$one.note)
            $b.Add_Checked({ param($who, $e)
                if ($script:Loading) { return }
                $Cfg.build = [string]$who.Tag
                Sync-Engine; Update-Hints; Show-Pads
                $miss = Get-MissingCaps
                $words = @{ distance = 'render distance'; clean = 'upscaler off'; padedit = 'controller edits'; draws = 'mirrors and footprints off'; pads = 'built-in controller support' }
                if ($miss.Count) { Set-Status ('Engine chosen. It passes by: ' + (($miss | ForEach-Object { $words[$_] }) -join ', ') + '.') 'Warn' }
                else { Set-Status 'Engine chosen. It is used from the next PLAY.' }
            })
            [void](El 'EngineSeg').Children.Add($b)
            $list += $b
        }
        $script:EngineButtons = $list
        (El 'EngineBox').Visibility = if ($Engines.Count -gt 1) { 'Visible' } else { 'Collapsed' }
    }
    function Get-ShaderState {
        # the same stamp Play-FrameGen.cmd compares before it translates the shaders
        try {
            $idFile = Join-Path $Root 'victory-foxhound-fg.translator.txt'
            $stampFile = Join-Path $Root 'shaders-prepared.txt'
            if (-not (Test-Path -LiteralPath $idFile)) { return 'unknown' }
            if (-not (Test-Path -LiteralPath $stampFile)) { return 'needed' }
            $want = ([string](Get-Content -LiteralPath $idFile -TotalCount 1)).Trim() + ' g l n1'
            $have = ([string](Get-Content -LiteralPath $stampFile -TotalCount 1)).Trim()
            if ($want -eq $have) { return 'ready' }
            return 'needed'
        } catch { return 'unknown' }
    }
    function Get-PipelineState {
        $best = $null
        foreach ($n in @('foxhound-warm.log', 'foxhound-warm-all.log')) {
            $file = Join-Path $Root $n
            if (-not (Test-Path -LiteralPath $file)) { continue }
            $text = Read-Tail $file 200000
            $m = [regex]::Match($text, '(\d+) pipelines known, (\d+) made before[^;]*; (\d+) to make')
            if (-not $m.Success) { continue }
            $known = [int]$m.Groups[1].Value; $before = [int]$m.Groups[2].Value; $todo = [int]$m.Groups[3].Value
            $done = 0
            $all = [regex]::Matches($text, '(?m)^(\d+) of (\d+), ')
            if ($all.Count) { $done = [int]$all[$all.Count - 1].Groups[1].Value }
            $fin = [regex]::Match($text, '(?m)^(\d+) made in ')
            if ($fin.Success) { $done = [int]$fin.Groups[1].Value }
            $one = @{ known = $known; built = [math]::Min($known, $before + $done); when = (Get-Item -LiteralPath $file).LastWriteTime }
            if (-not $best -or $one.when -gt $best.when) { $best = $one }
        }
        return $best
    }
    function Update-Setup {
        if ($GameDir) {
            (El 'SetGameDot').Fill = Res 'Good'
            (El 'SetGameText').Text = $GameDir + "`n" + 'Your own copy. AMRIATO changes one thing in it: the render size.'
            (El 'SetGameBtn').Content = 'CHANGE'
        } else {
            (El 'SetGameDot').Fill = Res 'Bad'
            (El 'SetGameText').Text = 'Not chosen yet. AMRIATO ships with no game files: choose the exe inside your own copy. PLAY stays locked until then.'
            (El 'SetGameBtn').Content = 'CHOOSE'
        }
        $sh = Get-ShaderState
        if ($sh -eq 'ready') { (El 'SetShaderDot').Fill = Res 'Good'; (El 'SetShaderText').Text = 'Ready for this engine. The game''s shaders are translated once per engine version, from your own files.' }
        elseif ($sh -eq 'needed') { (El 'SetShaderDot').Fill = Res 'Warn'; (El 'SetShaderText').Text = 'Not translated yet for this engine. It happens by itself before the first start, behind a loading screen, in about 10 minutes. Or do it now.' }
        else { (El 'SetShaderDot').Fill = Res 'Text3'; (El 'SetShaderText').Text = 'Checked at every start: the game''s shaders are translated once per engine version, from your own files.' }
        (El 'SetShaderBtn').IsEnabled = [bool]$GameDir
        $pl = Get-PipelineState
        if (-not $pl -or $pl.known -eq 0) {
            (El 'SetPipeDot').Fill = Res 'Text3'
            (El 'SetPipeText').Text = 'Nothing to build yet. The game writes its list of pipelines down the first time it loads. After your first session, come back: building them all ahead takes the stutter out of new places. It is a long job that can be stopped and continued at any time.'
            (El 'SetPipeBtn').IsEnabled = $false
        } else {
            $left = [math]::Max(0, $pl.known - $pl.built)
            (El 'SetPipeDot').Fill = Res $(if ($left -eq 0) { 'Good' } else { 'Warn' })
            (El 'SetPipeText').Text = ('{0:N0} of {1:N0} pipelines built for this card. Every start builds the ones your sessions used. Building them all ahead takes the stutter out of new places. It is a long job that can be stopped and continued at any time.' -f $pl.built, $pl.known)
            (El 'SetPipeBtn').IsEnabled = [bool]$GameDir
        }
        (El 'BtnPlayText').Text = if ($GameDir) { 'PLAY' } else { 'CHOOSE GAME' }
    }
    function Pick-GameDir {
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = 'Choose the game''s exe inside your own copy'
        $dlg.Filter = 'The game (game_scarlett_master.exe)|game_scarlett_master.exe|Programs (*.exe)|*.exe'
        $dlg.CheckFileExists = $true
        if ($GameDir) { $dlg.InitialDirectory = $GameDir }
        if (-not $dlg.ShowDialog($Win)) { return $false }
        $dir = Split-Path -Parent $dlg.FileName
        if (-not (Test-GameDir $dir)) {
            Set-Status ('That folder has no {0}.' -f $GameExeName) 'Bad'
            return $false
        }
        $Cfg.gameDir = $dir
        $script:GameDir = $dir
        try { Save-Settings } catch { }
        Update-Setup
        Set-Status 'Game folder set.' 'Good'
        return $true
    }

    # ------------------------------------------------------------------ overlays: first run, loading
    function Show-Overlay([string]$card) {
        (El 'Welcome').Visibility = 'Collapsed'; (El 'Loading').Visibility = 'Collapsed'
        $c = El $card
        $c.Visibility = 'Visible'
        $o = El 'Overlay'
        if ($o.Visibility -ne 'Visible') {
            $o.Visibility = 'Visible'
            Start-Anim $o ([Windows.UIElement]::OpacityProperty) 0 1 180
        }
        Start-Anim $c.RenderTransform ([Windows.Media.TranslateTransform]::YProperty) 18 0 260
    }
    function Start-Spin {
        $a = New-Object Windows.Media.Animation.DoubleAnimation(0.0, 360.0, (New-Object Windows.Duration([TimeSpan]::FromMilliseconds(1100))))
        $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
        (El 'LoadSpin').RenderTransform.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $a)
        $b = New-Object Windows.Media.Animation.DoubleAnimation(-130.0, 524.0, (New-Object Windows.Duration([TimeSpan]::FromMilliseconds(1400))))
        $b.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
        (El 'LoadRun').RenderTransform.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, $b)
    }
    function Stop-Spin {
        (El 'LoadSpin').RenderTransform.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $null)
        (El 'LoadRun').RenderTransform.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, $null)
    }
    function Hide-Overlay {
        (El 'Overlay').Visibility = 'Collapsed'
        Stop-Spin
    }
    # the bar: a share from 0 to 1, or under 0 for "working, no number yet"
    function Set-LoadBar([double]$share) {
        if ($share -lt 0) {
            (El 'LoadRun').Visibility = 'Visible'; (El 'LoadFill').Width = 0; (El 'LoadPct').Text = ''
        } else {
            (El 'LoadRun').Visibility = 'Collapsed'
            (El 'LoadFill').Width = [math]::Max(0.0, [math]::Min(524.0, 524.0 * $share))
            (El 'LoadPct').Text = '{0:0} %' -f (100 * $share)
        }
    }
    function Set-Load([string]$stage, [string]$title, [string]$detail, [double]$share, [string]$tip = '') {
        (El 'LoadStage').Text = $stage; (El 'LoadTitle').Text = $title; (El 'LoadDetail').Text = $detail; (El 'LoadTip').Text = $tip
        Set-LoadBar $share
    }

    function Update-Welcome {
        if ($GameDir) {
            (El 'WelPath').Text = $GameDir; (El 'WelDot').Fill = Res 'Good'
            (El 'WelFound').Text = 'Game found. AMRIATO changes one thing in it: the render size.'
            (El 'WelNext').IsEnabled = $true
        } else {
            (El 'WelPath').Text = 'Not chosen yet'; (El 'WelDot').Fill = Res 'Text3'
            (El 'WelFound').Text = 'Choose the game''s exe inside your own copy. You can skip this, but PLAY stays locked until it is set.'
            (El 'WelNext').IsEnabled = $false
        }
        if ($Hw) {
            (El 'WelPcTitle').Text = $Hw.gpu
            $line = @()
            if ($Hw.vramGb -gt 0) { $line += ('{0:0.#} GB of video memory' -f $Hw.vramGb) }
            if ($Hw.cpu -ne 'Not found') { $line += ('{0}, {1} threads' -f $Hw.cpu, $Hw.threads) }
            if ($Hw.ramGb -gt 0) { $line += ('{0:0} GB of RAM' -f $Hw.ramGb) }
            $mesh = if ($Hw.mesh) { 'This card has mesh shaders: the game''s geometry is drawn natively.' } else { 'This card has no mesh shaders. AMRIATO draws them its own way, which is why the game runs here at all.' }
            (El 'WelPc').Text = ($line -join '.  ') + '.  ' + $mesh
        }
        (El 'WelKeep').Visibility = if ($HadSettings) { 'Visible' } else { 'Collapsed' }
        if ($Reco) {
            $p = $Presets | Where-Object { $_.id -eq $Reco.preset } | Select-Object -First 1
            $res = ($ResChoices | Where-Object { Test-Same $_.tag $Reco.scale } | Select-Object -First 1).text
            (El 'WelRecoTitle').Text = '{0} mode at {1}' -f $p.name, $res
            (El 'WelRecoText').Text = $Reco.why + ' Everything stays adjustable afterwards.'
        }
    }
    function Show-Welcome([int]$step = 1) {
        (El 'WelStep1').Visibility = if ($step -eq 1) { 'Visible' } else { 'Collapsed' }
        (El 'WelStep2').Visibility = if ($step -eq 2) { 'Visible' } else { 'Collapsed' }
        Update-Welcome
        Show-Overlay 'Welcome'
    }

    # ------------------------------------------------------------------ running Play-FrameGen.cmd behind the loading screen
    $Run = @{ proc = $null; mode = ''; t0 = [datetime]::MinValue; shaderBase = [long]-1; seen = $false; seenAt = [datetime]::MinValue
              done = $false; skipped = $false; minimized = $false }
    $RunTimer = New-Object Windows.Threading.DispatcherTimer([Windows.Threading.DispatcherPriority]::Normal)
    $RunTimer.Interval = [TimeSpan]::FromMilliseconds(500)
    $RunTimer.Add_Tick({ try { Update-Run } catch { } })

    function Get-LastLogLine([string]$file) {
        $text = Read-Tail $file 6000
        $lines = @($text -split "`r?`n" | Where-Object { $_.Trim() })
        if (-not $lines.Count) { return '' }
        $pick = @($lines | Where-Object { $_ -match 'ERROR|panicked|error:' } | Select-Object -Last 1)
        $line = if ($pick.Count) { [string]$pick[0] } else { [string]$lines[$lines.Count - 1] }
        $line = ($line -replace '^\S+Z\s+\w+\s+', '').Trim()
        if ($line.Length -gt 220) { $line = $line.Substring(0, 220) + '...' }
        return $line
    }
    function Move-Log([string]$name) {
        $file = Join-Path $Root $name
        if (-not (Test-Path -LiteralPath $file)) { return }
        $old = Join-Path $Root ($name -replace '\.log$', '.previous.log')
        try { Move-Item -LiteralPath $file -Destination $old -Force } catch { }
    }
    function Start-Run([string]$mode) {
        if ($Run.proc -and -not $Run.proc.HasExited) { throw 'Something is still running. Wait for it or cancel it first.' }
        $cmd = Join-Path $Root 'Play-FrameGen.cmd'
        if (-not (Test-Path -LiteralPath $cmd)) { throw 'Play-FrameGen.cmd is missing in the folder.' }
        if (-not $GameDir) { throw 'Choose your game folder first (Setup).' }
        $env:VICTORY_LAUNCHER = '1'
        $env:VICTORY_LAUNCHER_FR = '000'
        $env:VICTORY_GAME_DIR = $GameDir
        if ($mode -eq 'warmall') { Move-Log 'foxhound-warm-all.log' } else { Move-Log 'foxhound-warm.log' }
        if ($mode -eq '') {
            $runLog = Join-Path $Root 'foxhound-fg-run.log'
            if (Test-Path -LiteralPath $runLog) { try { Move-Item -LiteralPath $runLog -Destination (Join-Path $Root 'foxhound-fg-previous-run.log') -Force } catch { } }
        }
        $Run.shaderBase = Get-FileLength (Join-Path $Root 'foxhound-shaders.log')
        $Run.mode = $mode; $Run.t0 = Get-Date; $Run.seen = $false; $Run.done = $false; $Run.skipped = $false; $Run.minimized = $false
        $info = New-Object System.Diagnostics.ProcessStartInfo
        $info.FileName = $env:ComSpec
        $info.Arguments = ('/c ""{0}" {1}"' -f $cmd, $mode)
        $info.WorkingDirectory = $Root
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $Run.proc = [System.Diagnostics.Process]::Start($info)
        (El 'LoadSkip').Visibility = 'Collapsed'; (El 'LoadAlt').Visibility = 'Collapsed'; (El 'LoadCancel').Content = 'CANCEL'
        $title = if ($mode -eq 'warmall') { 'Building every pipeline' } elseif ($mode -eq 'prepare') { 'Preparing the game' } else { 'Starting the game' }
        Set-Load 'GETTING READY' $title 'Checking what this start needs.' -1 ''
        Show-Overlay 'Loading'
        Start-Spin
        $RunTimer.Interval = [TimeSpan]::FromMilliseconds(500)
        $RunTimer.Start()
    }
    function Stop-Tools {
        # the pipeline builder and its helpers: ending them lets the start go on to the game
        try {
            Get-CimInstance Win32_Process -Filter "Name LIKE 'victory-foxhound%'" -ErrorAction Stop | Where-Object { [string]$_.CommandLine -match '\swarm(\s|$)' } |
                ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } catch { } }
        } catch { }
    }
    function Stop-Run {
        $RunTimer.Stop()
        if ($Run.proc -and -not $Run.proc.HasExited) {
            try {
                $kill = New-Object System.Diagnostics.ProcessStartInfo
                $kill.FileName = Join-Path $env:SystemRoot 'System32\taskkill.exe'
                $kill.Arguments = ('/PID {0} /T /F' -f $Run.proc.Id)
                $kill.UseShellExecute = $false; $kill.CreateNoWindow = $true
                [void][System.Diagnostics.Process]::Start($kill).WaitForExit(4000)
            } catch { }
        }
        $Run.proc = $null
    }
    function Finish-Run([string]$title, [string]$detail, [string]$brush) {
        $RunTimer.Stop()
        $Run.done = $true
        Restore-Explorer
        Stop-Spin
        (El 'LoadStage').Text = ''; (El 'LoadTitle').Text = $title; (El 'LoadDetail').Text = $detail; (El 'LoadTip').Text = ''
        (El 'LoadRun').Visibility = 'Collapsed'
        (El 'LoadSkip').Visibility = 'Collapsed'
        (El 'LoadCancel').Content = 'CLOSE'
        if ($Win.WindowState -eq 'Minimized') { $Win.WindowState = 'Normal' }
        (El 'Overlay').Visibility = 'Visible'; (El 'Loading').Visibility = 'Visible'; (El 'Welcome').Visibility = 'Collapsed'
        try { [void]$Win.Activate() } catch { }
        Set-Status $title $brush
        try { Update-Setup; Show-LastSession } catch { }
    }
    function Update-Run {
        $proc = $Run.proc
        if (-not $proc) { $RunTimer.Stop(); return }
        $gone = $proc.HasExited
        $mode = $Run.mode
        $shLog = Join-Path $Root 'foxhound-shaders.log'
        $warmLog = Join-Path $Root $(if ($mode -eq 'warmall') { 'foxhound-warm-all.log' } else { 'foxhound-warm.log' })
        $runLog = Join-Path $Root 'foxhound-fg-run.log'
        $spent = ((Get-Date) - $Run.t0).TotalSeconds

        # ---- the game itself
        if ($mode -eq '' -and (Test-Path -LiteralPath $runLog)) {
            if (-not $Run.seen -and -not $gone -and (Test-GameWindow)) { $Run.seen = $true; $Run.seenAt = Get-Date }
            if ($gone) {
                $code = 0; try { $code = $proc.ExitCode } catch { }
                $Run.proc = $null
                if ($Run.seen -or $spent -gt 240) {
                    $RunTimer.Stop()
                    Hide-Overlay
                    Restore-Explorer
                    if ($Win.WindowState -eq 'Minimized') { $Win.WindowState = 'Normal' }
                    try { [void]$Win.Activate() } catch { }
                    Show-LastSession
                    Set-Status 'Welcome back. The last session''s numbers are on the Play page.' 'Good'
                } else {
                    $last = Get-LastLogLine $runLog
                    if ($Cfg.build) { (El 'LoadAlt').Content = 'TRY THE PROVEN ENGINE'; (El 'LoadAlt').Visibility = 'Visible' }
                    Finish-Run 'The game closed right after starting' ('Exit code {0}. {1}' -f $code, $last) 'Bad'
                }
                return
            }
            if ($Run.seen) {
                if (-not $Run.minimized -and ((Get-Date) - $Run.seenAt).TotalSeconds -ge 1.5) {
                    $Run.minimized = $true
                    Hide-Overlay
                    $Win.WindowState = 'Minimized'
                    try { [VicMem]::Trim() } catch { }
                    Set-Status 'The game is running.' 'Good'
                    $RunTimer.Interval = [TimeSpan]::FromMilliseconds(3000)
                }
                return
            }
            (El 'LoadSkip').Visibility = 'Collapsed'
            Set-Load 'STEP 3 OF 3' 'Starting the game' 'The window appears in about half a minute. The first minutes are slower while the card learns each scene.' -1 'F5 IN THE GAME OPENS ITS MENU'
            return
        }

        # ---- pipelines
        if (Test-Path -LiteralPath $warmLog) {
            $text = Read-Tail $warmLog 4000
            $head = Read-Tail $warmLog 200000
            $known = [regex]::Match($head, '(\d+) pipelines known, (\d+) made before[^;]*; (\d+) to make')
            $all = [regex]::Matches($text, '(?m)^(\d+) of (\d+), ([0-9.]+) s')
            $fin = [regex]::Match($text, '(?m)^(\d+) made in ')
            $stage = if ($mode -eq 'warmall') { 'PIPELINES' } elseif ($mode -eq 'prepare') { 'STEP 2 OF 2' } else { 'STEP 2 OF 3' }
            if ($gone -and $mode -ne '') {
                $Run.proc = $null
                if ($mode -eq 'warmall') {
                    $n = if ($fin.Success) { [int]$fin.Groups[1].Value } elseif ($all.Count) { [int]$all[$all.Count - 1].Groups[1].Value } else { 0 }
                    Finish-Run 'Pipelines built' ('{0:N0} built in this pass. New places will stutter less the first time you see them.' -f $n) 'Good'
                } else {
                    Finish-Run 'The game is prepared' 'Shaders are translated and the pipelines your sessions used are built. PLAY starts right away now.' 'Good'
                }
                return
            }
            if ($all.Count) {
                $done = [double]$all[$all.Count - 1].Groups[1].Value; $total = [double]$all[$all.Count - 1].Groups[2].Value
                $took = [double]::Parse($all[$all.Count - 1].Groups[3].Value, [System.Globalization.CultureInfo]::InvariantCulture)
                $left = if ($done -gt 0) { $took * ($total - $done) / $done } else { 0 }
                $rest = if ($left -ge 90) { 'about {0:0} minutes left' -f ($left / 60) } else { 'about {0:0} seconds left' -f $left }
                $what = if ($mode -eq 'warmall') { 'Every pipeline the game has, built ahead so new places do not stutter. You can cancel: it goes on from here next time.' } else { 'The pipelines your earlier sessions used, built by the graphics driver.' }
                Set-Load $stage 'Building pipelines' ('{0:N0} of {1:N0}, {2}. {3}' -f $done, $total, $rest, $what) ($done / [math]::Max(1.0, $total)) ''
            } elseif ($known.Success -and [int]$known.Groups[3].Value -eq 0) {
                Set-Load $stage 'Building pipelines' 'Nothing to build: all of them are ready.' 1 ''
            } else {
                Set-Load $stage 'Building pipelines' 'Reading the list of pipelines.' -1 ''
            }
            if ($mode -eq '') { (El 'LoadSkip').Visibility = 'Visible' }
            if ($gone -and $mode -eq '') {
                # the start ended before the game began
                $Run.proc = $null
                Finish-Run 'The start stopped early' (Get-LastLogLine $warmLog) 'Bad'
            }
            return
        }

        # ---- shaders
        $len = Get-FileLength $shLog
        if ($len -ge 0 -and $len -ne $Run.shaderBase) {
            $text = Read-Tail $shLog 3000
            $all = [regex]::Matches($text, '(?m)^(\d+) shaders in the cache')
            $total = 25758.0
            $stage = if ($mode -eq '') { 'STEP 1 OF 3' } elseif ($mode -eq 'prepare') { 'STEP 1 OF 2' } else { 'SHADERS' }
            if ($all.Count) {
                $done = [double]$all[$all.Count - 1].Groups[1].Value
                Set-Load $stage 'Translating the game''s shaders' ('{0:N0} of about {1:N0}. Once per engine version, from your own game files. About 10 minutes on a six core processor.' -f $done, $total) ([math]::Min(0.99, $done / $total)) ''
            } else {
                Set-Load $stage 'Translating the game''s shaders' 'Once per engine version, from your own game files. About 10 minutes on a six core processor.' -1 ''
            }
            if ($gone) {
                $Run.proc = $null
                Finish-Run 'The shaders could not be translated' ((Get-LastLogLine $shLog) + ' Is the game folder right?') 'Bad'
            }
            return
        }

        # ---- nothing has started writing yet
        if ($gone) {
            $code = 0; try { $code = $proc.ExitCode } catch { }
            $Run.proc = $null
            Finish-Run 'The start stopped early' ('Exit code {0}. The game folder or the engine may be missing.' -f $code) 'Bad'
            return
        }
        Set-Load 'GETTING READY' (El 'LoadTitle').Text 'Checking what this start needs.' -1 ''
    }
    function Start-Play {
        $notes = Apply-Settings
        [void](Close-ChosenApps)
        Close-Explorer
        Start-Run ''
        Set-Status $(if ($notes.Count) { 'Starting: ' + ($notes -join '; ') + '.' } else { 'Starting the game.' }) 'Good'
    }

    # The PLAY button's halo breathes slowly. It is started from here, not from the window file,
    # so it runs on one button only and can be stopped.
    function Start-Breath {
        if ($DebugFlags -contains 'noanim') { return }
        try {
            $btn = El 'BtnPlay'
            [void]$btn.ApplyTemplate()
            $halo = $btn.Template.FindName('Halo', $btn)
            if (-not $halo) { return }
            $a = New-Object Windows.Media.Animation.DoubleAnimation(0.30, 0.66, (New-Object Windows.Duration([TimeSpan]::FromMilliseconds(1800))))
            $a.AutoReverse = $true
            $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
            $ease = New-Object Windows.Media.Animation.SineEase
            $ease.EasingMode = 'EaseInOut'
            $a.EasingFunction = $ease
            [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($a, 20)
            $halo.BeginAnimation([Windows.UIElement]::OpacityProperty, $a)
        } catch { Trace ('no breath: ' + $_.Exception.Message) }
    }

    # ------------------------------------------------------------------ pages
    $Pages = @(
        @{ nav = 'NavPlay';       page = 'PagePlay';       title = 'Play';       sub = 'Pick a mode, set how much is rendered, press PLAY.' },
        @{ nav = 'NavGraphics';   page = 'PageGraphics';   title = 'Graphics';   sub = 'The world, the picture, textures and extras. Everything a mode sets can be changed here.' },
        @{ nav = 'NavController'; page = 'PageController'; title = 'Controller'; sub = 'See your pad live, and edit how it reaches the game.' },
        @{ nav = 'NavMemory';     page = 'PageMemory';     title = 'Memory';     sub = 'The game needs RAM more than anything. Free some before you play.' },
        @{ nav = 'NavSetup';      page = 'PageSetup';      title = 'Setup';      sub = 'Your game files, the one time preparation, and this PC.' },
        @{ nav = 'NavAdvanced';   page = 'PageAdvanced';   title = 'Advanced';   sub = 'Every setting of the game itself, and engine switches.' }
    )
    $PageNow = 'PagePlay'
    function Show-Page([string]$name) {
        $info = $Pages | Where-Object { $_.page -eq $name } | Select-Object -First 1
        if (-not $info) { return }
        if ($name -eq 'PageAdvanced') { Build-Game }
        foreach ($one in $Pages) { (El $one.page).Visibility = if ($one.page -eq $name) { 'Visible' } else { 'Collapsed' } }
        $script:PageNow = $name
        (El 'PageTitle').Text = $info.title; (El 'PageSub').Text = $info.sub
        $pageEl = El $name
        $move = New-Object Windows.Media.TranslateTransform(0, 14)
        $pageEl.RenderTransform = $move
        Start-Anim $pageEl ([Windows.UIElement]::OpacityProperty) 0 1 220
        Start-Anim $move ([Windows.Media.TranslateTransform]::YProperty) 14 0 280
        if ($name -eq 'PageController') { $script:PadLast = ''; $PadTimer.Start() } else { $PadTimer.Stop() }
        if ($name -eq 'PageMemory') { Refresh-Memory }
        if ($name -eq 'PageSetup') { Update-Setup }
    }

    # ------------------------------------------------------------------ wiring
    Trace 'building'
    Build-Presets
    Build-Play
    Build-Graphics
    Build-Controller
    Build-Setup
    $PadBrushOn = Res 'Cobalt'
    Trace 'built'
    Sync-Controls
    Update-Setup
    Trace 'synced'
    (El 'BuildLine').Text = ('LAUNCHER {0}' -f $Version)
    (El 'PageSub').Text = [string]$Pages[0].sub

    foreach ($one in $Pages) {
        (El $one.nav).Add_Checked({ param($who, $e)
            if ($script:Loading) { return }
            $info = $Pages | Where-Object { $_.nav -eq [string]$who.Name } | Select-Object -First 1
            if ($info) { Show-Page $info.page }
        })
    }
    (El 'TopBar').Add_MouseLeftButtonDown({ param($who, $e) try { $Win.DragMove() } catch { } })
    (El 'BtnMin').Add_Click({ $Win.WindowState = 'Minimized' })
    (El 'BtnClose').Add_Click({ $Win.Close() })
    (El 'BtnFolder').Add_Click({ Start-Process explorer.exe -ArgumentList ('"{0}"' -f $Root) })
    (El 'MemRefresh').Add_Click({ Refresh-Memory })
    (El 'PadRefresh').Add_Click({
        try {
            $Hw.padList = Get-Pads
            $Hw.pads = [VicPad]::Connected()
            $Hw.ds4 = [bool](Get-Process -Name 'DS4Windows' -ErrorAction SilentlyContinue)
        } catch { }
        $script:PadLast = ''
        Show-Pads
    })
    (El 'GameReset').Add_Click({ $Overrides.Clear(); Refresh-GameRows; Update-Summary; Set-Status 'Back to the mode''s own values.' })
    (El 'RecoApply').Add_Click({
        if (-not $Reco) { return }
        Use-Suggestion
        Set-Status 'Suggested settings filled in. Press SAVE or PLAY to use them.'
    })
    (El 'BtnSave').Add_Click({
        try {
            $notes = Apply-Settings
            Set-Status $(if ($notes.Count) { 'Saved: ' + ($notes -join '; ') + '.' } else { 'Saved.' }) 'Good'
        } catch { Set-Status ([string]$_.Exception.Message) 'Bad' }
    })
    (El 'BtnPlay').Add_Click({
        try {
            if (-not $GameDir) { Show-Welcome 1; return }
            Start-Play
        } catch { Set-Status ([string]$_.Exception.Message) 'Bad' }
    })
    (El 'SetGameBtn').Add_Click({ [void](Pick-GameDir) })
    (El 'SetShaderBtn').Add_Click({ try { [void](Apply-Settings); Start-Run 'prepare' } catch { Set-Status ([string]$_.Exception.Message) 'Bad' } })
    (El 'SetPipeBtn').Add_Click({ try { [void](Apply-Settings); Start-Run 'warmall' } catch { Set-Status ([string]$_.Exception.Message) 'Bad' } })
    (El 'SetShortcutBtn').Add_Click({
        try { New-DesktopShortcut; Set-Status 'AMRIATO is on your Desktop.' 'Good' } catch { Set-Status ('No shortcut: ' + [string]$_.Exception.Message) 'Bad' }
    })
    (El 'SetWelcomeBtn').Add_Click({ Show-Welcome 1 })
    (El 'WelBrowse').Add_Click({ [void](Pick-GameDir); Update-Welcome })
    (El 'WelSkip').Add_Click({
        $Cfg.firstRun = $false
        try { Save-Settings } catch { }
        Hide-Overlay; Update-Setup
        if (-not $GameDir) { Set-Status 'No game folder yet. Choose it in Setup before you play.' 'Warn' }
    })
    (El 'WelNext').Add_Click({ Show-Welcome 2 })
    (El 'WelBack').Add_Click({ Show-Welcome 1 })
    (El 'WelDone').Add_Click({
        Use-Suggestion
        $Cfg.firstRun = $false
        if ((El 'WelShortcut').IsChecked) { try { New-DesktopShortcut } catch { } }
        try { Save-Settings } catch { }
        Hide-Overlay; Update-Setup
        Set-Status 'All set. Press PLAY.' 'Good'
    })
    (El 'WelKeep').Add_Click({
        $Cfg.firstRun = $false
        if ((El 'WelShortcut').IsChecked) { try { New-DesktopShortcut } catch { } }
        try { Save-Settings } catch { }
        Hide-Overlay; Update-Setup
        Set-Status 'Your own settings are kept. Press PLAY.' 'Good'
    })
    (El 'LoadSkip').Add_Click({ $Run.skipped = $true; (El 'LoadSkip').Visibility = 'Collapsed'; Stop-Tools })
    (El 'LoadCancel').Add_Click({
        if ($Run.done -or -not $Run.proc) { Hide-Overlay; return }
        Stop-Run
        Restore-Explorer
        Hide-Overlay
        Set-Status 'Cancelled.' 'Warn'
        try { Update-Setup } catch { }
    })
    (El 'LoadAlt').Add_Click({
        try { $Cfg.build = ''; Sync-Engine; Hide-Overlay; Start-Play } catch { Set-Status ([string]$_.Exception.Message) 'Bad' }
    })
    $Win.Add_Closing({ param($who, $e)
        # the game keeps running when the launcher is closed; only a setup job is stopped
        try { $PadTimer.Stop(); if ($Run.proc -and -not $Run.proc.HasExited -and $Run.mode -ne '') { Stop-Run } } catch { }
    })

    function Save-Png($element, [string]$path) {
        $w = [int][math]::Ceiling($element.ActualWidth); $h = [int][math]::Ceiling($element.ActualHeight)
        $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap($w, $h, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($element)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [System.IO.File]::Create($path)
        try { $enc.Save($fs) } finally { $fs.Close() }
    }

    $Shown = $false
    if ($Apply) {
        # SAVE without a window: for scripts, and for setting a PC up before its first start
        $Hw = Get-Hardware
        $result = [ordered]@{ ok = $true; notes = @(); summary = '' }
        try { $result.notes = @(Apply-Settings); $result.summary = (El 'Summary').Text } catch { $result.ok = $false; $result.notes = @([string]$_.Exception.Message) }
        Write-Text (Join-Path $Here 'apply-result.json') ($result | ConvertTo-Json -Depth 3)
        if (-not $result.ok) { exit 2 }
    } elseif ($Snapshot) {
        # the self test: everything but the game, drawn off screen into pictures
        $base = [System.IO.Path]::ChangeExtension($Snapshot, $null).TrimEnd('.')
        try {
            $sp = [Windows.Markup.XamlReader]::Parse((Get-Content -LiteralPath (Join-Path $Here 'Splash.xaml') -Raw -Encoding UTF8))
            $markImage = Load-Image 'mark.png'
            if ($markImage) { $sp.FindName('Mark').Source = $markImage }
            $wordImage = Load-Image 'wordmark.png'
            if ($wordImage) { $sp.FindName('WordImage').Source = $wordImage } else { $sp.FindName('WordText').Visibility = 'Visible' }
            $sp.WindowStartupLocation = 'Manual'; $sp.Left = -5000; $sp.Top = -5000; $sp.ShowInTaskbar = $false
            $sp.Show()
            Wait-Ms 2100
            $sp.FindName('SplashStatus').Text = 'CHECKING FOR MESH SHADERS'
            Wait-Ms 120
            Save-Png $sp ($base + '-splash.png')
            $sp.Close()
            Trace 'splash saved' 
        } catch { Write-Text ($base + '-splash-error.txt') (($_ | Out-String) + $_.ScriptStackTrace) }
        $Win.WindowStartupLocation = 'Manual'; $Win.Left = -5000; $Win.Top = -5000; $Win.ShowInTaskbar = $false
        Trace 'showing the window'
        $Win.Show()
        Trace 'hardware'
        $Hw = Get-Hardware
        Trace ('hardware done: ' + $Progress.stage)
        Show-Hardware
        Trace 'hardware shown'
        Show-LastSession
        Trace 'last session shown'
        Update-Setup
        foreach ($one in $Pages) {
            Trace ('page ' + $one.title)
            (El $one.nav).IsChecked = $true
            Wait-Ms 650
            Save-Png $Win ($base + '-' + ([string]$one.title).ToLower() + '.png')
        }
        Trace 'pages done'

        (El 'NavPlay').IsChecked = $true
        Wait-Ms 300
        Show-Welcome 1; Wait-Ms 550; Save-Png $Win ($base + '-welcome1.png')
        Show-Welcome 2; Wait-Ms 550; Save-Png $Win ($base + '-welcome2.png')
        (El 'LoadSkip').Visibility = 'Visible'
        Set-Load 'STEP 2 OF 3' 'Building pipelines' '1,240 of 3,000, about 2 minutes left. The pipelines your earlier sessions used, built by the graphics driver.' 0.41 ''
        Show-Overlay 'Loading'; Start-Spin
        Wait-Ms 550
        Save-Png $Win ($base + '-loading.png')
        Hide-Overlay
        $made = Get-SettingsLines
        $report = [ordered]@{ hardware = $Hw; suggestion = $Reco; exe = (Get-ExeState); gameDir = $GameDir; engines = $Engines; engine = (Get-Engine).name
                              shaders = (Get-ShaderState); pipelines = (Get-PipelineState); summary = (El 'Summary').Text; running = (Test-GameRunning)
                              lines = $made.lines; notes = $made.notes }
        try {
            $Cfg.preset = 'fastest'; $Overrides.Clear(); Apply-PresetLauncher; Sync-Controls; Ensure-Engine
            Wait-Ms 500
            Save-Png $Win ($base + '-fastest.png')
            $fast = Get-SettingsLines
            $report['fastest'] = [ordered]@{ summary = (El 'Summary').Text; status = (El 'Status').Text; engine = (Get-Engine).name; lines = $fast.lines; notes = $fast.notes }
        } catch { $report['fastest'] = [ordered]@{ error = (($_ | Out-String) + $_.ScriptStackTrace) } }
        Write-Text ($base + '-report.json') ($report | ConvertTo-Json -Depth 5)
        $Win.Close()
    } else {
        if ($Splash) { try { $Splash.FindName('SplashStatus').Text = 'OPENING' } catch { } }
        if (-not $Hw) { $Hw = Get-Hardware }
        Show-Hardware
        Show-LastSession
        Update-Setup
        # Without this, an error raised while the window handles a message ends the whole process with no message at all.
        $UiErrors = 0
        $Win.Dispatcher.add_UnhandledException({ param($who, $e)
            $script:UiErrors++
            if ($script:UiErrors -le 20) { try { Trace ('UI ERROR (the window keeps running): ' + $e.Exception.ToString()) } catch { } }
            if ($script:UiErrors -eq 1) { try { Set-Status 'Something in the window went wrong. It is written to start-trace.txt in the launcher folder.' 'Warn' } catch { } }
            $e.Handled = $true
        })
        $Shell.Opacity = 0
        $Win.Add_ContentRendered({
            if ($script:Shown) { return }
            $script:Shown = $true
            Start-Anim $Shell ([Windows.UIElement]::OpacityProperty) 0 1 260
            Start-Anim $Shell.RenderTransform ([Windows.Media.ScaleTransform]::ScaleXProperty) 0.975 1 340
            Start-Anim $Shell.RenderTransform ([Windows.Media.ScaleTransform]::ScaleYProperty) 0.975 1 340
            if (Test-GameRunning) { Set-Status 'The game is running right now.' 'Warn' }
            if ($Cfg.firstRun -and -not ($DebugFlags -contains 'nowelcome')) { Show-Welcome 1 }
            Start-Breath
            try { if (-not (Test-GameRunning)) { Restore-Explorer } } catch { }
            $tier = -1; try { $tier = [System.Windows.Media.RenderCapability]::Tier -shr 16 } catch { }
            Trace ('window on screen, drawing tier {0}' -f $tier)
            if ($SelfTest) { $SelfTimer.Start(); $BeatTimer.Start() }
        })
        $Beats = 0
        $BeatTimer = New-Object Windows.Threading.DispatcherTimer([Windows.Threading.DispatcherPriority]::Normal)
        $BeatTimer.Interval = [TimeSpan]::FromMilliseconds(400)
        $BeatTimer.Add_Tick({ $script:Beats++; Trace ('alive ' + $script:Beats) })
        # The self test: a real start that walks through every page and both overlays, then closes. Nothing is started or saved.
        $TourBad = $false
        $TourAt = 0
        $Tour = @(
            @{ name = 'wait';           run = { } },
            @{ name = 'wait';           run = { } },
            @{ name = 'wait';           run = { } },
            @{ name = 'helpers';        run = { if (-not ('VicPad' -as [type]) -or -not ('VicCrash' -as [type]) -or -not ('VicHid' -as [type])) { throw 'the C# helpers did not load' } } },
            @{ name = 'overlay away';   run = { Hide-Overlay } },
            @{ name = 'graphics page';  run = { (El 'NavGraphics').IsChecked = $true } },
            @{ name = 'controller page'; run = { (El 'NavController').IsChecked = $true } },
            @{ name = 'memory page';    run = { (El 'NavMemory').IsChecked = $true } },
            @{ name = 'setup page';     run = { (El 'NavSetup').IsChecked = $true } },
            @{ name = 'advanced page';  run = { (El 'NavAdvanced').IsChecked = $true } },
            @{ name = 'play page';      run = { (El 'NavPlay').IsChecked = $true } },
            @{ name = 'welcome 1';      run = { Show-Welcome 1 } },
            @{ name = 'welcome 2';      run = { Show-Welcome 2 } },
            @{ name = 'loading, no number'; run = { Show-Overlay 'Loading'; Start-Spin; Set-Load 'SELF TEST' 'Checking the loading screen' 'Nothing is being started.' -1 'THIS CLOSES BY ITSELF' } },
            @{ name = 'wait';           run = { } },
            @{ name = 'loading, 42 %';  run = { Set-Load 'SELF TEST' 'Checking the loading screen' 'Nothing is being started.' 0.42 'THIS CLOSES BY ITSELF' } },
            @{ name = 'wait';           run = { } },
            @{ name = 'overlay away';   run = { Hide-Overlay } },
            @{ name = 'wait';           run = { } }
        )
        $SelfTimer = New-Object Windows.Threading.DispatcherTimer([Windows.Threading.DispatcherPriority]::Normal)
        $SelfTimer.Interval = [TimeSpan]::FromMilliseconds(550)
        $SelfTimer.Add_Tick({
            if ($script:TourAt -ge $Tour.Count) {
                $SelfTimer.Stop(); $BeatTimer.Stop()
                Trace 'self test: closing'
                $Win.Close()
                return
            }
            $step = $Tour[$script:TourAt]
            $script:TourAt++
            if ($step.name -eq 'wait') { return }
            try { & $step.run; Trace ('tour: ' + $step.name) }
            catch { $script:TourBad = $true; Trace ('tour: ' + $step.name + ' FAILED: ' + $_.Exception.Message) }
        })
        if ($Splash) {
            try {
                Start-Anim ($Splash.FindName('Card')) ([Windows.UIElement]::OpacityProperty) 1 0 200
                Wait-Ms 230
                $Splash.Close()
            } catch { }
        }
        Trace 'opening the window'
        if ($DebugFlags -contains 'show') {
            $Win.Add_Closed({ if ($script:PumpFrame) { $script:PumpFrame.Continue = $false } })
            $Win.Show()
            $script:PumpFrame = New-Object Windows.Threading.DispatcherFrame
            [Windows.Threading.Dispatcher]::PushFrame($script:PumpFrame)
        } else {
            [void]$Win.ShowDialog()
        }
        Trace 'closed'
        try { [VicCrash]::Closed = $true } catch { }
        if ($SelfTest) { Trace ('self test: {0} window errors, tour {1}' -f $UiErrors, $(if ($TourBad) { 'FAILED' } else { 'passed' })) }
        if ($SelfTest -and $TourBad) { exit 3 }
        if ($SelfTest -and $UiErrors -gt 0) { exit 4 }
    }
} catch {
    $msg = ($_ | Out-String) + "`r`n" + $_.ScriptStackTrace
    try { [System.IO.File]::WriteAllText($ErrFile, $msg) } catch { }
    if (-not $Snapshot) {
        try { [void][System.Windows.MessageBox]::Show("The launcher could not start.`r`n`r`n" + $_.Exception.Message, 'AMRIATO') } catch { }
    }
    exit 1
}
