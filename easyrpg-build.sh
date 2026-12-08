#!/bin/sh
# Builds the EasyRPG Player libretro core and everything it needs, for one target:
#   build.sh macos | sim | dev
# Output: out/<target>/RPG2kCore (a dylib holding the libretro entry points), plus the static libraries.
set -e
T=$1
W=$HOME/Library/Developer/APKNovel-work/easyrpg
S=$W/src
O=$W/out/$T
B=$W/build/$T
mkdir -p "$O/lib" "$O/include" "$B"
case $T in
  macos) SDK=macosx; TARGET=arm64-apple-macos14.0
         CM="-DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0";;
  sim)   SDK=iphonesimulator; TARGET=arm64-apple-ios18.0-simulator
         CM="-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphonesimulator -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0";;
  dev)   SDK=iphoneos; TARGET=arm64-apple-ios18.0
         CM="-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0";;
  *) echo "usage: build.sh macos|sim|dev"; exit 1;;
esac
SYSROOT=$(xcrun --sdk $SDK --show-sdk-path)
CLANG=$(xcrun -f clang)
CLANGXX=$(xcrun -f clang++)
export PKG_CONFIG_LIBDIR="$O/lib/pkgconfig"
export PKG_CONFIG_PATH="$O/lib/pkgconfig"
COMMON="-G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
 -DCMAKE_INSTALL_PREFIX=$O -DCMAKE_PREFIX_PATH=$O -DCMAKE_FIND_ROOT_PATH=$O \
 -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH"
step() { echo "== $T: $1"; }

if [ ! -f "$O/lib/libinih.a" ]; then
  step inih
  mkdir -p "$B/inih"
  $CLANG -target $TARGET -isysroot "$SYSROOT" -O2 -fPIC -c "$S/inih-r58/ini.c" -o "$B/inih/ini.o"
  xcrun libtool -static -o "$O/lib/libinih.a" "$B/inih/ini.o"
  cp "$S/inih-r58/ini.h" "$O/include/"
fi

if [ ! -f "$O/lib/libfmt.a" ]; then
  step fmt
  cmake -S "$S/fmt-10.2.1" -B "$B/fmt" $COMMON $CM -DFMT_TEST=OFF -DFMT_DOC=OFF > "$B/fmt.log"
  ninja -C "$B/fmt" install >> "$B/fmt.log"
fi

if [ ! -f "$O/lib/libpng16.a" ] && [ ! -f "$O/lib/libpng.a" ]; then
  step libpng
  cmake -S "$S/libpng-1.6.44" -B "$B/png" $COMMON $CM -DPNG_SHARED=OFF -DPNG_STATIC=ON -DPNG_TESTS=OFF -DPNG_TOOLS=OFF -DPNG_FRAMEWORK=OFF > "$B/png.log"
  ninja -C "$B/png" install >> "$B/png.log"
fi

if [ ! -f "$O/lib/libpixman-1.a" ]; then
  step pixman
  CROSS=""
  if [ "$T" != macos ]; then
    cat > "$B/cross.ini" <<EOF
[binaries]
c = ['$CLANG', '-target', '$TARGET', '-isysroot', '$SYSROOT']
cpp = ['$CLANGXX', '-target', '$TARGET', '-isysroot', '$SYSROOT']
ar = 'ar'
strip = 'strip'
pkg-config = 'pkg-config'
[host_machine]
system = 'darwin'
cpu_family = 'aarch64'
cpu = 'arm64'
endian = 'little'
EOF
    CROSS="--cross-file $B/cross.ini"
  fi
  rm -rf "$B/pixman"
  meson setup "$B/pixman" "$S/pixman-0.42.2" $CROSS --prefix="$O" --libdir=lib --buildtype=release -Ddefault_library=static -Db_staticpic=true \
    -Dtests=disabled -Dgtk=disabled -Dlibpng=disabled -Dopenmp=disabled -Da64-neon=disabled -Dneon=disabled -Darm-simd=disabled \
    -Diwmmxt=disabled -Dmmx=disabled -Dsse2=disabled -Dssse3=disabled -Dvmx=disabled -Dmips-dspr2=disabled -Dloongson-mmi=disabled \
    -Dtimers=false -Dgnuplot=false > "$B/pixman.log"
  ninja -C "$B/pixman" install >> "$B/pixman.log"
fi

if [ ! -f "$O/lib/liblcf.a" ]; then
  step liblcf
  cmake -S "$S/liblcf-0.8.1" -B "$B/lcf" $COMMON $CM -DLIBLCF_WITH_ICU=ON -DPOCKET_ICU_SHIM="$W/pocket/icu-shim" -DLIBLCF_WITH_XML=OFF \
    -DLIBLCF_WITH_INI=ON -DLIBLCF_ENABLE_TOOLS=OFF -DLIBLCF_ENABLE_TESTS=OFF -DLIBLCF_ENABLE_INSTALL=ON -DLIBLCF_UPDATE_MIMEDB=OFF \
    -DINIH_INCLUDE_DIR="$O/include" -DINIH_LIBRARY="$O/lib/libinih.a" > "$B/lcf.log"
  ninja -C "$B/lcf" install >> "$B/lcf.log"
  # The system ICU is linked directly (-licucore): the installed config must not go looking for an ICU package.
  sed -i '' 's/find_dependency(ICU COMPONENTS i18n uc data REQUIRED)/# ICU: the system libicucore, linked directly/' "$O/lib/cmake/liblcf/liblcf-config.cmake"
fi

# MP3 and Ogg Vorbis: the iOS builds made for mkxp-z (RPG Maker XP) are reused; the Mac test build goes without.
CODECS="-DPLAYER_WITH_MPG123=OFF -DPLAYER_WITH_OGGVORBIS=OFF"
CODEC_LIBS=""
if [ "$T" != macos ]; then
  M=$HOME/Library/Developer/APKNovel-work/rgss/mkxp-z
  MB=$M/build-ios-$T/subprojects
  mkdir -p "$O/include/ogg" "$O/include/vorbis"
  cp "$M/subprojects/mpg123/src/include/mpg123.h" "$M/subprojects/mpg123/src/include/fmt123.h" "$O/include/"
  cp "$M"/subprojects/ogg/include/ogg/ogg.h "$M"/subprojects/ogg/include/ogg/os_types.h "$MB/ogg/__CMake_build/include/ogg/config_types.h" "$O/include/ogg/"
  cp "$M"/subprojects/vorbis/include/vorbis/*.h "$O/include/vorbis/"
  # mkxp-z's copy reaches ogg by a path inside its own tree.
  sed -i '' -E 's#["<]\.\./ogg/include/ogg/([a-z_]+\.h)[">]#<ogg/\1>#' "$O"/include/vorbis/*.h "$O"/include/ogg/*.h
  cp "$MB/mpg123/liblibmpg123.a" "$O/lib/libmpg123.a"
  cp "$MB/mpg123/libcompat.a" "$O/lib/libmpg123compat.a"
  cp "$MB/ogg/libogg.a" "$O/lib/libogg.a"
  cp "$MB/vorbis/libvorbis.a" "$O/lib/libvorbis.a"
  cp "$MB/vorbis/libvorbisfile.a" "$O/lib/libvorbisfile.a"
  CODECS="-DPLAYER_WITH_MPG123=ON -DPLAYER_WITH_OGGVORBIS=ON"
  $CLANG -target $TARGET -isysroot "$SYSROOT" -O2 -fPIC -c "$W/pocket/mpg123_log.c" -o "$B/mpg123_log.o"
  CODEC_LIBS="$B/mpg123_log.o $O/lib/libmpg123.a $O/lib/libmpg123compat.a $O/lib/libvorbisfile.a $O/lib/libvorbis.a $O/lib/libogg.a"
fi

step player
cmake -S "$S/easyrpg-player-0.8.1.1" -B "$B/player" $COMMON $CM -DPLAYER_TARGET_PLATFORM=libretro \
  -DPLAYER_WITH_FREETYPE=OFF -DPLAYER_WITH_HARFBUZZ=OFF -DPLAYER_WITH_LHASA=OFF -DPLAYER_WITH_NLOHMANN_JSON=OFF \
  $CODECS -DPLAYER_WITH_LIBSNDFILE=OFF -DPLAYER_WITH_OPUS=OFF \
  -DPLAYER_WITH_WILDMIDI=OFF -DPLAYER_WITH_FLUIDSYNTH=OFF -DPLAYER_WITH_FLUIDLITE=OFF -DPLAYER_WITH_XMP=OFF \
  -DPLAYER_WITH_SPEEXDSP=OFF -DPLAYER_WITH_SAMPLERATE=OFF -DPLAYER_WITH_NATIVE_MIDI=OFF -DPLAYER_ENABLE_TESTS=OFF \
  -DINIH_INCLUDE_DIR="$O/include" -DINIH_LIBRARY="$O/lib/libinih.a" > "$B/player.log"
ninja -C "$B/player" easyrpg_libretro >> "$B/player.log"

step link
# The ICU functions an app may not take from the system, answered by Apple's public APIs (pocket_icu.m).
$CLANG -target $TARGET -isysroot "$SYSROOT" -O2 -fPIC -fobjc-arc -I"$W/pocket/icu-shim" -c "$W/pocket/icu-shim/pocket_icu.m" -o "$B/pocket_icu.o"
LIBS=$(find "$B/player" -name "*.a" | grep -v "easyrpg_libretro" | tr '\n' ' ')
CORE=$(find "$B/player" -name "easyrpg_libretro*.a" | head -1)
$CLANGXX -target $TARGET -isysroot "$SYSROOT" -dynamiclib -o "$O/RPG2kCore" \
  -install_name @rpath/RPG2kCore.framework/RPG2kCore \
  -Wl,-force_load,"$CORE" $LIBS "$B/pocket_icu.o" \
  "$O/lib/liblcf.a" "$O/lib/libinih.a" "$O/lib/libfmt.a" "$O/lib/libpixman-1.a" $(ls "$O"/lib/libpng16.a "$O"/lib/libpng.a 2>/dev/null | head -1) $CODEC_LIBS \
  -lz -licucore -liconv -framework Foundation -framework CoreFoundation -Wl,-exported_symbol,'_retro_*' -Wl,-dead_strip
ls -l "$O/RPG2kCore"
