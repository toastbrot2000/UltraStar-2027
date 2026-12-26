#!/bin/bash
# Builds the installer: installer/wizard/build.sh [test]
# Needs the finished game (dists/windows/local-build.sh), Inno Setup 7 and:
#   ISCC        path of ISCC.exe
#   STRIP       strip.exe of MinGW (default: the one of MSYS2 UCRT64)
#   REPO        owner/name on GitHub, where the game looks for updates
# "test" builds a separate program "UltraStar 2027 Test" that cannot touch an installed one.
# Only files that are in git and the listed DLLs go in, never what lies around in game/.
set -e
cd "$(dirname "$0")/../.."
root=$PWD
for v in ISCC REPO; do [ -n "${!v}" ] || { echo "$v is not set, see the top of this file" >&2; exit 1; }; done
version=$(sed -n "s/.*FORK_VERSION = '\([0-9.]*\)'.*/\1/p" src/base/UConfig.pas)
grep -q "\"ProductVersion\", \"$version\"" res/link.rc || { echo "res/link.rc has another version, see docs/building.md" >&2; exit 1; }
stage=$root/build/installer/stage; out=$root/build/installer
rm -rf "$stage"; mkdir -p "$stage/game/licenses"

git ls-files -z game | xargs -0 cp --parents -t "$stage"
cp game/ultrastardx.exe "$stage/game/"
"${STRIP:-/c/msys64/ucrt64/bin/strip.exe}" --strip-debug "$stage/game/ultrastardx.exe" # it names the folder it was built in
for d in SDL2 SDL2_image avcodec-63 avformat-63 avutil-61 libdav1d libfreetype libgcc_s_seh-1 libjpeg-62 libpng16 \
	libsharpyuv libtiff libwebp libwinpthread-1 libz-1 sqlite3 swresample-7 swscale-10; do cp "game/$d.dll" "$stage/game/"; done
rm -f "$stage"/game/LICENSE.{glew,opengl32_,portaudio}.txt # not used any more
mv "$stage"/game/LICENSE.* "$stage/game/README.ijg" "$stage/game/licenses/"
cp installer/wizard/licenses/* docs/ASSETS.md COPYRIGHT.txt "$stage/game/licenses/"
cp LICENSE "$stage/game/licenses/LICENSE.txt"

# nothing personal: names of this computer and its user, logins, own servers
bad=$(grep -rlaiE "C:.Users.[a-z]|/c/Users/|/home/[a-z]|${USERNAME:-nobody}|workers\.dev|BEGIN [A-Z ]*PRIVATE KEY${FORBIDDEN:+|$FORBIDDEN}" "$stage" || true)
[ -z "$bad" ] || { echo "Personal data in:" >&2; echo "$bad" >&2; exit 1; }
[ -z "$(find "$stage" -iname "config.ini" -o -iname "*.db" -o -iname "*.log" -o -iname "credentials.json" -o -iname "*.mp3" -o -iname "*.mp4")" ] || { echo "Files that must not be in" >&2; exit 1; }

w() { cygpath -w "$1"; }
flags=("/DVersion=$version" "/DRepo=$REPO" "/DStage=$(w "$stage")" "/DOut=$(w "$out")" "/Qp")
[ "$1" = test ] && flags+=("/DTest")
export MSYS2_ARG_CONV_EXCL='*'
"$ISCC" "${flags[@]}" "$(w installer/wizard/setup.iss)"
cd "$out"; sha256sum "UltraStar-2027-Setup-$version.exe"
