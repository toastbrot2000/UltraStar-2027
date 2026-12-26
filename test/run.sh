#!/bin/sh
# Builds and runs the unit tests. Needs only the compiler (fpc).
cd "$(dirname "$0")/.." || exit 1
mkdir -p build/unit-tests
TARGET=""
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) TARGET="-Px86_64" ;; esac
# everything of src/lib that the compiler does not have itself, of FFmpeg only the newest version
LIBS=""
for d in $(find src/lib -name "*.pas" ! -path "*ffmpeg*" ! -path "*ctypes*" | xargs -n1 dirname | sort -u); do LIBS="$LIBS -Fu$d"; done
LIBS="$LIBS -Fu$(ls -d src/lib/ffmpeg* | sort -V | tail -1)"
${PPC:-fpc} $TARGET $LIBS -Si -Sg- -Sc- -gl -Ciro -v0ew -Fusrc -Fusrc/base -Fusrc/menu -Fusrc/media -Fusrc/screens \
  -Fusrc/screens/controllers -Fusrc/screens/views -Fusrc/ui -Fisrc -Futest/unit -Flgame -FUbuild/unit-tests \
  -obuild/unit-tests/unit-tests.exe test/unit/UnitTests.lpr > build/unit-tests/build.log 2>&1 || {
    grep -E "Error|Fatal" build/unit-tests/build.log; exit 1; }
PATH="$PWD/game:$PATH" build/unit-tests/unit-tests.exe "$@"
