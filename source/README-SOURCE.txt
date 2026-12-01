THE SOURCE OF EVERY PROGRAM IN THIS BUILD
=========================================

victory-foxhound-fg.exe    the layer ("the engine"), GPL-3.0-or-later
    AMRIATO-engine-v08q-src.tar.gz
    foxhound 0.8 (https://github.com/readmet3xt-lab/foxhound) with the AMRIATO commits on top; README.md in
    it names every project the code comes from.
    Build (Rust as named in rust-toolchain.toml, target x86_64-pc-windows-gnu, MinGW-w64):
        cargo build --release --target x86_64-pc-windows-gnu -p victory
        x86_64-w64-mingw32-strip target/x86_64-pc-windows-gnu/release/victory.exe
    The exe in this build was made two commits before the head of this archive. Those two commits remove a
    leftover file that is never compiled and add credits to README.md: no compiled file differs.

d3d12.dll and meshemu\tools\meshemu-conv.exe    the mesh shader patch, GPL-3.0 (with its permission for the
                                                DirectX Shader Compiler, see meshemu\THIRD_PARTY_NOTICES.md)
    mesh-shader-patch-src.tar.gz
    JamieTheAnything's patch, v0.3.1 (https://github.com/JimmyMcThiccus/ff7-rebirth-mesh-shaderless-patch),
    with three commits on top for this layer: a MinGW build, a list of shaders to skip that the layer's menu
    can switch, and "corner draws" (a mesh shader run as a vertex shader, one run per primitive corner).
    Build d3d12.dll, in proxy\ (DirectX-Headers: https://github.com/microsoft/DirectX-Headers, MIT):
        x86_64-w64-mingw32-g++ -O2 -std=c++17 -shared -static -s -I<DirectX-Headers>/include
            -I<DirectX-Headers>/include/directx -o d3d12.dll proxy.cpp exports.S genhooks.S d3d12.def
    Build meshemu-conv.exe, in conv\:
        cargo build --release --target x86_64-pc-windows-gnu
        x86_64-w64-mingw32-strip target/x86_64-pc-windows-gnu/release/meshemu-conv.exe

meshemu\tools\dxcompiler.dll    Microsoft's DirectX Shader Compiler v1.8.2502, unmodified
    Its licences are in meshemu\tools\dxc-licenses. Source: https://github.com/microsoft/DirectXShaderCompiler

AMRIATO.exe    opens the launcher with Windows' own PowerShell, GPL-3.0-or-later
    launcher-exe-src\ (the icon is launcher\assets\amriato.ico)
        x86_64-w64-mingw32-windres app.rc -O coff -o app.res.o
        x86_64-w64-mingw32-gcc -O2 -municode -mwindows -s -o AMRIATO.exe stub.c app.res.o

The launcher (launcher\Launcher.ps1, Launcher.xaml, Splash.xaml, presets.json, engines.json),
Play-FrameGen.cmd and Upscaler-Patch.ps1 are scripts: they are their own source. GPL-3.0-or-later.

Nothing of the title is in any of these archives: no files, code, shaders, textures or screenshots. One file
needs saying out loud: crates/victory-formats/src/bcpack-tables.bin in the engine (about 78 KB), the constant
tables of a texture compression format. The VIctory project ships it by its owner's decision and says that the
project's licence does not cover it (docs/asset-policy.md in the engine archive).
