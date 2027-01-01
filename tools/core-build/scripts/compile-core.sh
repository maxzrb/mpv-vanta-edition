#!/usr/bin/env bash
set -euo pipefail

# 参数依次为仓库、构建根目录、并行度和固定时间戳。
repo=$1
root=$2
jobs=$3
epoch=$4
root=${root%/}
[[ "$jobs" =~ ^[1-9][0-9]*$ ]]
[[ "$epoch" =~ ^[0-9]+$ ]]
root_win=$(cygpath -m "$root")
ucrt=/ucrt64
ucrt_physical=$(cygpath -m "$ucrt")
ucrt_win=${VANTA_UCRT_ROOT:-$ucrt_physical}
# 编译、资源编译和静态库搜索使用同一套 UCRT64 前缀。
export WINDRES="$ucrt_win/bin/windres.exe"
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

log_step "构建播放器专用 GIO 2.90.2"
# 只带入延迟枚举应用关联的 GIO，GLib 及其余依赖沿用完整的 FFmpeg 运行库。
# 在注入其他静态库和编译选项前生成动态库，避免引入两份 GLib 状态。
run_logged gio-configure meson setup "$bld/glib" "$src/glib" \
    --buildtype=release --wrap-mode=nodownload -Dtests=false -Dnls=disabled \
    -Dintrospection=disabled -Ddocumentation=false -Dman-pages=disabled \
    -Dsysprof=disabled -Dstrip=true
run_logged gio-build ninja -C "$bld/glib" -j"$jobs" gio/libgio-2.0-0.dll
mkdir -p "$dist/runtimes/gio"
strip --strip-unneeded -o "$dist/runtimes/gio/libgio-2.0-0.dll" "$bld/glib/gio/libgio-2.0-0.dll"
cp "$src/glib/LICENSES/LGPL-2.1-or-later.txt" "$dist/runtimes/gio/"

log_step "准备锁定静态库与 pkg-config 覆盖层"
cp -a "$ucrt"/lib/*.a "$tool/static-libs/"
# 静态依赖快照不能带入工具链自带的 FFmpeg。
for lib in avutil swscale swresample avcodec avformat avfilter avdevice; do
    rm -f "$tool/static-libs/lib$lib.a" "$tool/static-libs/lib$lib.dll.a"
done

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
    # libtool 会按空格拆分 GCC 回报的物理路径，显式传入同一前缀下的链接器。
    LD="$ucrt/bin/ld.exe" CFLAGS="$cflags" CXXFLAGS="$cflags" \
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

log_step "构建 libplacebo 7.420.0"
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
cpp_args = ['-O3', '-pipe', '-march=x86-64-v3', '-mtune=generic', '-ffile-prefix-map=$root_win=/vanta/buildroot', '-ffile-prefix-map=$root=/vanta/buildroot', '-ffile-prefix-map=$ucrt_win=/vanta/toolchain', '-ffile-prefix-map=$ucrt_physical=/vanta/toolchain', '-ffile-prefix-map=/ucrt64=/vanta/toolchain']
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

# MSYS2 也提供同名静态库。明确指定刚生成的归档，防止 Meson
# 选到工具链的旧库。系统库用链接名，避免展开带空格的 MSYS2 目录。
pl_pc="$deps/libplacebo/lib/pkgconfig/libplacebo.pc"
test -s "$deps/libplacebo/lib/libplacebo.a"
pl_libs='-L${libdir} -lplacebo'
pl_exact='${libdir}/libplacebo.a'
while IFS= read -r line; do
    if [[ $line == 'Libs: '* ]]; then
        [[ $line == *"$pl_libs"* ]]
        line=${line/"$pl_libs"/"$pl_exact"}
        for lib in shlwapi version; do
            # Meson 的系统库查询可能返回已展开的物理目录。
            line=${line//"$ucrt_physical/lib/lib$lib.a"/-l$lib}
            line=${line//"$ucrt_win/lib/lib$lib.a"/-l$lib}
        done
    fi
    printf '%s\n' "$line"
done < "$pl_pc" > "$pl_pc.tmp"
grep -Fq "$pl_exact" "$pl_pc.tmp"
mv "$pl_pc.tmp" "$pl_pc"

sdk="$dist/runtimes/ffmpeg/sdk"

# 固定头文件与导入库，避免 pkg-config --static 展开 FFmpeg 的私有依赖。
sdk_win=$(cygpath -m "$sdk")
mkdir -p "$tool/ffmpeg-pc"
for lib in avutil swscale swresample avcodec avformat avfilter avdevice; do
    test -f "$sdk/lib/lib$lib.dll.a"
    test -f "$sdk/include/lib$lib/version.h"
    {
        grep -E '^(Name|Description|Version):' "$sdk/lib/pkgconfig/lib$lib.pc"
        echo "Libs: $sdk_win/lib/lib$lib.dll.a"
        echo "Cflags: -I$sdk_win/include"
    } >"$tool/ffmpeg-pc/lib$lib.pc"
done
cp "$repo/tools/core-build/overlays/runtime-win.c" "$src/mpv/osdep/"
spatial="$repo/tools/core-build/overlays/spatial"
cp "$spatial/ad_orender.c" "$spatial/orender.h" "$src/mpv/audio/decode/"
cp "$spatial/ao_asio.c" "$spatial/ao_asio.h" "$src/mpv/audio/out/"
overlay="$repo/tools/core-build/overlays"
cp "$overlay/av3a/"{ad_av3a.c,av3a_common.c,av3a_common.h,av3a_runtime.h} "$src/mpv/audio/decode/"
cp "$overlay/av3a/demux_av3a.c" "$src/mpv/demux/"
cp "$overlay/av2/"{demux_av2.c,av2_obu.h} "$src/mpv/demux/"
cp "$overlay/av2/"{vd_av2.c,av2_runtime.h} "$src/mpv/video/decode/"
cp "$overlay/mvc/mpv/vd_edge264mvc.c" "$src/mpv/video/decode/"
mkdir -p "$src/mpv/third_party/edge264mvc"
cp -R "$overlay/mvc/vendor/edge264-mvc/." "$src/mpv/third_party/edge264mvc/"
cp "$overlay/av/iamf.inc" "$src/mpv/demux/"
cp "$overlay/vst3/af_vst3.c" "$overlay/vst3/vst3_host.h" "$src/mpv/audio/filter/"
cp "$overlay/tvled/mpv/tvled_mpv.c" "$overlay/tvled/mpv/tvled_mpv.h" \
    "$overlay/tvled/include/tvled_bridge.h" "$src/mpv/video/out/gpu_next/"
log_step "构建 mpv"
printf '%s\n' '0.42.0-dev-gaf4a2cd74-vanta-cb1-hdrsubs-subcache' >"$src/mpv/MPV_VERSION"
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

export PKG_CONFIG_PATH="$tool/ffmpeg-pc:$deps/libplacebo/lib/pkgconfig:$deps/davs2/lib/pkgconfig:$deps/uavs3d/lib/pkgconfig:$deps/libaribcaption/lib/pkgconfig:$deps/subrandr/lib/pkgconfig:$deps/libsixel/lib/pkgconfig:$tool/pkgconfig:$ucrt/lib/pkgconfig"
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
# 安装目录下的静态库必须真正进入 mpv 链接命令，不能退回同名系统库。
grep -Fq "$(cygpath -m "$deps/libplacebo/lib/libplacebo.a")" "$bld/mpv/build.ninja"
run_logged mpv-build ninja -C "$bld/mpv" -j"$jobs"
run_logged mpv-install ninja -C "$bld/mpv" install

log_step "组装核心与运行库"
cp "$deps/mpv/bin/mpv.exe" "$dist/mpv.exe"
cp "$deps/mpv/bin/mpv.com" "$dist/mpv.com"
cp "$deps/mpv/bin/mpv-core.dll" "$dist/"
# 使用与便携播放器相同的 LuaJIT 和 LuaSocket。FFmpeg 依赖由完整运行库提供。
cp -f "$repo/lua51.dll" "$dist/"
mkdir -p "$dist/socket" "$dist/mime"
cp -f "$repo/socket/core.dll" "$dist/socket/core.dll"
cp -f "$repo/mime/core.dll" "$dist/mime/core.dll"

log_step "核心构建完成"
