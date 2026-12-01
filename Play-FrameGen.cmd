@echo off
setlocal EnableExtensions DisableDelayedExpansion
rem AMRIATO: starts the title on the engine in this folder (foxhound, github.com/readmet3xt-lab/foxhound, with the
rem AMRIATO changes) through the mesh shader patch (d3d12.dll here), Series S profile. The launcher runs this file.
rem F5 in the game window: the menu (frame generation 2x/3x/4x/Auto, sharpening, the overlay, effects, pause).
rem The flat light (the same light everywhere, VICTORY_AMBIENT=constant:<level>) is on in FAST mode.
if not defined VICTORY_GAME_DIR for %%I in ("%~dp0..\Game") do set "VICTORY_GAME_DIR=%%~fI"
if not exist "%VICTORY_GAME_DIR%\game_scarlett_master.exe" (
  echo Game folder not found: %VICTORY_GAME_DIR%
  exit /b 2
)
set "runner=%~dp0victory-foxhound-fg.exe"
if not exist "%runner%" (
  echo victory-foxhound.exe is missing next to this file.
  exit /b 2
)
set "PERF_MODE=NORMAL"
if exist "%~dp0perf-mode.txt" set /p PERF_MODE=<"%~dp0perf-mode.txt"
echo Engine: AMRIATO 0.8q, built on foxhound 0.8    Mode: %PERF_MODE%
if /i "%~1"=="test" echo SPEED TEST: the game's main data block read in place, the emulator's helper threads at top priority
echo F5 in the game: the menu.
rem FAST: the room's own light bounced around (the light visible surfaces send out, from the lamps and the sun),
rem not one flat number: a flat 8 made people glow while walls and floors stayed dark.
if /i "%PERF_MODE%"=="FAST" if not defined VICTORY_AMBIENT set "VICTORY_AMBIENT=1"
if not defined VICTORY_AMBIENT set "VICTORY_AMBIENT=0.8"

rem foxhound's tested switches (scripts\play-foxhound.ps1), then this PC's changes.
set "VICTORY_THIN=1" & set "VICTORY_JOIN_PARTS=8" & set "VICTORY_RELAY=2" & set "VICTORY_RELAY_COPY=1"
set "VICTORY_WIDE_BACK=1" & set "VICTORY_CARD_REHASH_RUNS=1" & set "VICTORY_JOIN_COPIES=1" & set "VICTORY_CARD_STEPS=2"
set "VICTORY_CARD_BUFFERS_MIN_KB=64" & set "VICTORY_INDIRECT_WINDOW=1" & set "VICTORY_INDIRECT_BATCH=2"
set "VICTORY_UPLOAD_AHEAD=1" & set "VICTORY_SHOW_AFTER=1" & set "VICTORY_MAP_THREADS=1"
set "VICTORY_WC_NO_BACK=1" & set "VICTORY_WC_NO_BACK_MIN_KB=1024" & set "VICTORY_SOFT_VIEWS=copies"
set "VICTORY_TEXTURE_POOL=0" & set "VICTORY_RIPE_BLOCKS=0" & set "VICTORY_TEXTURE_NO_WAIT=1" & set "VICTORY_TEXTURE_CATCHUP=0"
set "VICTORY_TEXTURE_STAGE_MS=16" & set "VICTORY_PRELUDE_UPLOADS=1" & set "VICTORY_SHOW_NEW_LATER=1"
set "VICTORY_POOL_SMALL=0" & set "VICTORY_TABLED_REREAD=1" & set "VICTORY_QUEUE_HOST_TEXTURES=0"
set "VICTORY_HEAP_SYNC_FIRST=1" & set "VICTORY_SYNC_IN_PLACE=1" & set "VICTORY_SPANS_QUICK=1" & set "VICTORY_SYNC_FINE=1"
set "VICTORY_HEAP_SYNC_AT_SUBMIT=1" & set "VICTORY_HELPER_PRIORITY=2"
rem Refreshes (9,000 a frame, 7,700 of them finding nothing to copy: 29 ms of the submitting thread in
rem test 3) go to the helper threads 16 at a time instead of one by one (from the VIctory-NVIDIA fork).
if not defined VICTORY_WIDE_CHUNK set "VICTORY_WIDE_CHUNK=16"
set "VICTORY_AMBIENT_AIR=1.5" & set "VICTORY_AMBIENT_SPECULAR=1" & set "VICTORY_EARLY_DEPTH=1"
rem Write faults on the game's own threads (553 a frame, 58 ms of their time, timeline of 2026-11-29): a store that
rem faults is done beside the guard, and blocks written again and again stay open for 50 ms (foxhound v0.8's
rem tested switches). Here 13.2 -> 13.9 fps in the first gameplay area.
if not defined VICTORY_STORE_BESIDE set "VICTORY_STORE_BESIDE=1"
if not defined VICTORY_GUARD_HOT set "VICTORY_GUARD_HOT=50"
rem FAST (flat light): the haze indoors held to a quarter of the flat light (this build caps it in that mode too).
if /i "%PERF_MODE%"=="FAST" set "VICTORY_AMBIENT_AIR=0.10"
rem Left out: mesh pipelines first drawn right before the GPU hung (2026-11-28): 684173d6c107fe4f
rem MSNC_VS_TransformSkinD (02:12 run); 65f77591e75b781c / 2eae3bf926b79044 the skinned shadow casters and
rem 3ad10972c3fb398e MSR_VS_TransformSkinTransmission (02:18 run). Cost: some character parts or shadows.
rem (The five shaders added here after the freezes were the last ones bound before Windows noticed; it notices
rem about 2 seconds late, so they were not the cause. Back to upstream's two; the crash catcher names the real one.)
rem Back to the fast runs' list (02:12 and 03:12: the card busy 11-15 ms a frame; with only the first two
rem left out it was 62 ms): the skinned character shadows, skin passes and terrain tint, all through the
rem mesh shader patch on this card. Plus the water's two tiled light passes (CS_TransmissionVolumetrics_Tiled
rem and _LocalLights): about 15 ms of an RTX 5070 on the first boat ride; the water is darker and bluer.
rem The mesh programs that were left out here (a terrain pass, skinned car and people parts, their shadows) are
rem groups in F5 > Mesh shaders now (Fast holds them back, as before; VICTORY_MESH_GROUPS sets the start).
set "VICTORY_LEAVE_OUT=02384a60fda6f2d0,731a39171b568298,5dc3b25986622949,6f225b641c5b0708"
set "VICTORY_PIPELINE_BOOK=1"
rem Our own frame generation: frames made between each two the game shows, from the game's motion vectors
rem (taken at its own upscaler, CS_TAA2_Resolve), the interface laid over it so it never smears.
rem auto: as many made frames as keep every frame on screen for at most 4 refreshes (at least 30 fps
rem shown on this 120 Hz screen, evenly spaced). F5 in the game window: Off, 2x, 3x, 4x or Auto, live.
set "VICTORY_OWN_FRAMEGEN=auto"
rem NVIDIA Reflex low latency + boost (through the driver's NVAPI): the game starts each frame just in time
rem instead of queueing frames ahead, and the card stays at full clocks. VICTORY_REFLEX=1 for no boost.
set "VICTORY_REFLEX=boost"
rem Crash catcher: if the card stops, the log names the list and command it stopped at (a few %% of speed).
rem Off again: the crash it caught was our frame generation's grab (fixed). It makes the card write a
rem breadcrumb after every command, and the fast runs did not have it. "light" turns it back on.
rem set "VICTORY_D3D12_DRED=light"
rem The freeze fix: a barrier the title put in a lane branch keeps its memory fence but does not wait for
rem the group (NVIDIA waits for every thread, the Xbox wave only for live lanes, so a barrier some threads
rem skip held the card until Windows reset it). 3 = only those barriers; 1 = also every barrier of a program
rem with a loop (safer, but those programs lose their waits); unset = all wait (as before).
rem Off again: with it, faces flashed with wrong colors (a barrier lost its wait, so threads raced).
rem set "VICTORY_GROUP_SYNC=3"
rem The cutscene freeze was our own frame generation's grab, not the game's shaders: the crash catcher
rem put the stuck command right after our marker. Fixed in the emulator (it read the wrong view slots).
rem The loop cap that was here cut real loops short and the picture came out blue (05:38 run): off.
rem set "VICTORY_SHADER_LOOP_LIMIT=16384"
rem Black flashes on faces and in the air: a colour or float image a shader writes is 0 where it is not a
rem number, so one bad value is not smeared by the blur and the anti-aliasing (from VIctory-NVIDIA).
set "VICTORY_NAN_SCRUB=1"
rem The logos and the intro video are skipped (the movies that play once; =all skips the looping ones too).
set "VICTORY_SKIP_BINK=1"
rem foxhound 0.2.0-pre.4: a frame's texture passes together, helpers woken per submission.
set "VICTORY_TEXSPK_PASS_MS=8" & set "VICTORY_PASSES_HOT=1"
rem foxhound 0.2.0-pre.5: the game's threads no longer wait 13-17 ms a frame for the write guards' lock.
set "VICTORY_FAULT_UNLOCKED=1"
rem The memory stack (skornuta, through VIctory-NVIDIA): command allocators taken anew every 30 s (each
rem keeps the most it ever recorded: about 2 GB of RAM on a long run), small GPU buffers packed together,
rem and the card's copies of textures nothing used for a while let go when the card is over 85 %%.
rem ON: they did not cause the 19:25 crash. The 07:35 run had none of them and died the same way. Both runs
rem died with the card AND the PC's RAM full at once (Windows paging GPU memory through the page file).
set "VICTORY_ALLOCATOR_TRIM=1" & set "VICTORY_BUDGET_PACK=1" & set "VICTORY_SLOT_EVICT=1"
rem Slot eviction starts at 80 %% of the card's budget and frees idle textures down to 72 %%. At its old 85 %%
rem it never ran: the texture queue stops at about 83 %%, so the card sat just under the trigger.
set "VICTORY_SLOT_EVICT_PERCENT=80" & set "VICTORY_SLOT_EVICT_LOW_PERCENT=72"
rem pre.5's textures in the PC's memory stay on; the emulator now stops making them while the PC has
rem under 3 GB of RAM free (back at 5 GB), which is what pushed the 19:25 run over the edge.
rem Crash tracing, the cheap kind: if the card is lost, the log names the memory it faulted on. Costs ~nothing.
if not defined VICTORY_D3D12_DRED set "VICTORY_D3D12_DRED=faults"
rem The performance overlay (fps, frame time, CPU, GPU load/temp/clock/power, RAM, VRAM, the emulator's own
rem numbers; all of it also written to the log every second) and sharpening: both in F5.
if not defined VICTORY_HUD set "VICTORY_HUD=1"
if not defined VICTORY_SHARPEN set "VICTORY_SHARPEN=1"
rem TURBO (launcher option 0): three frames shown per real one, and two passes left out: a reflection
rem miss pass that finds nothing without ray tracing, and the lamp glow through the air.
if /i "%~1"=="turbo" set "VICTORY_LEAVE_OUT_NAMES=CS_RayMiss,CS_GatherRaymarchedLocalLights"
rem TURBO also turns the texture pool back on: textures share 64 MB blocks instead of each its own memory,
rem so far fewer waits for new memory (300 a second, about 10 %% of the run, last session). The new
rem budget gate keeps the blocks under the card's line, which is what made textures black before.
if /i "%~1"=="turbo" set "VICTORY_TEXTURE_POOL=1"
rem This PC: GTX 1070 (8 GB), 16 GB RAM (2 slots). With 30 GB or more the emulator
rem runs its full settings (caches kept, more texture staging, objects freed four frames later); under
rem that, the careful ones. VICTORY_HOST_RAM_LIMITED=1 forces the careful ones.
set "VICTORY_CARD_AWAKE=0"
rem Renderer port 1: the title's 185 MB graphics heap used in place, not copied up and compared every frame
rem (the CPU work that cut most on the laptop; costs the card a little, which reads it across the bus).
rem SPEED TEST (launcher option T): on, to see whether it is faster on this card in the city, together
rem with the emulator's own helper threads at the highest priority (2, not 1): the thread that prepares
rem each frame hands its copies to them about 40 times a frame, and on 6 cores the game's own threads held
rem every core while they waited to start (the frame took 60-90 ms of that thread in the city, 2026-11-28).
if /i "%~1"=="test" set "VICTORY_PORT_CONSTANTS=1"
if /i "%~1"=="test" set "VICTORY_HELPER_PRIORITY=2"
rem TESTING (launcher option X): one change at a time against test1, each with its own log
rem (foxhound-test<N>-run.log), 5-10 minutes each in the same places.
rem  test1: as option 9.
rem  test2: direct memory: the game's 185 MB main data block read by the card where the game keeps it
rem         (renderer port 1), plus a census of what else of the game's memory could be read that way
rem         (VICTORY_INPLACE_PROBE=1), for the next step of it.
rem  test3: the emulator's helper threads at the highest priority.
rem  test4: test2 and test3 together.
rem  test5: shadow maps drawn (FAST mode has the mesh shader patch skip them: the black patches).
rem  test6: every mesh shader drawn (the patch skips 81: slow ones, and some that froze the card once).
set "TESTNUM="
for %%T in (1 2 3 4 5 6) do if /i "%~1"=="test%%T" set "TESTNUM=%%T"
if "%TESTNUM%"=="2" set "VICTORY_PORT_CONSTANTS=1"
if "%TESTNUM%"=="2" set "VICTORY_INPLACE_PROBE=1"
if "%TESTNUM%"=="3" set "VICTORY_HELPER_PRIORITY=2"
if "%TESTNUM%"=="4" set "VICTORY_PORT_CONSTANTS=1"
if "%TESTNUM%"=="4" set "VICTORY_INPLACE_PROBE=1"
if "%TESTNUM%"=="4" set "VICTORY_HELPER_PRIORITY=2"
if not defined VICTORY_PORT_CONSTANTS set "VICTORY_PORT_CONSTANTS=0"
set "VICTORY_LEVELS_ON_DEMAND=1"
rem Texture room: the emulator kept 2 GB of the card for render targets this game never makes at our
rem low scene size (its targets are ~1.1 GB), and a 70 %% line on top: from the first world frame on,
rem new textures waited for room for the whole session, so the surfaces using them drew black.
set "VICTORY_CARD_ROOM_FOR_TARGETS_MB=1200"
rem ...but not past the card: at the emulator's own 90 %% line its texture blocks reached 8.1 GB of this
rem 8 GB card (7.2 GB budget), Windows paged to system memory and the frame took twice as long.
rem The texture pool kept 1.4-1.6 GB of half-empty 64 MB blocks on the card (VICTORY_TEXTURE_POOL=0 above: each
rem texture its own allocation, no blocks), so the emulator's own room rule fits the textures without overflowing.
set "VICTORY_PIPELINE_WAIT_MS=150"
set "VICTORY_DISPLAY_MODE=1280x720"
set "VICTORY_CACHE_DIR=%LOCALAPPDATA%\VIctory\cache-foxhound"
if not defined VICTORY_LOG if not defined RUST_LOG set "VICTORY_LOG=info"
set "NO_COLOR=1"
if exist "%~dp0d3d12.dll" (echo Mesh shader patch: ON) else (echo Mesh shader patch: OFF)

rem Once per build of the emulator: the game's shaders translated into the cache (about 10 minutes).
rem Translated again only when the shader translator itself changes: its id comes with the emulator
rem (victory-foxhound-fg.translator.txt), so a new build of the rest of it starts right away.
set "STAMP="
if exist "%~dp0victory-foxhound-fg.translator.txt" set /p STAMP=<"%~dp0victory-foxhound-fg.translator.txt"
if not defined STAMP for %%I in ("%runner%") do set "STAMP=%%~zI %%~tI"
set "STAMP=%STAMP% g%VICTORY_GROUP_SYNC% l%VICTORY_SHADER_LOOP_LIMIT% n%VICTORY_NAN_SCRUB%"
set "STAMPFILE=%~dp0shaders-prepared.txt"
set "OLD="
if exist "%STAMPFILE%" set /p OLD=<"%STAMPFILE%"
rem Once per build and per freeze-fix setting: the game's shaders translated with them.
if not "%OLD%"=="%STAMP%" (
  echo First start of this version: translating the game's shaders. About 10 minutes, only this once...
  set "VICTORY_HOST_WAVE=32"
  "%runner%" shaders "%VICTORY_GAME_DIR%" > "%~dp0foxhound-shaders.log" 2>&1
  if not errorlevel 1 > "%STAMPFILE%" echo(%STAMP%
  set "VICTORY_HOST_WAVE="
)
rem "warmall" (Warm-All-Pipelines.cmd): every pipeline the game has, 83,000+, built once with this run's
rem switches, so a place seen for the first time does not drop objects (100 to 2,900 a frame) while its
rem pipelines are made. About two hours on this PC; closing the window stops it, and it goes on from there.
if /i "%~1"=="warmall" (
  echo Building every pipeline the game has. About two hours. Close this window to stop; it goes on from there next time.
  set "VICTORY_HOST_WAVE=32"
  "%runner%" warm > "%~dp0foxhound-warm-all.log" 2>&1
  echo Done. You can close this window.
  exit /b 0
)
rem Only pipelines earlier runs drew with, at most 2000 a start (all 80,000+ the title makes take about an hour;
rem the warm-up goes on where it stopped, so each start adds the next ones).
echo Building up to 3000 of the pipelines earlier runs drew with (two or three minutes at most)...
set "VICTORY_HOST_WAVE=32"
if not defined WARM_LIMIT set "WARM_LIMIT=3000"
"%runner%" warm --used --limit %WARM_LIMIT% > "%~dp0foxhound-warm.log" 2>&1
set "VICTORY_HOST_WAVE="
rem "prepare": only the shaders and the warm-up above, no game (Prepare-New-Version.cmd).
if /i "%~1"=="prepare" (
  echo Shaders ready. You can close this window.
  exit /b 0
)

rem Game mode, asked at every start: Y closes background apps and pauses Windows services for more RAM
rem (Free-RAM.cmd), then two more questions: Explorer, and the Claude app (Claude cannot read the logs
rem until you open it again). Explorer comes back by itself when the game closes.
set "FR_APPS=0" & set "FR_EXPLORER=0" & set "FR_CLAUDE=0"
rem Claude's benchmark runs (Bench.cmd sets VICTORY_BENCH): no questions, a log of their own, bench-env.cmd read last.
if defined VICTORY_BENCH goto :fr_done
rem The launcher (launcher\Launcher.ps1) has asked already: VICTORY_LAUNCHER_FR is three digits, apps / Explorer / Claude.
rem (This build has no game mode script: started without the launcher, nothing is closed and nothing is asked.)
if not defined VICTORY_LAUNCHER_FR set "VICTORY_LAUNCHER_FR=000"
set "FR_APPS=%VICTORY_LAUNCHER_FR:~0,1%"
set "FR_EXPLORER=%VICTORY_LAUNCHER_FR:~1,1%"
set "FR_CLAUDE=%VICTORY_LAUNCHER_FR:~2,1%"
if "%FR_APPS%"=="1" call "%~dp0Free-RAM.cmd"
goto :fr_done
:fr_ask
echo.
choice /c YN /n /m "Game mode on: close background apps and pause Windows services for more RAM? [Y/N] "
if not errorlevel 2 set "FR_APPS=1"
if "%FR_APPS%"=="0" goto :fr_done
choice /c YN /n /m "Close Explorer too? The taskbar and desktop come back when the game closes. [Y/N] "
if not errorlevel 2 set "FR_EXPLORER=1"
choice /c YN /n /m "Close the Claude app too? About 1 GB more, open it again after the game so Claude can read the logs. [Y/N] "
if not errorlevel 2 set "FR_CLAUDE=1"
call "%~dp0Free-RAM.cmd"
:fr_done
echo.
set "VICTORY_SETTINGS_FILE=%LOCALAPPDATA%\VIctory\data\7952987A\storage\settings\settings.xml"
set "SETTINGS_SRC=%~dp0my-settings.xml"
if defined VICTORY_BENCH_SETTINGS if exist "%VICTORY_BENCH_SETTINGS%" set "SETTINGS_SRC=%VICTORY_BENCH_SETTINGS%"
if exist "%SETTINGS_SRC%" if exist "%VICTORY_SETTINGS_FILE%" (
  attrib -R "%VICTORY_SETTINGS_FILE%" >nul
  copy /y "%SETTINGS_SRC%" "%VICTORY_SETTINGS_FILE%" >nul
  attrib +R "%VICTORY_SETTINGS_FILE%" >nul
)
set "RUN_NAME=fg"
if defined VICTORY_BENCH set "RUN_NAME=bench"
if defined TESTNUM set "RUN_NAME=test%TESTNUM%"
set "VICTORY_RUN_LOG=%~dp0foxhound-%RUN_NAME%-run.log"
if exist "%VICTORY_RUN_LOG%" move /y "%VICTORY_RUN_LOG%" "%~dp0foxhound-%RUN_NAME%-previous-run.log" >nul
rem The mesh shader patch's switches (meshemu folder), set at every start so a test leaves nothing behind:
rem skip-shadows.txt (shadow maps off, FAST mode) and skip.txt (81 mesh shaders off). A test parks them.
set "MESHEMU=%~dp0meshemu"
if exist "%MESHEMU%\skip-shadows.txt.parked" if not exist "%MESHEMU%\skip-shadows.txt" move /y "%MESHEMU%\skip-shadows.txt.parked" "%MESHEMU%\skip-shadows.txt" >nul
if exist "%MESHEMU%\skip.txt.parked" if not exist "%MESHEMU%\skip.txt" move /y "%MESHEMU%\skip.txt.parked" "%MESHEMU%\skip.txt" >nul
if "%TESTNUM%"=="5" if exist "%MESHEMU%\skip-shadows.txt" move /y "%MESHEMU%\skip-shadows.txt" "%MESHEMU%\skip-shadows.txt.parked" >nul
if "%TESTNUM%"=="6" if exist "%MESHEMU%\skip.txt" move /y "%MESHEMU%\skip.txt" "%MESHEMU%\skip.txt.parked" >nul
if "%TESTNUM%"=="1" echo TEST 1: baseline, option 9 as it is now.
if "%TESTNUM%"=="2" echo TEST 2: direct memory, the game's main data block read where the game keeps it.
if "%TESTNUM%"=="3" echo TEST 3: the emulator's helper threads at top priority.
if "%TESTNUM%"=="4" echo TEST 4: direct memory and top-priority helpers together.
if "%TESTNUM%"=="5" echo TEST 5: shadow maps drawn again.
if "%TESTNUM%"=="6" echo TEST 6: every mesh shader drawn again. It may be slower, and it may freeze.
if defined TESTNUM echo Play 5 to 10 minutes: walk out of the house and drive around. The log is foxhound-test%TESTNUM%-run.log.
rem What is using the PC's memory right before the game starts (also saved to ram-before-game.txt here):
rem VIctory needs about 9-10 GB of the 16, so what is left for Windows and other programs decides whether
rem textures load on time and how long the loading freezes last.
set "VICTORY_RAM_FILE=%~dp0ram-before-game.txt"
powershell -NoProfile -Command "$avail=[math]::Round((Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory).AvailableMBytes/1024,1); $total=[math]::Round((Get-CimInstance Win32_OperatingSystem).TotalVisibleMemorySize/1MB,1); $top=Get-Process | Group-Object ProcessName | ForEach-Object { [pscustomobject]@{ Name=$_.Name; MB=[int](($_.Group | Measure-Object WorkingSet64 -Sum).Sum/1MB) } } | Sort-Object MB -Descending | Select-Object -First 12; $lines=@('RAM free before the game: ' + $avail + ' of ' + $total + ' GB. Biggest users:') + ($top | ForEach-Object { ('{0,7} MB  {1}' -f $_.MB, $_.Name) }); $lines | Set-Content -LiteralPath $env:VICTORY_RAM_FILE; $lines | Out-Host; if ($avail -lt 11) { Write-Host ('Only ' + $avail + ' GB free. VIctory needs 9-10 GB, so it will run short: textures load late and loading screens freeze. Close what you do not need from the list above.') -ForegroundColor Yellow; Start-Sleep -Seconds 5 }"
rem The emulator held in RAM for the game: auto = all but 6 GB of the PC's memory; a number = that many GB.
rem A fixed 10 GB hold starved Windows and the card was reset (21:40, 21:42), so the hold now follows
rem free RAM every second: looser while Windows has under 1.5 GB free, never under 6 GB, tighter again
rem when there is room. 0 = off.
if not defined VICTORY_KEEP_RAM_GB set "VICTORY_KEEP_RAM_GB=auto"
rem Compressed textures larger than 1024 keep only their 1024 and smaller levels on the card (ruff-lab does the same for 8 GB cards). 0 = off.
if not defined VICTORY_TEXTURE_MAX_DIM set "VICTORY_TEXTURE_MAX_DIM=1024"
if not defined VICTORY_KEEP_RAM_FREE_GB set "VICTORY_KEEP_RAM_FREE_GB=1.5"
rem The launcher's choices (launcher-settings.cmd, written by launcher\Launcher.ps1), read last so they win over the
rem defaults above. Benchmark runs (Bench.cmd) skip them.
if not defined VICTORY_BENCH if exist "%~dp0launcher-settings.cmd" call "%~dp0launcher-settings.cmd"
if defined VICTORY_BENCH if exist "%~dp0bench-env.cmd" call "%~dp0bench-env.cmd"
echo Game starting with frame generation. The log goes to foxhound-%RUN_NAME%-run.log in the Launcher folder.
"%runner%" run "%VICTORY_GAME_DIR%\game_scarlett_master.exe" --console series-s --execute > "%VICTORY_RUN_LOG%" 2>&1
set "VICTORY_RC=%errorlevel%"
echo.
echo The game closed with exit code %VICTORY_RC%. Last lines of the log:
powershell -NoProfile -Command "Get-Content -Tail 15 -LiteralPath $env:VICTORY_RUN_LOG"
rem What game mode closed comes back: Explorer by itself; the services when you say so.
if "%FR_EXPLORER%"=="1" (tasklist /fi "imagename eq explorer.exe" 2>nul | find /i "explorer.exe" >nul || start "" explorer.exe)
if "%FR_EXPLORER%"=="1" echo Explorer is back.
if "%FR_CLAUDE%"=="1" echo Open the Claude app again so Claude can read the logs.
if "%FR_APPS%"=="0" goto :fr_end
choice /c YN /n /t 20 /d N /m "Game mode off now, Windows services back on? N keeps it for the next test. [Y/N] "
if not errorlevel 2 call "%~dp0Game-Mode-OFF.cmd"
:fr_end
exit /b %VICTORY_RC%
