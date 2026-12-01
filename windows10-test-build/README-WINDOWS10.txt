AMRIATO Windows 10 test build (engine v08r)

UNTESTED ON WINDOWS 10. Only for graphics cards WITH mesh shaders: RTX, GTX 16 series, RX 6000 and newer.
On cards without mesh shaders (GTX 10 series and older) it stops after about 40 seconds.

What it is: the AMRIATO 0.8q engine plus Microsoft's newer Direct3D 12 runtime (D3D12Core.dll from the
DirectX 12 Agility SDK 1.618.5, redistributed under Microsoft's licence in the D3D12 folder). The engine
exe tells Direct3D 12 to load D3D12Core.dll from the D3D12 folder beside it. Windows 10's own Direct3D 12
stops at Shader Model 6.5; the game's translated shaders need 6.6.

How to use it:
  1. Keep a copy of victory-foxhound-fg.exe from the main folder.
  2. Copy victory-foxhound-fg.exe and the D3D12 folder from here into the main folder (beside AMRIATO.exe).
  3. Start AMRIATO.exe as usual. The first start rebuilds the pipeline cache.
  4. Send foxhound-fg-run.log from the main folder, whether it works or not. The log has a line
     "Direct3D 12 core in use" that shows which Direct3D 12 ran.

Source: AMRIATO-engine-v08r-win10-src.tar.gz (GPL-3.0-or-later). The change is one commit on top of 0.8q:
apps/victory/build.rs, apps/victory/exports.def and the agility module in apps/victory/src/main.rs, plus one
log line in crates/victory-gpu/src/host.rs. Built like 0.8q (see source/README-SOURCE.txt).
