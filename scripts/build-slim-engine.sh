#!/usr/bin/env bash
# From the verified Godot 4.7.2 source root, with llvm-mingw, Xcode or NDK r29.
set -euo pipefail
target=${1:?windows, macos or android}
out=${2:?absolute output directory}
[[ $out = /* ]]
mkdir -p "$out"
flags=(
    -j"${JOBS:-4}" platform="$target" target=template_release optimize=size_extra lto=thin
    debug_symbols=no disable_3d=yes disable_physics_2d=yes disable_navigation_2d=yes
    disable_xr=yes opengl3=yes vulkan=no angle=no modules_enabled_by_default=no
    module_gdscript_enabled=yes module_webp_enabled=yes module_freetype_enabled=yes
    module_text_server_adv_enabled=yes module_svg_enabled=yes module_ogg_enabled=yes
    module_vorbis_enabled=yes module_regex_enabled=yes module_zip_enabled=yes
    module_msdfgen_enabled=yes module_jpg_enabled=yes
)
case $target in
    windows)
        scons "${flags[@]}" arch=x86_64 use_mingw=yes use_llvm=yes d3d12=no winrt=no accesskit=no
        llvm-strip --strip-all -o "$out/windows_release_x86_64.exe" bin/godot.windows.template_release.x86_64.llvm.exe
        ;;
    macos)
        for arch in x86_64 arm64; do
            scons "${flags[@]}" arch="$arch" metal=no accesskit=no
            strip -S -x "bin/godot.macos.template_release.$arch"
        done
        exe=$out/godot_macos_release.universal
        lipo -create bin/godot.macos.template_release.{x86_64,arm64} -output "$exe"
        archs=$(xcrun lipo -archs "$exe")
        read -r -a slices <<< "$archs"
        if [[ ${#slices[@]} != 2 || ${slices[*]} != "arm64 x86_64" && ${slices[*]} != "x86_64 arm64" ]]; then
            printf 'Expected arm64 and x86_64 in %s, found: %s\n' "$exe" "$archs" >&2
            exit 1
        fi
        codesign --force -s - "$exe"
        codesign --verify --all-architectures "$exe"
        ;;
    android)
        ndk="$ANDROID_HOME/ndk/29.0.14206865/toolchains/llvm/prebuilt/linux-x86_64/bin"
        scons "${flags[@]}" arch=arm64
        for lib in libgodot_android.so libc++_shared.so; do
            echo "Stripping and checking $lib (ELF arm64)"
            "$ndk/llvm-strip" --strip-unneeded -o "$out/$lib" "platform/android/java/lib/libs/release/arm64-v8a/$lib"
            # A short-circuiting pipe can make LLVM exit with EX_IOERR on SIGPIPE.
            header=$(LC_ALL=C "$ndk/llvm-readelf" -h "$out/$lib")
            [[ $header =~ (^|$'\n')[[:blank:]]*Machine:[[:blank:]]+AArch64[[:blank:]]*($|$'\n') ]] || {
                printf 'Expected AArch64 in %s:\n%s\n' "$lib" "$header" >&2
                exit 1
            }
        done
        ;;
    *) exit 2 ;;
esac
wc -c "$out"/*
