#!/bin/sh
# Prepare a Windows build without compiling the libraries:
# takes the DLLs from an unpacked official portable release whose versions
# match dists/windows/tasks.sh, and writes the pkg-config files that
# ./configure needs to learn their versions.
# Usage: dists/windows/use-release-dlls.sh <unpacked portable release>
set -e
rel=$1
root=$(cd "$(dirname "$0")/../.." && pwd)
pre=$root/dists/windows/prefix/release
[ -f "$rel/avcodec-63.dll" ] || { echo "Not a matching release: $rel" >&2; exit 1; }
mkdir -p "$pre/lib/pkgconfig"
for f in "$rel"/*.dll; do
	case $(basename "$f") in
		bass.dll|lua55.dll|projectM-4.dll|libopencv_*.dll|opencvwrapper.dll|libstdc++-6.dll) ;; # not used
		*) cp -f "$f" "$root/game/" ;;
	esac
done
pc() { printf 'Name: %s\nDescription: prebuilt\nVersion: %s\nLibs: %s\nCflags: %s\n' "$1" "$2" "$3" "$4" > "$pre/lib/pkgconfig/$1.pc"; }
pc sdl2 2.32.10
pc SDL2_image 2.8.12
pc freetype2 26.0.0
pc sqlite3 3.53.1
pc libavutil 61.1.102
pc libswresample 7.1.102
pc libavcodec 63.1.102
pc libavformat 63.1.102
pc libswscale 10.1.102
echo "$pre/lib/pkgconfig"
