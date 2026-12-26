#!/bin/bash
# Build the game in MSYS2 UCRT64: dists/windows/local-build.sh [make target]
set -e
cd "$(dirname "$0")/../.."
v=3.2.4
export PATH="$PATH:/c/FPC/$v/bin/i386-win32"
export FPCCFG=/c/FPC/$v/bin/i386-win32/fpc.cfg FPCDIR=/c/FPC/$v FPCMAKE=/c/FPC/$v/bin/i386-win32/fpcmake
if [ ! -f config.status ]; then
	export PKG_CONFIG_PATH=$PWD/dists/windows/prefix/release/lib/pkgconfig
	./autogen.sh
	./configure
fi
make -C src "$@"
