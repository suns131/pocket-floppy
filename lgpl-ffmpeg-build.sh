#!/bin/sh
# FFmpeg (LGPL-2.1+, no --enable-gpl/nonfree/version3) for 口袋软盘's own media work:
# PocketMedia.framework (turns sounds and movies iOS cannot play into AAC / H.264) and
# ShioriKrkr (KiriKiri's movies). Decoders only: everything is re-encoded by Apple's encoders.
# Usage: ./build.sh sim|dev   -> out/<slice>/{include,lib}
set -eu
cd "$(dirname "$0")"
ROOT=$PWD
SRC=$ROOT/src
slice=$1
case $slice in
  sim) sdk=iphonesimulator; minflag="-mios-simulator-version-min=18.0" ;;
  dev) sdk=iphoneos; minflag="-miphoneos-version-min=18.0" ;;
  *) echo "sim or dev"; exit 1 ;;
esac
dir=$ROOT/work/$slice
rm -rf "$dir"; mkdir -p "$dir"
sysroot=$(xcrun --sdk $sdk --show-sdk-path)
cc=$(xcrun --sdk $sdk --find clang)
cd "$dir"
"$SRC/configure" --prefix=/usr/local \
  --disable-everything --disable-autodetect --disable-programs --disable-doc --disable-network \
  --disable-avdevice --disable-avfilter --disable-pixelutils --disable-debug \
  --enable-swscale --enable-swresample \
  --enable-static --disable-shared --enable-pic --enable-cross-compile --target-os=darwin --arch=aarch64 \
  --sysroot="$sysroot" --cc="$cc" --extra-cflags="-arch arm64 $minflag" --extra-ldflags="-arch arm64 $minflag" \
  --enable-protocol=file \
  --enable-demuxer=asf,mpegps,mpegvideo,mpegts,mov,ogg,matroska,avi,flv,wav,mp3,flac,aac,m4v,h264,ivf,au,aiff,caf \
  --enable-decoder=wmv1,wmv2,wmv3,vc1,wmav1,wmav2,wmapro,wmalossless,mpeg1video,mpeg2video,mpeg4,msmpeg4v1,msmpeg4v2,msmpeg4v3,h263,flv,h264,mjpeg,cinepak,theora,vp3,vp6,vp6f,vp8,vp9,aac,mp1,mp2,mp3,vorbis,opus,flac,alac,pcm_s16le,pcm_s16be,pcm_u8,pcm_s24le,pcm_s32le,pcm_f32le,pcm_mulaw,pcm_alaw,adpcm_ms,adpcm_ima_wav,gsm_ms \
  --enable-parser=mpegvideo,mpegaudio,mpeg4video,h264,aac,vorbis,opus,flac,vp3,vp8,vp9 \
  > configure.log 2>&1
make -j"$(sysctl -n hw.ncpu)" > make.log 2>&1
make install DESTDIR="$dir/stage" > install.log 2>&1
rm -rf "$ROOT/out/$slice"; mkdir -p "$ROOT/out/$slice"
mv "$dir/stage/usr/local/include" "$ROOT/out/$slice/include"
mkdir -p "$ROOT/out/$slice/lib"
libtool -static -o "$ROOT/out/$slice/lib/libffmpeg.a" "$dir/stage/usr/local/lib/libavformat.a" "$dir/stage/usr/local/lib/libavcodec.a" \
  "$dir/stage/usr/local/lib/libswscale.a" "$dir/stage/usr/local/lib/libswresample.a" "$dir/stage/usr/local/lib/libavutil.a" 2>/dev/null
echo "built $slice"
