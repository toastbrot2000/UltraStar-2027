#
# ultrastardx configure.ac script
#
# by UltraStar Deluxe Team
#
# Execute "autogen.sh" or "make reconf"
# to create the configure script.
#
# Helper macros have been separated to
#   ax_extract_version.m4 (AX_EXTRACT_VERSION)
#   pkg_config_utils.m4   (PKG_VALUE, PKG_VERSION, PKG_HAVE)
#

# Require autoconf >= 2.61
AC_PREREQ(2.61)

# Init autoconf
AC_INIT([ultrastardx],
        m4_esyscmd_s([cat VERSION]),
        [https://github.com/UltraStar-Deluxe/USDX/issues/])
# specify the website here
PACKAGE_WEBSITE="http://usdx.eu/"
AC_SUBST(PACKAGE_WEBSITE)
# specify the Discord channel here
PACKAGE_DISCORD="https://discord.gg/qfS2b7VwDG"
AC_SUBST(PACKAGE_DISCORD)

AC_CONFIG_MACRO_DIR([dists/autogen/m4])
# Specify a source-file so autoconf can check if the source-dir exists
AC_CONFIG_SRCDIR(src/ultrastardx.dpr)

# Set the path to install-sh
AC_CONFIG_AUX_DIR(dists/autogen)

# show features and packages in one list
AC_PRESERVE_HELP_ORDER

# -----------------------------------------
# find tools
# -----------------------------------------

# options for make command
AC_PROG_MAKE_SET
# find a program for recursive dir creation
AC_PROG_MKDIR_P
# find the best install tool
AC_PROG_INSTALL
# some other useful tools
#AC_PROG_AWK
AC_PROG_SED
AC_PROG_GREP
#AC_PROG_EGREP

# -----------------------------------------
# macro declarations
# -----------------------------------------

# AC_SUBST_DEFINE(DEFINE_SUFFIX, IS_DEFINED)
# used to enable/disable pascal defines
AC_DEFUN([AC_SUBST_DEFINE],
[
    if [[ x$2 = xyes ]]; then
        DEFINE_[$1]=DEFINE
    else
	DEFINE_[$1]=UNDEF
    fi
    AC_SUBST(DEFINE_[$1])
])

# -----------------------------------------
# define switches
# -----------------------------------------

AC_CANONICAL_HOST

case "$host_os" in
  *mingw* | *cygwin* | *msys*)
    is_windows=yes
    ;;
  *)
    is_windows=no
    ;;
esac

# print library options header
AC_ARG_WITH([cfg-dummy1], [
External Libraries:])

# add portaudio option
AC_ARG_WITH([portaudio],
    [AS_HELP_STRING([--with-portaudio],
      [enable audio capture with PortAudio (Mac/Linux only) @<:@default=check@:>@])],
    [with_portaudio=$withval], [with_portaudio="check"])

if [[ x$is_windows == xyes ]]; then
    if [[ x$with_portaudio != xcheck ]]; then
        AC_MSG_ERROR([PortAudio option not available on Windows])
    fi
    with_portaudio=no
fi

# print misc options header
AC_ARG_WITH([cfg-dummy2], [
Development options:])

# add DEPRECATED global and local options
AC_ARG_ENABLE(global, [AS_HELP_STRING([--enable-global], [(DEPRECATED, DO NOT USE]))])
AC_ARG_ENABLE(local, [AS_HELP_STRING([--enable-local], [(DEPRECATED, DO NOT USE]))])

if [[ x$enable_global != x -o x$enable_local != x ]]; then
   AC_MSG_NOTICE([

!!! NOTE: --enable-global and --enable-local are deprecated:
!!! - global build: just type "make" and "make install"
!!! - local  build: just type "make" and start "game/ultrastardx"
])
   sleep 2
fi

AC_ARG_ENABLE(debug,
  [AS_HELP_STRING([--enable-debug],
    [Enable debug build @<:@default=no@:>@])],
  [test $enableval = "yes" && ENABLE_DEBUG="yes"], [])
AC_SUBST(ENABLE_DEBUG)

AC_ARG_ENABLE(flatpak,
  [AS_HELP_STRING([--enable-flatpak], [Enable functionality needed to build a flatpak (Linux only)])],
  [test $enableval = "yes" && ENABLE_FLATPAK="yes"], []
)

# -----------------------------------------
# check for compilers
# -----------------------------------------

# find and test the freepascal compiler
# sets PFLAGS, FPC_VERSION, FPC_DEBUG, etc.
AC_PROG_FPC

if [[ "$FPC_VERSION_MAJOR" -lt 3 ]]; then
   AC_MSG_ERROR([
!!! fpc (the free Pascal compiler) is required in at least
!!! version 3.0.0, but only version $FPC_VERSION was found.
!!! Please install a newer fpc version.
]) 
fi

# find and test the C compiler (for C-libs)
AC_PROG_CC
AC_LANG([C])

# find pkg-config
PKG_PROG_PKG_CONFIG()
if [[ x$PKG_CONFIG = x ]]; then
   AC_MSG_ERROR([
!!! pkg-config was not found on your system. 
!!! It is needed to determine the versions of your libraries.
!!! Install it and try again.])
fi


# -----------------------------------------
# check for OS
# -----------------------------------------

if test x$FPC_PLATFORM = xdarwin; then
    AC_MACOS_VERSION
    
    if command -v brew >/dev/null 2>&1; then
        MACOS_PACKAGING="brew"
        MACOS_PACKAGING_LIBDIR="$(brew --prefix)/lib"
    else
        MACOS_PACKAGING="none"
        MACOS_PACKAGING_LIBDIR="/usr/local/lib"
        
        AC_MSG_WARN([
!!! Homebrew was not found. 
!!! It is highly recommended to install Homebrew on macOS to manage dependencies.
!!! Visit https://brew.sh for installation instructions.
!!! Proceeding with system default paths, which might fail.
        ])
    fi
    
    AC_SUBST([MACOS_PACKAGING])
    AC_SUBST([MACOS_PACKAGING_LIBDIR])
fi

if [[ "x$ENABLE_FLATPAK" == "xyes" ]]; then
  if [[ "x$FPC_PLATFORM" != "xlinux" ]]; then
    AC_MSG_ERROR([--enable-flatpak option is only available on Linux])
  fi
  AC_SUBST(FLATPAK, 1)
else
  AC_SUBST(FLATPAK, 0)
fi

# -----------------------------------------
# check for libraries
# -----------------------------------------
if [[ x$is_windows == xyes ]]; then
    PKG_CONFIG_PATH=dists/windows/prefix/$(uname -m)/lib/pkgconfig:$PKG_CONFIG_PATH
fi

# find sdl2
PKG_HAVE([sdl2], [sdl2], yes)
PKG_VERSION([sdl2], [sdl2])

# Support sdl2-compat on Mac
if [[ x$FPC_PLATFORM == xdarwin ]]; then
    SDL2_PC_PATH=$(pkg-config --path sdl2)
    if [[ -L "$SDL2_PC_PATH" -a $(basename $(readlink -f "$SDL2_PC_PATH")) == sdl2-compat.pc ]]; then
        SDL3_LIBDIR=$(pkg-config --variable=libdir sdl3)
        if [[ $? != 0 ]]; then
            AC_MSG_ERROR([Detected sdl2-compat, but failed to locate SDL3])
        fi
        AC_SUBST(EXTRA_DYLIBS, $SDL3_LIBDIR/libSDL3.dylib)
    fi
fi

# find SDL2_image
PKG_HAVE([sdl2_image], [SDL2_image], yes)

# find freetype
PKG_HAVE([freetype], [freetype2], yes)

# find sqlite3
PKG_HAVE([sqlite3], [sqlite3], yes)

# find FFMpeg
# Note: do not use the min/max version parameters with ffmpeg
# otherwise it might fail in ubuntu due to a wrong version number 
# format in ffmpeg's .pc-files.
# For example: 0d.51.1.2 instead of the correct 51.1.2.
#   A check for version >=52.0.0 will return version 0d.51.1.2 
#   although it is lower because pkg-config is confused by the 0d.
# Use [mylib]_VERSION_INT for version-checking instead
PKG_HAVE([libavcodec], [libavcodec], check)
# The following finds libavcodec.pc in its new location on macOS.
# It only takes the last from the list, assuming that this is the latest 
# version.
if [[ x$libavcodec_HAVE = xno -a x$FPC_PLATFORM = xdarwin ]]; then
    PKG_CONFIG_PATH="$MACOS_PACKAGING_LIBDIR/pkgconfig:$PKG_CONFIG_PATH"
    export PKG_CONFIG_PATH
    PKG_HAVE([libavcodec], [libavcodec], yes)
fi
PKG_VERSION([libavcodec], [libavcodec])
PKG_HAVE([libavformat], [libavformat], yes)
PKG_VERSION([libavformat], [libavformat])
PKG_HAVE([libavutil], [libavutil], yes)
PKG_VERSION([libavutil], [libavutil])
PKG_HAVE([libswscale], [libswscale], yes)
PKG_VERSION([libswscale], [libswscale])
PKG_HAVE([libswresample], [libswresample], yes)
PKG_VERSION([libswresample], [libswresample])

if [[ x$libavcodec_HAVE = xyes -a x$libavformat_HAVE = xyes -a x$libavutil_HAVE = xyes -a x$libswscale_HAVE = xyes -a x$libswresample_HAVE = xyes ]]; then
    ffmpeg_HAVE=yes
else
    ffmpeg_HAVE=no
fi
AC_SUBST_DEFINE(HAVE_FFMPEG, $ffmpeg_HAVE)

# map avutil library version to ffmpeg version
AC_MSG_CHECKING([version of ffmpeg])
# the order is ([avutil], [avcodec], [avformat], [swscale], [swresample])
if   FFMPEG_LIBS_COMPATIBLE([61001100], [63001100], [63001100], [10001100], [7001100]); then
    FFMPEG_VERSION="9.0"
elif   FFMPEG_LIBS_COMPATIBLE([60008100], [62011100], [62003100], [9001100], [6001100]); then
    FFMPEG_VERSION="8.0"
elif   FFMPEG_LIBS_COMPATIBLE([59008100], [61003100], [61001100], [8001100], [5001100]); then
    FFMPEG_VERSION="7.0"
elif FFMPEG_LIBS_COMPATIBLE([58002100], [60003100], [60003100], [7001100], [4010100]); then
    FFMPEG_VERSION="6.0"
elif FFMPEG_LIBS_COMPATIBLE([57017100], [59018100], [59016100], [6004100], [4003100]); then
    FFMPEG_VERSION="5.0"
elif FFMPEG_LIBS_COMPATIBLE([56014100], [58018100], [58012100], [5001100], [3001100]); then
    FFMPEG_VERSION="4.0"
else
    AC_MSG_ERROR([

Unsupported ffmpeg version, most recent version supported is 9.0, oldest version supported is 4.0.
])
fi
AX_EXTRACT_VERSION(FFMPEG, $FFMPEG_VERSION)
AC_SUBST(FFMPEG_VERSION)
AC_MSG_RESULT(@<:@$FFMPEG_VERSION@:>@)

# find portaudio
PKG_HAVE([portaudio], [portaudio-2.0], no)
PKG_VERSION([portaudio], [portaudio-2.0])
AC_SUBST_DEFINE(HAVE_PORTAUDIO, $portaudio_HAVE)


# determine linker-flags
if test x$FPC_PLATFORM = xdarwin; then
    LDFLAGS="-headerpad_max_install_names"
fi
#LIBS=
AC_SUBST(LDFLAGS)
AC_SUBST(LIBS)

# -----------------------------------------
# create output files
# -----------------------------------------

AC_CONFIG_FILES([Makefile])
AC_CONFIG_FILES([src/Makefile])
if [[ x$is_windows == xyes ]]; then
    CONFIG_INC_NAME=config-win.inc
else
    CONFIG_INC_NAME=config-$FPC_PLATFORM.inc
fi
AC_CONFIG_FILES([src/$CONFIG_INC_NAME:src/config.inc.in])

AC_OUTPUT

# -----------------------------------------
# show results
# -----------------------------------------

AC_MSG_NOTICE([

!!!
!!! Configuration of $PACKAGE_NAME $PACKAGE_VERSION done!
!!!
!!! Type "make" to compile and 
!!!      "make install" to install it afterwards.
!!!
!!! For further information on $PACKAGE_NAME visit:
!!!   $PACKAGE_WEBSITE
!!!
!!! In case you find a bug, please send a bug report to:
!!!   $PACKAGE_BUGREPORT
!!! You might as well ask for help on Discord
!!!   $PACKAGE_DISCORD
!!!
])

if test x$FPC_PLATFORM = xdarwin; then
    AC_MSG_NOTICE([
!!! Special target for macOS are:
!!! "make macos-standalone-app" to create a standalone .app
!!! "make macos-dmg" to create a dmg archive with standalone .app
!!! Packaging with $MACOS_PACKAGING and libdir $MACOS_PACKAGING_LIBDIR.
                   ])
fi

