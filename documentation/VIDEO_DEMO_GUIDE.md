# Running the tests in WSL Ubuntu (for a recorded demonstration)

Every command below is typed in the **Ubuntu** terminal (start menu: "Ubuntu").

## 1. One-time setup

```bash
sudo apt install iverilog binutils python3-pip
python3 -m venv --without-pip ~/.venv-8088
python3 -m pip --python ~/.venv-8088/bin/python install unicorn
```

`iverilog` simulates the Verilog hardware, `binutils` assembles the 8088 programs,
and `unicorn` is the x86 emulator for the Phase 12 checks.

## 2. Go to the project

```bash
cd ~/8088_project           # the folder you cloned
./run_tests.sh --list        # shows all test names
```

## 3. The demonstration (about 13 minutes)

```bash
./run_tests.sh --demo
```

It runs seven tests, one of each kind, and prints a green PASS for each, then a
summary table:

| Test | What it shows | Time |
|---|---|---|
| `memory`, `address` | The 8088 CPU model reads and writes memory over its real bus cycles | ~1 min each |
| `bb_decode` | The **pin-level breadboard** (one Verilog wire per real wire) decodes RAM, ROM and the 8255A at the right addresses | seconds |
| `bb_bringup_ramtest_fault` | A wiring fault is simulated on the breadboard and the RAM-test ROM **catches it** | ~15 s |
| `bb_days_sim_image` | The final program runs on the breadboard: keys are pressed and the LCD shows `DAYS LIVED:` and the right number | ~8 min (pause or speed up the recording here) |
| `date_math_quick` | The exact `days_lived.bin` in an x86 emulator, compared with Python's calendar on ~1 million dates | ~1 min |
| `realspeed_quick` | The same ROM at real 8088 speed: LCD timing, bouncing keys, two keys at once, memory timing. The 1N4148 and 1 kΩ lines say "problems - expected": they show why those parts were rejected | ~2 min |

Each test also builds its ROM first, so you see the assembler run:
`Built build/days_lived.bin (8192 bytes). Reset vector at 1FF0h: EA 00 00 00 FE`.

## 4. Good moments to show

- **The ROM to burn is the one tested.** Show its fingerprint matches release v1.0:
  ```bash
  sha256sum build/days_lived.bin
  ```
  `6a4fe90c6d639d2ad7800c49a8f81b66f361ee8f00630a7c276d577c9e094299`
- **The tests can fail.** Break the leap-year rule in a copy of the ROM and run the
  date check on it: it reports failures, then the real ROM passes.
  ```bash
  cp build/days_lived.bin /tmp/broken.bin; cp build/days_lived.lst /tmp/broken.lst
  printf '\x65' | dd of=/tmp/broken.bin bs=1 seek=$((0x1D8)) conv=notrunc
  ~/.venv-8088/bin/python tools/verify_date_math.py /tmp/broken.bin --quick | tail -5
  ```
  (offset 1D8h is the `100` in `mov cx, 100` inside `is_leap`; it becomes 101)
- **A full log:** `less simulation/logs/bb_days_sim_image.log`

## 5. Everything (about 3 hours, not for the video)

```bash
./run_tests.sh               # all 29 tests
./run_tests.sh date_math realspeed     # just the full emulator checks (~25 min)
```

Each test's full output is written to `simulation/logs/<test name>.log`.
