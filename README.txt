AMRIATO 0.8q (test build)
=========================

AMRIATO is a build of the open source VIctory / foxhound compatibility layer with its own launcher. The layer
runs an Xbox Series title on Windows from files YOU supply. AMRIATO adds a way to draw the title's mesh shader
geometry on graphics cards that have no mesh shaders, a launcher, and frame generation for cards that have none.

There are no game files in this folder: no code, no shaders, no textures, no data. You need your own legally
obtained copy of the title. AMRIATO is not affiliated with or endorsed by the title's developer or publisher,
and not by AMD, NVIDIA or Microsoft.


THIS IS A TEST BUILD

It has been run on ONE PC: GeForce GTX 1070 (8 GB), Core i5-10500, 16 GB of RAM, Windows 11, a 1080p screen.
Measured there at a render resolution of 432p with the lightest world detail:

  - in the city, moving: 8 to 9 frames a second, with stops of a few seconds when memory runs out
  - at the house by the water: about 12 frames a second
  - FrameGen (2X to 4X) multiplies the frames you see, not the frames the game computes

Parts of the world can be missing or black, the picture is rough, and it can crash. It is here so that people
with other hardware can try it and say what happens.


WHAT YOU NEED

  - Windows 11, or Windows 10 version 22H2, 64-bit
  - your own copy of the title. The render size setting knows version 1.0.2.1 only; another version still
    starts, at its own render size
  - a DirectX 12 graphics card with feature level 12_1, Shader Model 6.6 and resource binding tier 3.
    8 GB of video memory is the least this build has run on, and it was full. Less is untested
  - 16 GB of RAM is the least this build has run on, and it is short: the stops in the city come from it.
    24 GB or more should end them. That has not been tested yet
  - a processor with 6 cores and AVX2. An i5-10500 is the slowest one this build has run on
  - several GB of free disk space for the caches it builds on your PC


START

  1. Unpack the whole folder anywhere and keep its files together.
  2. Start AMRIATO.exe. Windows may warn about an unknown publisher: the programs are not signed.
     SHA256SUMS.txt lists every file, and the source of every program is in the source folder.
  3. The first start asks for the game's exe inside your own copy, looks at your PC, suggests a mode and
     can put AMRIATO on your Desktop.
  4. Press PLAY. The first start translates the game's shaders behind a loading screen (about 10 minutes,
     once), then builds pipelines. In the first sessions parts of the world show up late: the mesh shaders
     are converted in the background the first time each one is used.
  5. F5 in the game opens the menu: frame generation, world detail, render distance and more.

  With 16 GB of RAM: open the launcher's Memory page before you play and close what you can.


KNOWN PROBLEMS

  - F5, "Render resolution": raising it to 100% while the game runs crashed the game on the test PC.
    The steps from 33% to 50% worked. Set the size you want in the launcher before you start.
  - With 16 GB of RAM the game can stand still for seconds when the city loads, and again later.
  - On the FAST world detail parts of the road and some clothes stay black: they are left out on purpose.
  - Every start builds up to 3,000 pipelines first (a few minutes) until all of them are built.
  - It has never been started on a second PC. If it does not start on yours, the log is
    foxhound-fg-run.log in this folder.


WHAT AMRIATO CHANGES ON YOUR PC

  - In your copy of the title: one thing, the render size (12 bytes of the game's exe). The untouched exe is
    kept beside it once, as game_scarlett_master.exe.stock.
  - Translated shaders, pipelines, saves and settings go to %LOCALAPPDATA%\VIctory. Converted mesh shaders go
    to the meshemu folder here. All of that is made on your PC from your own files. Do not pass those folders
    on: they hold material made from the title.
  - The layer refuses the title's web (HTTP) connections, so its crash reporter cannot upload from here.


LICENCE AND SOURCE

  GPL-3.0-or-later: see LICENSE. Who wrote what: docs\CREDITS.txt. The complete source of every program in
  this folder is in the source folder, with the commands that build it (source\README-SOURCE.txt).
  If you pass this build on, pass the source folder on with it.
