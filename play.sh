#!/usr/bin/env bash
# Use the days-lived calculator on this computer: your keyboard is the keypad and the
# terminal shows the LCD. It runs the real ROM (build/days_lived.bin) in an 8088 emulator.
#   ./play.sh                                   type dates yourself
#   ./play.sh --keys "15071998#11122026#"       let it type for you
set -e
cd "$(dirname "$0")"
PY=python3
[[ -x "$HOME/.venv-8088/bin/python" ]] && PY="$HOME/.venv-8088/bin/python"
[[ -f build/days_lived.bin && -f build/days_lived.lst ]] || tools/build_rom.sh programs/days_lived.S
exec "$PY" tools/play_days_lived.py "$@"
