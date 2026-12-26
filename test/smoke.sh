#!/bin/sh
# Starts the built game once, without a window, sound or songs: main menu, then quit.
# Fails on a crash report, an unexpected screen or when it hangs. The checks on GitHub run it.
# GAME is the folder of the game (default: game), for example an installed one.
cd "$(dirname "$0")/.." || exit 1
GAME=${GAME:-game}
EXE=$GAME/ultrastardx
[ -x "$EXE" ] || EXE=$GAME/ultrastardx.exe
[ -x "$EXE" ] || { echo "smoke: no built game in $GAME/"; exit 1; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
printf 'wait 3000\ngoto main\nscreen TScreenMain 30000\nwait 2000\nquit\n' > "$T/script.txt"
rm -f "$GAME/Error.log"
RUN=""
if [ "$(uname -s)" = Linux ] && [ -z "$DISPLAY" ]; then RUN="xvfb-run -a"; fi
HOME="$T" USDX_HIDDEN=1 SDL_AUDIODRIVER=dummy timeout 120 $RUN "$EXE" -configfile "$T/config.ini" -testscript "$T/script.txt"
CODE=$?
LOG=$(ls "$GAME/Error.log" "$T"/.ultrastardx/logs/Error.log 2>/dev/null | head -1)
if [ "$CODE" -ne 0 ]; then echo "smoke: the game ended with $CODE"; [ -n "$LOG" ] && cat "$LOG"; exit 1; fi
if [ -n "$LOG" ] && grep -E "Sorry, an error|Expected screen|Exception" "$LOG"; then echo "smoke: errors in $LOG"; exit 1; fi
echo "smoke: the game started, reached the main menu and quit"
