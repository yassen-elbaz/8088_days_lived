#!/usr/bin/env bash
# Download the z8086 CPU core by nand2mario (https://github.com/nand2mario/z8086) and apply
# this project's changes to it. The core is not included in this repository: it belongs to
# its author and is downloaded from the original repository instead.
#
#   tools/get_z8086.sh
#
# What it does:
#   1. downloads alu.sv, z8086.sv and ucode.hex from z8086 commit a05eda6 (the version this
#      project was built and tested with) into rtl/z8086_ref/
#   2. checks that the downloaded files are exactly that version (SHA-256)
#   3. applies tools/z8086_8088.patch: the small changes this project made so the core's bus
#      behaviour matches a real 8088 (CMP does not write memory back), plus Icarus Verilog
#      compatibility fixes
#   4. checks the result is exactly the file all tests passed with, and copies ucode.hex to
#      the project folder (z8086.sv loads it from the folder the simulation runs in)
# run_tests.sh calls this automatically when the core is missing.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

COMMIT=a05eda6f23608d0e6763f4a1708cf7b308fca6c6
URL="https://raw.githubusercontent.com/nand2mario/z8086/$COMMIT/src/z8086"
DEST=rtl/z8086_ref

# file | SHA-256 as downloaded | SHA-256 after this project's patch
FILES=(
  "alu.sv|c9d138c1ee85f29f3360c392fefa9c5ab92b41b3c1ef2906bd8851df8bb03ada|c9d138c1ee85f29f3360c392fefa9c5ab92b41b3c1ef2906bd8851df8bb03ada"
  "z8086.sv|033b9eb2a1d22f3b1fa6a77afa568e6ddc9b6852077718ec85fcf3251ca84933|890ae7e895058dcc230a080a67e232398aa0f17794925ffcb1aefe6c53995617"
  "ucode.hex|953db83ee7683d84d2ea6a63191d38c75aaf152090de81cc4a9e12053e4bed9d|953db83ee7683d84d2ea6a63191d38c75aaf152090de81cc4a9e12053e4bed9d"
)

sha() { sha256sum "$1" | cut -d' ' -f1; }
fetch() {
  if command -v curl >/dev/null; then curl -fsSL "$1" -o "$2"
  elif command -v wget >/dev/null; then wget -q "$1" -O "$2"
  else echo "Needs curl or wget (sudo apt install curl)" >&2; exit 1; fi
}

mkdir -p "$DEST"
echo "Downloading the z8086 core by nand2mario (commit ${COMMIT:0:7})..."
for f in "${FILES[@]}"; do
  IFS='|' read -r name want _ <<< "$f"
  fetch "$URL/$name" "$DEST/$name"
  if [[ "$(sha "$DEST/$name")" != "$want" ]]; then
    echo "$name is not the expected version (download failed or the file changed)" >&2; exit 1
  fi
done

echo "Applying this project's changes (tools/z8086_8088.patch)..."
if command -v patch >/dev/null; then patch -s -p1 < tools/z8086_8088.patch
else git apply tools/z8086_8088.patch; fi

for f in "${FILES[@]}"; do
  IFS='|' read -r name _ want <<< "$f"
  if [[ "$(sha "$DEST/$name")" != "$want" ]]; then
    echo "$name does not match the tested version after the patch" >&2; exit 1
  fi
done
cp "$DEST/ucode.hex" ucode.hex
echo "z8086 core ready in $DEST/ (and ucode.hex in the project folder)."
