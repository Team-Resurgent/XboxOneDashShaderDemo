# Xbox One Dashboard Shader Demo

Runs the background/dynamic-wallpaper HLSL shaders recovered from the Xbox One
dashboard and Settings UWP app packages (`Xbox.Dashboard` / `Microsoft.Xbox.Settings`)
as a standalone Win32 + Direct3D 11 app, so you can see what each one actually
looks like animated, outside the console.

Included shaders: Spotlight, Scarlett Ripple, Bar, Dash OG, Gooey, Light Mote,
and Scarlett Wave. (Not included: `ImageEffectsShader`, a live-capture
compositor that needs real input textures this standalone app doesn't have.)

Demo video: https://youtu.be/T7mt_sL7f40

| | |
|---|---|
| ![Spotlight](docs/screenshots/spotlight_green.png) Spotlight (Green) | ![Scarlett Ripple](docs/screenshots/scarlett_ripple_blue.png) Scarlett Ripple (Blue) |
| ![Bar](docs/screenshots/bar_orange.png) Bar (Orange) | ![Gooey](docs/screenshots/gooey_magenta.png) Gooey (Magenta) |
| ![Light Mote](docs/screenshots/light_mote_red.png) Light Mote (Red) | ![Scarlett Wave](docs/screenshots/scarlett_wave_purple.png) Scarlett Wave (Purple) |
| ![Dash OG](docs/screenshots/dash_og.png) Dash OG | |

## Building (Windows)

Requires Visual Studio with the C++ build tools (Desktop development with C++).

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1
```

Produces `build\ShaderDemo.exe`.

## Running

```
build\ShaderDemo.exe
```

Starts auto-cycling through every shader (every 6s) until you take manual
control:

- **Left / Right** - previous / next shader (stops auto-cycling)
- **1-7** - jump directly to a shader (stops auto-cycling)
- **Up / Down** - previous / next color theme (accent color)
- **Escape** - quit

### Demo recording

```
build\ShaderDemo.exe --demo
```

Cycles every shader (and every color theme, for the shaders that have one),
overlays an on-screen label, and records an MP4 (`build\demo.mp4`) via
[ffmpeg](https://ffmpeg.org/) (must be on `PATH`). Runs unattended - useful
for CI - and falls back to the WARP software rasterizer if no GPU is present.

## Shader sources

Shaders live under `Shaders/` and are compiled from source at startup, so you
can tweak them and just relaunch the app to see the result.
