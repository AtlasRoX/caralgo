# Installation

## Requirements
- Godot 4.7 (standard build, not .NET).
- Windows x86_64 or Linux x86_64: the prebuilt native libraries are in `bin/`. Without it, the project runs on the slower GDScript backend.

## Run
Open the folder in the Godot editor and press F5. You can also run `godot --path .`.

## Rebuild the native core (optional)
Windows needs Visual Studio 2022 Build Tools and Python 3.
```
pip install scons
git clone -b master --depth 1 https://github.com/godotengine/godot-cpp native/godot-cpp
godot --headless --dump-extension-api          # creates extension_api.json
move extension_api.json native\
cd native
python -m SCons platform=windows target=template_release custom_api_file=extension_api.json -j16
```
On Linux, use `platform=linux` with gcc or clang. This produces `bin/libcaralgo.linux.template_release.x86_64.so`, which `bin/caralgo.gdextension` already references. The Linux build can also be made from Windows under WSL.

## Export builds
1. Install the export templates: Editor > Manage Export Templates.
2. Run `godot --headless --path . --export-release "Windows Desktop" build/windows/caralgo.exe`.
3. For Linux, run `--export-release "Linux" build/linux/caralgo.x86_64`.

## Where data is stored
All data goes under `user://`. On Windows that is `%APPDATA%\Godot\app_userdata\Caralgo`. The folders are `ai_models`, `experiments`, `checkpoints`, `tracks`, `exports` and `settings`.
