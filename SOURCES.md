# 开源组件与源码 · Open-source components and source

更新：2026-12-09（下午补 ArtemisKit 的 Interpreter.swift）。口袋软盘用到下面这些开源引擎。按各自授权的要求，这里公开口袋软盘对它们做的全部改动，以及重新构建所需的脚本。
Updated 2026-12-09. Pocket Floppy uses the open-source engines below. As their licences require, every change Pocket Floppy makes to them is published here, with the scripts used to build them.

## 改过的组件 · Components with changes

| 组件 Component | 授权 Licence | 上游 Upstream | 口袋软盘的改动 Changes |
|---|---|---|---|
| mkxp-z (RPG Maker XP / VX / VX Ace) | GPL 2.0 or later | https://github.com/white-axe/mkxp-z, branch `libretro`, commit `650cb08` | [mkxp-z-pocket.patch](mkxp-z-pocket.patch) (`git apply` on `650cb08`) |
| EasyRPG Player 0.8.1.1 (RPG Maker 2000 / 2003) | GPL 3.0 | https://easyrpg.org, release tarball `easyrpg-player-0.8.1.1` | [easyrpg-save-path.patch](easyrpg-save-path.patch) and the `easyrpg-*` files (see below) |
| liblcf 0.8.1 | MIT | https://easyrpg.org, release tarball `liblcf-0.8.1` | [liblcf-system-icu.patch](liblcf-system-icu.patch) |
| ONScripter-jh (NScripter) | GPL 2.0 or later | https://github.com/jh10001/ONScripter-jh, branch `master` (2022-08) | [onscripter-pocket.patch](onscripter-pocket.patch) and the `onscripter-*` files (see below) |
| KiriKit / krkr2 / krkrsdl3 plugins (KiriKiri) | MPL 2.0 (krkr2 parts: their own licences) | https://github.com/OWCramer/KiriKit, commit `c1393f7` | [KiriKit-pocket.patch](KiriKit-pocket.patch) (`git apply` on `c1393f7`) |
| ArtemisKit (Artemis Engine) | MPL 2.0 | https://github.com/OWCramer/ArtemisKit, commit `2c626b3` | [ArtemisKit-Package.swift](ArtemisKit-Package.swift) (its `Package.swift`), [ArtemisKit-Interpreter.swift](ArtemisKit-Interpreter.swift) (the whole changed `Sources/ArtemisKit/Interpreter.swift`), [ArtemisKit-POCKET.md](ArtemisKit-POCKET.md) |
| Shiori's Artemis screen | MPL 2.0 | https://github.com/OWCramer/shiori, `App/Sources/Engines` | the whole changed files: [shiori-ArtemisAudio.swift](shiori-ArtemisAudio.swift), [shiori-ArtemisAudioEngine.swift](shiori-ArtemisAudioEngine.swift), [shiori-ArtemisGameController.swift](shiori-ArtemisGameController.swift) |
| CatSystemKit (E-mote renderer) | MPL 2.0 | https://github.com/OWCramer/CatSystemKit | used as built into KiriKit; changes, if any, are in the KiriKit patch |

## 文件名对照 · File names

这里的文件都放在同一层，文件名前缀代表它在构建时的位置：
All files sit at the top level; the prefix tells where each belongs in the build:

- `onscripter-X` → ONScripter build's `pocket/X` (`onscripter-ons_host.*` are the app's side)
- `easyrpg-build.sh`, `easyrpg-mkfw.sh`, `easyrpg-mpg123_log.c` → `pocket/` of the EasyRPG build; `easyrpg-icu-shim-pocket_icu.m` → `pocket/icu-shim/pocket_icu.m`; `easyrpg-icu-shim-unicode-X.h` → `pocket/icu-shim/unicode/X.h` (stand-ins for the ICU calls Apple does not let an app make)
- `shiori-X.swift` → the whole changed Shiori file; `ArtemisKit-Package.swift` → ArtemisKit's `Package.swift`; `ArtemisKit-Interpreter.swift` → `Sources/ArtemisKit/Interpreter.swift`
- `lgpl-ffmpeg-build.sh`, `lgpl-pocketmedia-build.sh` → FFmpeg and the media framework built on it

## LGPL 组件与重新链接 · LGPL components and relinking

FFmpeg（构建时没有 `--enable-gpl`、`--enable-nonfree`、`--enable-version3`，是 LGPL 2.1 或以后版本）、FriBidi、pygame_sdl2、FluidSynth（在 mkxp-z 里）、SeaBIOS 以静态方式链接在 App 里。构建脚本是 `lgpl-*.sh`。
FFmpeg (built without `--enable-gpl`, `--enable-nonfree` or `--enable-version3`, so LGPL 2.1 or later), FriBidi, pygame_sdl2, FluidSynth (inside mkxp-z) and SeaBIOS are linked into the app statically. The build scripts are the `lgpl-*.sh` files.

需要用自己改过的 LGPL 库重新链接口袋软盘的人，可以在 [Issues](../../issues) 里索取对应版本的目标文件（object files），我们会免费提供。
Anyone who wants to relink Pocket Floppy with their own modified version of an LGPL library can ask in [Issues](../../issues) for the matching object files; we provide them free of charge.

## 模拟 PC 里的 Alpine Linux 映像 · The Alpine Linux image in the PC emulator

App 自带一份 Alpine Linux 3.21（x86）映像，里面有 Linux 内核、BusyBox（GPL 2）、Wine（LGPL 2.1）等。它们没有改动，源码见 https://pkgs.alpinelinux.org 与 https://git.alpinelinux.org/aports （3.21 分支）。
The app carries an Alpine Linux 3.21 (x86) image containing the Linux kernel, BusyBox (GPL 2), Wine (LGPL 2.1) and other packages, unmodified; their sources are at https://pkgs.alpinelinux.org and https://git.alpinelinux.org/aports (branch 3.21).

书面承诺：自口袋软盘最后一次发布这个映像起三年内，任何人都可以在 [Issues](../../issues) 里索取映像中每个 GPL、LGPL 程序对应版本的完整源代码，我们以不超过实际成本的方式提供（通常是免费下载）。
Written offer: for three years after Pocket Floppy last distributes this image, anyone may ask in [Issues](../../issues) for the complete corresponding source of every GPL or LGPL program in it; we provide it at no more than the cost of providing it (normally a free download).

## 其他组件 · Other components

Ren'Py (MIT, with LGPL parts), Python (PSF), SDL2, SDL2_ttf, SDL2_mixer (zlib), FreeType (FTL), HarfBuzz, libpng, libjpeg-turbo, libwebp, zlib, MetalANGLE (BSD), libarchive (BSD), UnRAR (unRAR licence), Lua 5.1 (MIT), libogg, libtheora (BSD), pl_mpeg (MIT), inkjs (MIT), PixiJS 4.8.9 (MIT), crunch (zlib), Ruffle (MIT / Apache 2.0), Ruby (Ruby licence), Godot web engines (MIT), love.js (MIT), LÖVE (zlib), v86 (BSD 2-Clause), fmt, pixman (MIT), inih (BSD), stb_image / stb_vorbis / minimp3 / dr_flac (public domain / MIT), Source Han Sans (OFL), WenQuanYi Micro Hei (Apache 2.0).

这些组件未经修改，源码见各自的官方发布。
These are used unmodified; their sources are their own official releases.

需要某个组件对应版本的完整源码或构建方法，请在 [Issues](../../issues) 里提出。
For the complete corresponding source or build steps of any component, ask in [Issues](../../issues).
