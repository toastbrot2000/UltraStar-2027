# Building

## Building on Windows

1. Install [MSYS2](https://www.msys2.org/) (UCRT64 environment with toolchain and autotools) and Free Pascal 3.2.4 in `C:\FPC`.
2. Unpack a portable release of UltraStar Deluxe whose library versions match `dists/windows/tasks.sh` and run `dists/windows/use-release-dlls.sh <folder>`.
3. Run `dists/windows/local-build.sh`. The result is `game/ultrastardx.exe`.

Tests: `test/run.sh`, or `make test` after configuring. They need no display and no microphone.

The way of the original, which also builds all libraries, is in [COMPILING.md](COMPILING.md). The build on GitHub is the original's and has not been tried for this fork, it only starts by hand.

## Installer

`installer/wizard/build.sh` builds a setup program with [Inno Setup](https://jrsoftware.org/isinfo.php) 7. What it needs is at the top of the file. It installs for one user, without administrator rights, and never into the folder of another UltraStar.

It contains the game and nothing else. If the player wants them, three free songs are loaded from the [collection of the UltraStar project](https://github.com/UltraStar-Deluxe/songs) and checked with their SHA-256. If that fails, the game is installed anyway. Licenses of everything inside: `installer/wizard/licenses/THIRD-PARTY.txt`.

Releasing a version:
1. Raise `FORK_VERSION` in `src/base/UConfig.pas` and the version in `res/link.rc`. In `res/`, run `windres -O res -i link.rc -o link.res`. Build the game and the installer.
2. Create a GitHub release with the tag `v<version>` and attach `UltraStar-2027-Setup-<version>.exe`. The tag has to contain the source code of exactly this version (GPL).
3. Installed games find it with their next check. They only take a file with `setup` in its name and the SHA-256 that GitHub shows for it.

The older scripts in `installer/` belong to the original and are not used.
