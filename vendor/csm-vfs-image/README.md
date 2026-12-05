# CSM VFS Image

This source builds the Windows x64 image DLL included in this mod. It uses Windows Imaging Component to read PNG, JPEG, BMP, and the first GIF frame. It does not depend on Reaver Engine.

From the mod root, build the DLL with CMake and MinGW-w64:

```sh
cmake -S vendor/csm-vfs-image -B vendor/csm-vfs-image/build -DCMAKE_SYSTEM_NAME=Windows -DCMAKE_C_COMPILER=x86_64-w64-mingw32-gcc -DCMAKE_BUILD_TYPE=MinSizeRel
cmake --build vendor/csm-vfs-image/build --config MinSizeRel --parallel
cmake --install vendor/csm-vfs-image/build --config MinSizeRel --prefix . --strip
```

The install step writes `raw/csm_vfs_image.dll`. The GameMaker binding is in `codes/gml_GlobalScript_csm_vfs_image.gml`. Keep the source, binding, and DLL in sync between standalone CSM and VS Online. Use one build for both packages.

Include the DLL and binding in every Windows release. Download Play requires the decoder. On non-Windows platforms, the binding does not load the DLL. Disk charts and other chart resources do not use it.
