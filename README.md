# 8088 Minimum-Mode Microcomputer: Days-Lived Calculator

An Intel 8088 computer (minimum mode, 5 MHz) built on a breadboard. You type a date of
birth and today's date on a 4x4 keypad, and a 16x2 LCD shows how many days you have lived.

Before the board was built, every chip and every wire was modelled in Verilog, and the
exact ROM file burned into the EEPROM was tested on that model and in an x86 emulator
(29 tests, all pass). The real board was then built from the same wiring, and it works.

## The hardware

| Ref | Part | Job |
|---|---|---|
| U1 | 8284A | Clock: 15 MHz crystal → 5 MHz CPU clock; reset and ready |
| U2 | 8088 | CPU, minimum mode (pin 33 to +5 V) |
| U3, U4 | 74LS373 ×2 | Hold the address (A0–A7, A16–A19) |
| U5 | 74LS245 | Data bus buffer |
| U6, U7 | 74LS138 ×2 | Address decoders: RAM/ROM, and the 8255 |
| U8 | UM6264 | 8 KB RAM |
| U9 | AT28C64B | 8 KB EEPROM holding the program |
| U10 | 82C55A | Parallel ports for the LCD and keypad |
| LCD1 | HD44780 16x2 | Display, 8-bit mode |
| KP1 | 4x4 keypad | Rows through Schottky diodes, columns with 10 kΩ pull-ups |

### Address map

| Device | Range |
|---|---|
| RAM (UM6264) | 00000h–01FFFh, mirrored up to 1FFFFh |
| ROM (AT28C64B) | FE000h–FFFFFh, mirrored from E0000h |
| 82C55A port A / B / C / control | I/O 00h / 01h / 02h / 03h |

## Using the calculator

- Screen 1 `DATE OF BIRTH:`, screen 2 `TODAY'S DATE:`, each typed as DDMMYYYY.
- `0`–`9` digits, `#` enter, `*` delete the last digit, `D` clear.
- A date that does not exist shows `INVALID DATE`; today before the birth date shows `BEFORE BIRTH!`.
- Example: 15/07/1998 → 11/12/2026 = **10376** days.

## Folders

| Folder | What is in it |
|---|---|
| `programs/` | The 8088 assembly programs: `days_lived.S` (the final program), `calculator.S` (LCD test) |
| `programs/tests/` | Bring-up ROMs for the real board (`bringup_blink`, `bringup_ramtest`) and two simulation test ROMs |
| `hardware/` | `wiring.md` (pin-by-pin wiring), `BOM.md` (parts list), `BRINGUP.md` (build and test in stages), `netlist.md` (every connection, generated) |
| `rtl/z8086_ref/` | The CPU core (z8086 by nand2mario). **Not included:** `tools/get_z8086.sh` downloads it and applies this project's changes (see Credits) |
| `rtl/cpu_8088/` | Turns the core into an 8088: 8-bit bus and minimum-mode bus cycles |
| `rtl/board/` | The board at signal level: one model per chip, connected in `board_8088.v` |
| `rtl/breadboard/` | The board at pin level: every chip with its real pin numbers, and `breadboard_8088.v` with one line per real wire |
| `rtl/models/` | 74LS245 with datasheet timing |
| `testbench/` | The Verilog tests: CPU and bus (`8088_biu/`), signal-level board (`board/`), pin-level breadboard (`breadboard/`) |
| `tools/` | ROM builder, the emulator checks, the play program, and the scripts that make the documentation |
| `documentation/` | How to record a demonstration video |

## Setup (Ubuntu / WSL)

```bash
sudo apt install iverilog binutils python3-pip
python3 -m venv --without-pip ~/.venv-8088
python3 -m pip --python ~/.venv-8088/bin/python install unicorn
chmod +x run_tests.sh play.sh tools/build_rom.sh tools/get_z8086.sh    # only if they are not executable
tools/get_z8086.sh       # download the CPU core (run_tests.sh also does this when it is missing)
```

`iverilog` simulates the hardware, `binutils` (`as`, `ld`) assembles the 8088 programs,
and `unicorn` is the x86 emulator used by the Python checks and the play program.

## Run the tests

```bash
./run_tests.sh --list        # test names
./run_tests.sh --demo        # a short set, one of each kind (about 13 minutes)
./run_tests.sh bb_decode     # chosen tests
./run_tests.sh               # all 29 tests (about 3 hours)
```

Each test prints PASS or FAIL; the full output goes to `simulation/logs/`.

## Try the calculator on a PC

```bash
./play.sh                                  # your keyboard is the keypad, the terminal is the LCD
./play.sh --keys "15071998#11122026#"      # let it type for you
```

It runs the real `days_lived.bin` in an 8088 emulator. Keys: `0`–`9`, Enter = `#`,
Backspace = `*`, `d` = clear, `q` = quit.

## Build the ROM to burn

```bash
tools/build_rom.sh programs/days_lived.S
sha256sum build/days_lived.bin
# 6a4fe90c6d639d2ad7800c49a8f81b66f361ee8f00630a7c276d577c9e094299
```

Burn `build/days_lived.bin` into the AT28C64B at address 0. To bring up a new board,
follow `hardware/BRINGUP.md`: it adds the chips in stages, each with its own test ROM
(`bringup_blink`, `bringup_ramtest`, `calculator`, `days_lived`). Never burn a
`*_sim.bin` file: its delays are too short for the real LCD.

## Regenerate the documents

```bash
python3 tools/netlist_report.py        # hardware/netlist.md from the breadboard Verilog
```

## Credits

- **CPU core:** the simulation uses [z8086](https://github.com/nand2mario/z8086) by
  nand2mario (2025), an 8086 core that runs the original Intel microcode. It is **not
  included in this repository**: `tools/get_z8086.sh` downloads `z8086.sv`, `alu.sv` and
  `ucode.hex` from the original repository (commit `a05eda6`) into `rtl/z8086_ref/`, then
  applies `tools/z8086_8088.patch`, the small changes this project made so the core's bus
  behaviour matches a real 8088 (CMP with a memory operand does not write the operand back)
  and so it runs in Icarus Verilog.
  The 8088 bus unit, the board and breadboard models, the testbenches, the programs and the
  tools were written for this project.
- **Microcode:** `ucode.hex` (downloaded with the core) is the original Intel 8086 microcode, recovered through the
  reverse-engineering work of [Ken Shirriff](https://www.righto.com/search/label/8086) and
  [Andrew Jenner](https://www.reenigne.org/blog/8086-microcode-disassembled/).
- **Tools used:** Icarus Verilog (simulation), GNU binutils (assembler), Unicorn Engine (x86 emulator).

## License

This project's own files are released under the MIT License (see `LICENSE`). The license
does not cover the z8086 CPU core or the 8086 microcode: they are not part of this
repository, belong to their authors, and are downloaded from the original z8086 repository
by `tools/get_z8086.sh`. `tools/z8086_8088.patch` only describes this project's changes to
that core.
