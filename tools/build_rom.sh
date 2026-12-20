#!/usr/bin/env bash
# Assemble an 8088 program into an 8 KB ROM image for the AT28C64B (Linux / WSL).
# Usage: tools/build_rom.sh programs/days_lived.S [--sim]
#   --sim  defines SIM (short delays, simulation only) and names the output <name>_sim.*
#          Never burn a _sim image: its LCD delays are too short for real hardware.
# Output: build/<name>.bin (burn this), build/<name>.hex (one byte per line, for the
#         Verilog simulation), build/<name>.lst (assembler listing)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
src="$1"
name="$(basename "${src%.*}")"
defs=()
if [[ "${2:-}" == "--sim" ]]; then name="${name}_sim"; defs=(--defsym SIM=1); fi
out="$root/build"
mkdir -p "$out"

as --32 "${defs[@]}" -al="$out/$name.lst" -o "$out/$name.o" "$src"
ld -m elf_i386 -Ttext=0 --oformat binary -o "$out/$name.bin" "$out/$name.o"
rm -f "$out/$name.o"

size=$(stat -c %s "$out/$name.bin")
if [[ "$size" -ne 8192 ]]; then echo "ROM image is $size bytes, expected 8192" >&2; exit 1; fi
od -An -v -tx1 -w1 "$out/$name.bin" | tr -d ' ' > "$out/$name.hex"
rv=$(od -An -tx1 -j $((0x1FF0)) -N5 "$out/$name.bin" | tr 'a-f' 'A-F' | xargs)
echo "Built build/$name.bin (8192 bytes). Reset vector at 1FF0h: $rv"
