# Building

## Building on Windows

1. Install [MSYS2](https://www.msys2.org/) (UCRT64 environment with toolchain and autotools) and Free Pascal 3.2.4 in `C:\FPC`.
2. Unpack a portable release of UltraStar Deluxe whose library versions match `dists/windows/tasks.sh` and run `dists/windows/use-release-dlls.sh <folder>`.
3. Run `dists/windows/local-build.sh`. The result is `game/ultrastardx.exe`.

Tests: `test/run.sh`, or `make test` after configuring. They need no display and no microphone.

## Building on Linux

On Ubuntu 24.04:

```sh
sudo apt-get install fpc autoconf automake pkg-config make libsdl2-dev libsdl2-image-dev \
  libfreetype-dev libsqlite3-dev libavcodec-dev libavformat-dev libavutil-dev libswscale-dev libswresample-dev
./autogen.sh && ./configure && make
game/ultrastardx
```

`test/smoke.sh` starts the built game once without a window (it needs `xvfb-run` when there is no display) and quits. Nobody has played it on Linux yet.

The way of the original, which also builds all libraries, is in [COMPILING.md](COMPILING.md).

## Checks on GitHub

Every push to any branch and every pull request is built and tested, unless it only changes documentation.

- [linux.yml](../.github/workflows/linux.yml): the build on Ubuntu, the unit tests, the tests of the relay and the start without a window.
- [windows.yml](../.github/workflows/windows.yml): the libraries, the game, the unit tests and the installer. It then installs the game and starts it once from there. The installer is at the bottom of the page of the run for 14 days (GitHub login needed). It has the version number of the last release, so it is for trying things out, not for passing on.
- [release.yml](../.github/workflows/release.yml): prepares a release from a tag, see below.
- [main.yml](../.github/workflows/main.yml): the original's packages for macOS and Linux. It only starts by hand and has not been tried for this fork.

The compiler, Inno Setup and the libraries are fixed versions with checksums, at the top of `windows.yml` and in `dists/windows/tasks.sh`.

## Installer

`installer/wizard/build.sh` builds a setup program with [Inno Setup](https://jrsoftware.org/isinfo.php) 7. What it needs is at the top of the file. It installs for one user, without administrator rights, and never into the folder of another UltraStar.

It contains the game and nothing else. If the player wants them, three free songs are loaded from the [collection of the UltraStar project](https://github.com/UltraStar-Deluxe/songs) and checked with their SHA-256. If that fails, the game is installed anyway. Licenses of everything inside: `installer/wizard/licenses/THIRD-PARTY.txt`.

Releasing a version:
1. Raise `FORK_VERSION` in `src/base/UConfig.pas` and the version in `res/link.rc`. In `res/`, run `windres -O res -i link.rc -o link.res`. Push that to `main`.
2. Push the tag `v<version>` on that commit. GitHub builds and tests it and creates a draft release with `UltraStar-2027-Setup-<version>.exe`. Try that installer, write the text and publish the draft by hand. The tag has to contain the source code of exactly this version (GPL).
3. Installed games find it with their next check. They only take a file with `setup` in its name and the SHA-256 that GitHub shows for it.
