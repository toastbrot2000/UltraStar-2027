#!/bin/sh
# Builds and runs the unit tests. Needs only the compiler (fpc).
cd "$(dirname "$0")/.." || exit 1
mkdir -p build/unit-tests
TARGET=""
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) TARGET="-Px86_64" ;; esac
# everything of src/lib that the compiler does not have itself, of FFmpeg one version
LIBS=""
for d in $(find src/lib -name "*.pas" ! -path "*ffmpeg*" ! -path "*ctypes*" | xargs -n1 dirname | sort -u); do LIBS="$LIBS -Fu$d"; done
# FFmpeg headers: FFMPEG_VERSION (like 6.0), else the installed libavformat, else the newest
if [ -z "$FFMPEG_VERSION" ] && [ -z "$TARGET" ] && command -v pkg-config >/dev/null 2>&1 && pkg-config --exists libavformat; then
  case "$(pkg-config --modversion libavformat | cut -d. -f1)" in
    58) FFMPEG_VERSION=4.0 ;; 59) FFMPEG_VERSION=5.0 ;; 60) FFMPEG_VERSION=6.0 ;;
    61) FFMPEG_VERSION=7.0 ;; 62) FFMPEG_VERSION=8.0 ;; 63) FFMPEG_VERSION=9.0 ;;
  esac
fi
if [ -n "$FFMPEG_VERSION" ]; then FF=src/lib/ffmpeg-$FFMPEG_VERSION; else FF=$(ls -d src/lib/ffmpeg* | sort -V | tail -1); fi
LIBS="$LIBS -Fu$FF"
${PPC:-fpc} $TARGET $LIBS -Si -Sg- -Sc- -gl -Ciro -v0ew -Fusrc -Fusrc/base -Fusrc/menu -Fusrc/media -Fusrc/screens \
  -Fusrc/screens/controllers -Fusrc/screens/views -Fusrc/ui -Fisrc -Futest/unit -Flgame -FUbuild/unit-tests \
  -obuild/unit-tests/unit-tests.exe test/unit/UnitTests.lpr > build/unit-tests/build.log 2>&1 || {
    grep -E "Error|Fatal" build/unit-tests/build.log; exit 1; }
PATH="$PWD/game:$PATH" build/unit-tests/unit-tests.exe "$@" > build/unit-tests/result.txt 2>&1
CODE=$?
cat build/unit-tests/result.txt
[ "$CODE" -eq 0 ] || exit "$CODE"
# the runner ends with 0 even when tests fail, so the summary decides
if grep -q "^Number of run tests" build/unit-tests/result.txt; then
  grep -q "^Number of errors: *0$" build/unit-tests/result.txt && grep -q "^Number of failures: *0$" build/unit-tests/result.txt || exit 1
fi
