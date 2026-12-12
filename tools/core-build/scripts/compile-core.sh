#!/usr/bin/env bash
set -euo pipefail

# 参数依次为仓库、构建根目录和并行度。
repo=$1
root=$2
jobs=$3
epoch=$4
root=${root%/}
[[ "$jobs" =~ ^[1-9][0-9]*$ ]]
[[ "$epoch" =~ ^[0-9]+$ ]]

root_win=$(cygpath -m "$root")
ucrt=/ucrt64
ucrt_win=$(cygpath -m "$ucrt")
src="$root/sources"
bld="$root/build"
deps="$root/deps"
dist="$root/dist"
logs="$root/logs"
tool="$root/toolchain"

export MSYSTEM=UCRT64
export PATH=/ucrt64/bin:/usr/bin:/bin
export LC_ALL=C
export LANG=C
export TZ=UTC
export SOURCE_DATE_EPOCH="$epoch"
unset PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR
export PKG_CONFIG_DONT_DEFINE_PREFIX=1
unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS LIBS
unset LUA_PATH LUA_CPATH LUA_INIT

mkdir -p "$bld" "$deps" "$dist" "$logs" "$tool/pkgconfig" "$tool/static-libs" "$tool/include"

log_step() {
    printf '%s\n' "$*" | tee -a "$logs/build-summary.log"
}

run_logged() {
    local name=$1
    shift
    printf '\n== %s ==\n' "$name" | tee -a "$logs/build-summary.log"
    "$@" >"$logs/$name.log" 2>&1
}

prefix_flags=(
    -O3
    -pipe
    -march=x86-64-v3
    -mtune=generic
    "-ffile-prefix-map=$root_win=/vanta/buildroot"
    "-ffile-prefix-map=$root=/vanta/buildroot"
    "-ffile-prefix-map=$ucrt_win=/vanta/toolchain"
    "-ffile-prefix-map=/ucrt64=/vanta/toolchain"
    "-fdebug-prefix-map=$root_win=/vanta/buildroot"
    "-fdebug-prefix-map=$root=/vanta/buildroot"
    "-fdebug-prefix-map=$ucrt_win=/vanta/toolchain"
    "-fdebug-prefix-map=/ucrt64=/vanta/toolchain"
)
cflags="${prefix_flags[*]}"

log_step "准备锁定静态库与 pkg-config 覆盖层"
cp -a "$ucrt"/lib/*.a "$tool/static-libs/"

cat >"$tool/pkgconfig/shaderc_combined.pc" <<EOF
prefix=$ucrt_win
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: shaderc_combined
Description: Tools and libraries for Vulkan shader compilation
Version: 2026.3.1
Libs: -L\${libdir} -Wl,--start-group -lshaderc_combined -lglslang -lSPIRV-Tools-opt -lSPIRV-Tools -lSPIRV-Tools-link -lSPIRV-Tools-reduce -lSPIRV-Tools-lint -lSPIRV-Tools-diff -lMachineIndependent -lGenericCodeGen -lOSDependent -Wl,--end-group
Cflags: -I\${includedir}
EOF

cat >"$tool/pkgconfig/shaderc.pc" <<EOF
prefix=$ucrt_win
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: shaderc
Description: Tools and libraries for Vulkan shader compilation
Version: 2026.3.1
Libs: -L\${libdir} -Wl,--start-group -lshaderc_combined -lglslang -lSPIRV-Tools-opt -lSPIRV-Tools -lSPIRV-Tools-link -lSPIRV-Tools-reduce -lSPIRV-Tools-lint -lSPIRV-Tools-diff -lMachineIndependent -lGenericCodeGen -lOSDependent -Wl,--end-group
Cflags: -I\${includedir}
EOF

cat >"$tool/pkgconfig/spirv-cross-c-shared.pc" <<EOF
prefix=$ucrt_win
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: spirv-cross-c-shared
Description: SPIRV-Cross C API
Version: 0.66.0
Libs: -L\${libdir} -Wl,--start-group -lspirv-cross-c -lspirv-cross-core -lspirv-cross-cpp -lspirv-cross-glsl -lspirv-cross-hlsl -lspirv-cross-msl -lspirv-cross-reflect -lspirv-cross-util -Wl,--end-group
Cflags: -I\${includedir}/spirv_cross
EOF

cat >"$tool/pkgconfig/vulkan.pc" <<EOF
prefix=$ucrt_win
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: Vulkan-Loader
Description: Vulkan Loader
Version: 1.4.357
Libs: $ucrt_win/lib/libvulkan-1.dll.a
Cflags: -I\${includedir}
EOF

cat >"$tool/pkgconfig/openal.pc" <<EOF
prefix=$ucrt_win
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: OpenAL
Description: OpenAL is a cross-platform 3D audio API
Version: 1.25.2
Libs: -L\${libdir} -lopenal
Libs.private: -lole32 -lpropsys -luuid -lwinmm -limm32 -lversion -lavrt
Cflags: -I\${includedir} -I\${includedir}/AL
Cflags.private: -DAL_LIBTYPE_STATIC
EOF

cat >"$tool/pkgconfig/libssh.pc" <<EOF
prefix=$ucrt_win
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: libssh
Description: The SSH Library
Version: 0.12.2
Libs: -L\${libdir} -lssh -lcrypto -lz -lws2_32 -lbcrypt -lcrypt32 -lgdi32 -liphlpapi
Cflags: -I\${includedir}
EOF

cat >"$tool/pkgconfig/libzvbi.pc" <<EOF
prefix=$ucrt_win
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: libzvbi
Description: VBI Capturing and Decoding Library
Version: 0.2.44
Libs: -L\${libdir} -lzvbi -lm -lintl -lpthread -lws2_32 -liconv -lpng -lz
Cflags: -I\${includedir}
EOF

cat >"$tool/pkgconfig/aribb24.pc" <<EOF
prefix=$ucrt_win
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: ARIB B24 Library
Description: ARIB B24 Captions decoder
Version: 1.0.3
Libs: -L\${libdir} -laribb24 -lpng16 -lz
Cflags: -I\${includedir}
EOF

touch "$tool/include/onnxruntime_c_api.h"
printf '%s\n' '#include <onnxruntime/onnxruntime_c_api.h>' >"$tool/include/onnxruntime_c_api.h"

for pc_dir in "$ucrt/lib/pkgconfig" "$ucrt/share/pkgconfig"; do
    [[ -d "$pc_dir" ]] || continue
    for pc in "$pc_dir"/*.pc; do
        [[ -f "$pc" ]] || continue
        name=$(basename "$pc")
        if [[ ! -e "$tool/pkgconfig/$name" ]]; then
            sed "s#/ucrt64#$ucrt_win#g" "$pc" >"$tool/pkgconfig/$name"
        fi
    done
done

log_step "构建 libsixel 1.8.7-r2"
mkdir -p "$bld/libsixel"
(
    cd "$bld/libsixel"
    CFLAGS="$cflags" CXXFLAGS="$cflags" \
    run_logged libsixel-configure "$src/libsixel/configure" \
        "--prefix=$deps/libsixel" \
        --disable-shared \
        --enable-static \
        --disable-img2sixel \
        --disable-sixel2png \
        --disable-python \
        --without-libcurl \
        --without-jpeg \
        --without-png
    run_logged libsixel-make make -j"$jobs"
    run_logged libsixel-install make install
)

log_step "构建 davs2 1.6.1"
(
    cd "$src/davs2/build/linux"
    run_logged davs2-configure ./configure \
        "--prefix=$deps/davs2" \
        --disable-cli \
        --disable-opencl
    run_logged davs2-make make -j"$jobs" lib-static
    run_logged davs2-install make install-lib-static
)
cat >"$deps/davs2/lib/pkgconfig/davs2.pc" <<EOF
prefix=$deps/davs2
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: davs2
Description: AVS2 decoder library
Version: 1.6.1
Libs: -L\${exec_prefix}/lib -ldavs2
Cflags: -I\${prefix}/include
EOF

log_step "构建 uavs3d 1.2"
mkdir -p "$bld/uavs3d"
run_logged uavs3d-configure cmake \
    -S "$src/uavs3d" \
    -B "$bld/uavs3d" \
    -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$deps/uavs3d" \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DCOMPILE_10BIT=1 \
    -DBUILD_SHARED_LIBS=OFF \
    "-DCMAKE_C_FLAGS=$cflags"
cp "$repo/tools/core-build/overlays/uavs3d-version.h" "$src/uavs3d/version.h"
run_logged uavs3d-build cmake --build "$bld/uavs3d" --parallel "$jobs"
run_logged uavs3d-install cmake --install "$bld/uavs3d"

log_step "构建 libaribcaption 1.1.2"
mkdir -p "$bld/libaribcaption"
run_logged libaribcaption-configure cmake \
    -S "$src/libaribcaption" \
    -B "$bld/libaribcaption" \
    -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$deps/libaribcaption" \
    -DBUILD_SHARED_LIBS=OFF \
    -DARIBCC_SHARED_LIBRARY=OFF \
    -DARIBCC_BUILD_TESTS=OFF \
    -DARIBCC_USE_DIRECTWRITE=ON \
    -DARIBCC_USE_FONTCONFIG=ON \
    -DARIBCC_USE_FREETYPE=ON \
    "-DCMAKE_C_FLAGS=$cflags" \
    "-DCMAKE_CXX_FLAGS=$cflags"
run_logged libaribcaption-build cmake --build "$bld/libaribcaption" --parallel "$jobs"
run_logged libaribcaption-install cmake --install "$bld/libaribcaption"

log_step "构建 subrandr 1.5.0"
cargo_bin="$(cygpath -u "$USERPROFILE")/.cargo/bin"
export PATH="$cargo_bin:$PATH"
export RUSTUP_TOOLCHAIN=1.100.1-x86_64-pc-windows-gnu
export CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER="$ucrt/bin/gcc.exe"
export CARGO_REGISTRIES_CRATES_IO_PROTOCOL=sparse
export CARGO_HOME="$tool/cargo-home"
export CARGO_INCREMENTAL=0
export RUSTFLAGS="--remap-path-prefix=$root_win=/vanta/buildroot --remap-path-prefix=$root=/vanta/buildroot --remap-path-prefix=$ucrt_win=/vanta/toolchain --remap-path-prefix=/ucrt64=/vanta/toolchain"
export SUBRANDR_BUILD_REV=76ac4d3
mkdir -p "$CARGO_HOME"
mkdir -p "$src/subrandr/.cargo"
if ! grep -q '^name = "windows"$' "$src/subrandr/Cargo.lock"; then
    echo 'subrandr Cargo.lock 内容异常' >&2
    exit 1
fi
if ! grep -q 'source.crates-io' "$src/subrandr/.cargo/config.toml" 2>/dev/null; then
    cat >>"$src/subrandr/.cargo/config.toml" <<'EOF'

[source.crates-io]
replace-with = "rsproxy-sparse"

[source.rsproxy-sparse]
registry = "sparse+https://rsproxy.cn/index/"
EOF
fi
(
    cd "$src/subrandr"
    run_logged subrandr-build cargo --locked xtask install \
        --shared-library false \
        --static-library true \
        --prefix "$deps/subrandr"
)

log_step "安装 AviSynth+ 3.7.3 头文件"
mkdir -p "$bld/avisynth"
run_logged avisynth-configure cmake \
    -S "$src/avisynth" \
    -B "$bld/avisynth" \
    -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$deps/avisynth" \
    -DHEADERS_ONLY=ON
run_logged avisynth-build cmake --build "$bld/avisynth" --parallel "$jobs"
run_logged avisynth-version-gen cmake --build "$bld/avisynth" --target VersionGen
run_logged avisynth-install cmake --build "$bld/avisynth" --target install

log_step "安装 AMF 1.5.3 与 CUDA 12.9.79 头文件"
mkdir -p "$deps/amf/include"
cp -a "$src/amf/AMF" "$deps/amf/include/AMF"
cuda_include=$(dirname "$(find "$src/cuda-runtime" -type f -path '*/include/cuda.h' -print -quit)")
if [[ -z "$cuda_include" ]]; then
    echo '找不到 CUDA cuda.h' >&2
    exit 1
fi

log_step "构建 libplacebo 7.391.0"
cp "$repo/tools/core-build/vendor/vk.xml" "$tool/vk.xml"
cat >"$tool/native.ini" <<EOF
[binaries]
c = 'gcc'
cpp = 'g++'
ar = 'ar'
strip = 'strip'
pkg-config = 'pkg-config'

[built-in options]
c_args = ['-O3', '-pipe', '-march=x86-64-v3', '-mtune=generic', '-ffile-prefix-map=$root_win=/vanta/buildroot', '-ffile-prefix-map=$root=/vanta/buildroot', '-ffile-prefix-map=$ucrt_win=/vanta/toolchain', '-ffile-prefix-map=/ucrt64=/vanta/toolchain']
cpp_args = ['-O3', '-pipe', '-march=x86-64-v3', '-mtune=generic', '-ffile-prefix-map=$root_win=/vanta/buildroot', '-ffile-prefix-map=$root=/vanta/buildroot', '-ffile-prefix-map=$ucrt_win=/vanta/toolchain', '-ffile-prefix-map=/ucrt64=/vanta/toolchain']
c_link_args = ['-static', '-fopenmp', '-Wl,--allow-multiple-definition', '-L$root_win/toolchain/static-libs', '-L$ucrt_win/lib', '$root_win/toolchain/static-libs/libhwy.dll.a', '$root_win/toolchain/static-libs/libz.dll.a']
cpp_link_args = ['-static', '-fopenmp', '-Wl,--allow-multiple-definition', '-L$root_win/toolchain/static-libs', '-L$ucrt_win/lib', '$root_win/toolchain/static-libs/libhwy.dll.a', '$root_win/toolchain/static-libs/libz.dll.a']
EOF

export PKG_CONFIG_PATH="$tool/pkgconfig:$ucrt/lib/pkgconfig"
run_logged libplacebo-configure meson setup "$bld/libplacebo" "$src/libplacebo" \
    --buildtype=release \
    --prefix="$deps/libplacebo" \
    --native-file="$tool/native.ini" \
    --wrap-mode=nofallback \
    -Ddefault_library=static \
    -Dprefer_static=true \
    -Ddemos=false \
    -Dtests=false \
    -Dbench=false \
    -Dfuzz=false \
    -Dd3d11=enabled \
    -Dopengl=enabled \
    -Dgl-proc-addr=enabled \
    -Dvulkan=enabled \
    -Dvk-proc-addr=enabled \
    "-Dvulkan-registry=$tool/vk.xml" \
    -Dshaderc=enabled \
    -Dglslang=disabled \
    -Dlcms=enabled \
    -Ddovi=enabled \
    -Dlibdovi=enabled \
    -Dxxhash=disabled \
    -Dunwind=disabled
run_logged libplacebo-build ninja -C "$bld/libplacebo" -j"$jobs"
run_logged libplacebo-install ninja -C "$bld/libplacebo" install

log_step "构建 FFmpeg 9.1.git"
export PKG_CONFIG_PATH="$deps/libplacebo/lib/pkgconfig:$deps/davs2/lib/pkgconfig:$deps/uavs3d/lib/pkgconfig:$deps/libaribcaption/lib/pkgconfig:$deps/subrandr/lib/pkgconfig:$deps/libsixel/lib/pkgconfig:$tool/pkgconfig:$ucrt/lib/pkgconfig"
mkdir -p "$bld/ffmpeg"
(
    cd "$bld/ffmpeg"
    run_logged ffmpeg-configure "$src/ffmpeg/configure" \
        "--prefix=$deps/ffmpeg" \
        --arch=x86_64 \
        --target-os=mingw32 \
        --cc=gcc \
        --cxx=g++ \
        --ld=gcc \
        --ar=ar \
        --ranlib=ranlib \
        --pkg-config=pkg-config \
        --pkg-config-flags=--static \
        --enable-static \
        --disable-shared \
        --enable-gpl \
        --enable-version3 \
        --enable-nonfree \
        --enable-w32threads \
        --disable-pthreads \
        --enable-runtime-cpudetect \
        --disable-doc \
        --disable-programs \
        --enable-ffmpeg \
        --enable-ffprobe \
        --disable-debug \
        --enable-amf \
        --enable-d3d11va \
        --enable-d3d12va \
        --enable-dxva2 \
        --enable-vulkan \
        --enable-ffnvcodec \
        --enable-nvdec \
        --enable-nvenc \
        --enable-cuvid \
        --enable-cuda-llvm \
        --enable-vaapi \
        --enable-libvpl \
        --enable-libdav1d \
        --enable-libdavs2 \
        --enable-libuavs3d \
        --enable-avisynth \
        --enable-libass \
        --enable-libbluray \
        --enable-libdvdnav \
        --enable-libdvdread \
        --enable-libfreetype \
        --enable-libfribidi \
        --enable-libfontconfig \
        --enable-libharfbuzz \
        --enable-libopus \
        --enable-libsoxr \
        --enable-libspeex \
        --enable-libvorbis \
        --enable-libvpx \
        --enable-libwebp \
        --enable-libx264 \
        --enable-libx265 \
        --enable-libaom \
        --enable-libsvtav1 \
        --enable-libzimg \
        --enable-libjxl \
        --enable-libmysofa \
        --enable-libmodplug \
        --enable-libopenmpt \
        --enable-libmp3lame \
        --enable-lcms2 \
        --enable-libbs2b \
        --enable-librubberband \
        --enable-openssl \
        --enable-libsrt \
        --enable-libssh \
        --enable-libxml2 \
        --enable-libplacebo \
        --enable-filter=libplacebo_scene \
        --enable-libzvbi \
        --enable-libaribcaption \
        --enable-vapoursynth \
        --enable-openal \
        --extra-libs="-lstdc++ -liconv -lwinpthread -lgomp $root_win/toolchain/static-libs/libhwy.dll.a $root_win/toolchain/static-libs/libz.dll.a -Wl,--end-group" \
        --extra-version=e9abcb89-vanta-av1-nonref-avs-scene \
        "--extra-cflags=$cflags -DMODPLUG_STATIC -DLIBSSH_STATIC -DAL_LIBTYPE_STATIC -I$deps/avisynth/include -I$deps/amf/include -I$cuda_include -I$tool/include" \
        "--extra-ldflags=-L$deps/libplacebo/lib -L$deps/davs2/lib -L$deps/uavs3d/lib -L$deps/libaribcaption/lib -L$deps/subrandr/lib -L$deps/libsixel/lib -L$tool/static-libs -static -Wl,--allow-multiple-definition -L$ucrt/lib -Wl,--start-group"
    run_logged ffmpeg-make make -j"$jobs"
    run_logged ffmpeg-install make install
)

log_step "构建 mpv"
printf '%s\n' '0.42.0-dev-g1eab28e7b-vanta-cb1-hdrsubs-subcache' >"$src/mpv/MPV_VERSION"
cat >"$tool/pkgconfig/luajit.pc" <<EOF
prefix=$ucrt_win
multilib=lib
exec_prefix=\${prefix}
libdir=\${exec_prefix}/\${multilib}
libname=luajit-5.1
includedir=\${prefix}/include/luajit-2.1

Name: LuaJIT
Description: Just-in-time compiler for Lua
Version: 2.1.1782381659
Libs: $ucrt_win/lib/libluajit-5.1.dll.a
Libs.private: -lm -liconv
Cflags: -I\${includedir}
EOF

export PKG_CONFIG_PATH="$deps/ffmpeg/lib/pkgconfig:$deps/libplacebo/lib/pkgconfig:$deps/davs2/lib/pkgconfig:$deps/uavs3d/lib/pkgconfig:$deps/libaribcaption/lib/pkgconfig:$deps/subrandr/lib/pkgconfig:$deps/libsixel/lib/pkgconfig:$tool/pkgconfig:$ucrt/lib/pkgconfig"
run_logged mpv-configure meson setup "$bld/mpv" "$src/mpv" \
    --buildtype=release \
    --optimization=3 \
    --prefix="$deps/mpv" \
    --default-library=static \
    --native-file="$tool/native.ini" \
    --wrap-mode=nofallback \
    -Dprefer_static=true \
    -Dstrip=true \
    -Dbuild-date=false \
    -Dgpl=true \
    -Dcplayer=true \
    -Dlibmpv=false \
    -Dtests=false \
    -Dlua=luajit \
    -Djavascript=enabled \
    -Dlibarchive=enabled \
    -Dlibbluray=enabled \
    -Ddvdnav=enabled \
    -Ddvda=enabled \
    -Dlibcurl=enabled \
    -Dlibavdevice=enabled \
    -Duchardet=enabled \
    -Dsubrandr=enabled \
    -Dsixel=enabled \
    -Dvapoursynth=enabled \
    -Drubberband=enabled \
    -Dopenal=enabled \
    -Dsdl2-gamepad=enabled \
    -Dcaca=enabled \
    -Dcdda=enabled \
    -Djpeg=enabled \
    -Dlcms2=enabled \
    -Dzimg=enabled \
    -Dzlib=enabled \
    -Diconv=enabled \
    -Dvector=enabled \
    -Dcplugins=enabled \
    -Dwin32-smtc=enabled \
    -Damf=enabled \
    -Dd3d-hwaccel=enabled \
    -Dd3d9-hwaccel=enabled \
    -Dd3d11=enabled \
    -Ddirect3d=enabled \
    -Dgl=enabled \
    -Dgl-win32=enabled \
    -Dgl-dxinterop=enabled \
    -Dgl-dxinterop-d3d9=enabled \
    -Degl-angle=enabled \
    -Degl-angle-lib=disabled \
    -Degl-angle-win32=enabled \
    -Dvulkan=enabled \
    -Dvaapi=enabled \
    -Dvaapi-win32=enabled \
    -Dcuda-hwaccel=enabled \
    -Dcuda-interop=enabled \
    -Dshaderc=enabled \
    -Dspirv-cross=enabled
run_logged mpv-build ninja -C "$bld/mpv" -j"$jobs"
run_logged mpv-install ninja -C "$bld/mpv" install

log_step "组装核心与运行库"
cp "$deps/mpv/bin/mpv.exe" "$dist/mpv.exe"
cp "$deps/mpv/bin/mpv.com" "$dist/mpv.com"
cp "$deps/ffmpeg/bin/ffmpeg.exe" "$dist/ffmpeg.exe"
cp "$deps/ffmpeg/bin/ffprobe.exe" "$dist/ffprobe.exe"

while IFS= read -r dll; do
    [[ -n "$dll" && -f "$dll" ]] || continue
    cp -f "$dll" "$dist/"
done < <(ldd "$dist/mpv.exe" | awk '/=> \/ucrt64\// {print $3}' | sort -u)

for runtime in libgcc_s_seh-1.dll libstdc++-6.dll libwinpthread-1.dll lua51.dll vulkan-1.dll zlib1.dll; do
    if [[ -f "$ucrt/bin/$runtime" ]]; then
        cp -f "$ucrt/bin/$runtime" "$dist/"
    fi
done

mkdir -p "$dist/socket" "$dist/mime"
cp -f "$repo/socket/core.dll" "$dist/socket/core.dll"
cp -f "$repo/mime/core.dll" "$dist/mime/core.dll"

log_step "核心构建完成"
