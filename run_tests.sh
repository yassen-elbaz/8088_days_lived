#!/usr/bin/env bash
# Run the project's tests on Linux / WSL Ubuntu.
#
#   ./run_tests.sh              all 29 tests (about 3 hours)
#   ./run_tests.sh --demo       a short set for a demonstration (about 13 minutes)
#   ./run_tests.sh --list       list the test names
#   ./run_tests.sh bb_decode date_math     only the named tests
#
# Needs: iverilog, binutils (as, ld), python3 with unicorn
#   sudo apt install iverilog binutils python3-pip
#   python3 -m venv --without-pip ~/.venv-8088
#   python3 -m pip --python ~/.venv-8088/bin/python install unicorn
# The script uses ~/.venv-8088/bin/python if it exists, otherwise python3.
# Each test's full output goes to simulation/logs/<name>.log
set -uo pipefail
cd "$(dirname "$0")"                       # z8086.sv loads ucode.hex from here

PY=python3
[[ -x "$HOME/.venv-8088/bin/python" ]] && PY="$HOME/.venv-8088/bin/python"

# ---------------------------------------------------------------- the tests
# name | kind | testbench | ROM source | sim build (1/0) | -D macros (comma) | rtl set
TESTS=(
  # Phase 3: CPU + bus interface memory tests
  "memory|cpu|cpu_8088_memory_tb||||"
  "byte|cpu|cpu_8088_byte_tb||||"
  "address|cpu|cpu_8088_address_tb||||"
  "odd_word|cpu|cpu_8088_odd_word_tb||||"
  "ready|cpu|cpu_8088_ready_tb||||"
  "boundary|cpu|cpu_8088_boundary_tb||||"
  "lower_boundary|cpu|cpu_8088_lower_boundary_tb||||"
  "final_byte|cpu|cpu_8088_final_byte_tb||||"
  "rom_protect|cpu|cpu_8088_rom_protect_tb||||"
  # Phase 6-9: signal-level board
  "board_8088_decode_tb|board|board_8088_decode_tb|programs/tests/board_decode_test.S|0||board"
  "calc_boot_sim_image|board|board_8088_calc_boot_tb|programs/calculator.S|1||board"
  "calc_boot_real_image|board|board_8088_calc_boot_tb|programs/calculator.S|0|REAL_IMAGE|board"
  "lcd_real_image|board|board_8088_lcd_tb|programs/calculator.S|0||board"
  "days_sim_image|board|board_8088_days_tb|programs/days_lived.S|1||board"
  "days_real_image|board|board_8088_days_tb|programs/days_lived.S|0|REAL_IMAGE|board"
  # Phase 9b-11: pin-level breadboard (one Verilog wire per real wire)
  "bb_decode|board|bb_decode_tb|programs/tests/board_decode_test.S|0||bb"
  "bb_days_sim_image|board|bb_days_tb|programs/days_lived.S|1||bb"
  "bb_days_real_image|board|bb_days_tb|programs/days_lived.S|0|REAL_IMAGE|bb"
  "bb_bringup_blink|board|bb_bringup_tb|programs/tests/bringup_blink.S|1||bb"
  "bb_bringup_ramtest|board|bb_bringup_tb|programs/tests/bringup_ramtest.S|1|RAMTEST|bb"
  "bb_bringup_ramtest_fault|board|bb_bringup_tb|programs/tests/bringup_ramtest.S|1|RAMTEST,RAM_FAULT|bb"
  "bb_days_real_full|board|bb_days_real_full_tb|programs/days_lived.S|0||bb"
  "bb_bus_cycle|board|bb_bus_cycle_tb|programs/tests/bus_cycle_test.S|0||bb"
  "bb_real_blink|board|bb_bringup_real_tb|programs/tests/bringup_blink.S|0||bb"
  "bb_real_ramtest|board|bb_bringup_real_tb|programs/tests/bringup_ramtest.S|0|RAMTEST|bb"
  "bb_real_ramtest_a11|board|bb_bringup_real_tb|programs/tests/bringup_ramtest.S|0|RAMTEST,FAULT_A11|bb"
  "bb_sim_ramtest_a11_miss|board|bb_bringup_real_tb|programs/tests/bringup_ramtest.S|1|RAMTEST,FAULT_A11,SIM_IMAGE|bb"
  # Phase 12: the exact days_lived.bin in an x86 emulator
  "date_math|py|tools/verify_date_math.py|programs/days_lived.S|0||"
  "realspeed|py|tools/verify_realspeed.py|programs/days_lived.S|0||"
)
# Short demonstration set: one of each kind, a few minutes each at most
DEMO=(memory address bb_decode bb_bringup_ramtest_fault bb_days_sim_image date_math_quick realspeed_quick)

CPU_RTL=(rtl/z8086_ref/alu.sv rtl/z8086_ref/z8086.sv rtl/cpu_8088/cpu_8088_adapter.v
         rtl/cpu_8088/biu_8088_min.v rtl/cpu_8088/cpu_8088_system.v)
COMMON=("${CPU_RTL[@]}" rtl/models/ls245_timed.v rtl/board/ttl_74ls373.v rtl/board/ttl_74ls138.v
        rtl/board/sram_6264.v rtl/board/eeprom_28c64.v rtl/board/ppi_8255.v rtl/board/lcd_hd44780.v)
BOARD_RTL=("${COMMON[@]}" rtl/board/keypad_4x4.v rtl/board/board_8088.v)
BB_RTL=("${COMMON[@]}" rtl/breadboard/parts.v rtl/breadboard/chip_8284a.v rtl/breadboard/chip_8088.v
        rtl/breadboard/chips_74ls.v rtl/breadboard/chips_memory_io.v rtl/breadboard/breadboard_8088.v)

# ---------------------------------------------------------------- arguments
want=()
case "${1:-}" in
  --list) for t in "${TESTS[@]}"; do echo "${t%%|*}"; done; echo "date_math_quick"; echo "realspeed_quick"; exit 0 ;;
  --demo) want=("${DEMO[@]}") ;;
  -h|--help) sed -n 2,15p "$0"; exit 0 ;;
  "") ;;
  *) want=("$@") ;;
esac
# the --quick versions of the emulator checks (a few minutes instead of ~25)
TESTS+=("date_math_quick|py|tools/verify_date_math.py --quick|programs/days_lived.S|0||"
        "realspeed_quick|py|tools/verify_realspeed.py --quick|programs/days_lived.S|0||")

selected=()
for t in "${TESTS[@]}"; do
  n="${t%%|*}"
  if [[ ${#want[@]} -eq 0 ]]; then
    [[ "$n" == *_quick ]] || selected+=("$t")
  else
    for w in "${want[@]}"; do [[ "$w" == "$n" ]] && selected+=("$t"); done
  fi
done
if [[ ${#selected[@]} -eq 0 ]]; then echo "No such test. Try ./run_tests.sh --list"; exit 1; fi

# ---------------------------------------------------------------- the CPU core
# The z8086 core (by nand2mario) is not part of this repository: download it once.
if [[ ! -f rtl/z8086_ref/z8086.sv || ! -f ucode.hex ]]; then
  tools/get_z8086.sh || { echo "Could not get the z8086 CPU core. Run tools/get_z8086.sh"; exit 1; }
fi

# ---------------------------------------------------------------- run
LOG=simulation/logs
mkdir -p "$LOG"
B=$'\e[1m'; G=$'\e[32m'; R=$'\e[31m'; C=$'\e[36m'; N=$'\e[0m'
names=(); results=(); details=(); times=()
start_all=$(date +%s)

for t in "${selected[@]}"; do
  IFS='|' read -r name kind tb rom sim defs rtlset <<< "$t"
  log="$LOG/$name.log"
  echo "${C}${B}== $name${N}"
  t0=$(date +%s)
  res=FAIL; detail=""

  if [[ -n "$rom" ]]; then
    if [[ "$sim" == 1 ]]; then tools/build_rom.sh "$rom" --sim; else tools/build_rom.sh "$rom"; fi \
      || { names+=("$name"); results+=("ROM BUILD FAIL"); details+=("$rom"); times+=(0); continue; }
  fi

  if [[ "$kind" == py ]]; then
    # shellcheck disable=SC2086
    $PY $tb 2>&1 | tee "$log"
    line=$(grep -E '^RESULT:' "$log" | tail -1)
    [[ "$line" == "RESULT: PASS" ]] && res=PASS
    detail=$(grep -E 'checks|failed' "$log" | tail -1)
  else
    if [[ "$kind" == cpu ]]; then
      files=("${CPU_RTL[@]}" "testbench/8088_biu/$tb.v")
      mod=$(grep -m1 -oP '^\s*module\s+\K\w+' "testbench/8088_biu/$tb.v")
    else
      files=()
      if [[ "$rtlset" == bb ]]; then files=("${BB_RTL[@]}" "testbench/breadboard/$tb.v")
      else files=("${BOARD_RTL[@]}" "testbench/board/$tb.v"); fi
      mod="$tb"
    fi
    dargs=()
    [[ -n "$defs" ]] && IFS=',' read -ra dd <<< "$defs" && for d in "${dd[@]}"; do dargs+=("-D$d"); done
    if iverilog -g2012 "${dargs[@]}" -s "$mod" -o "simulation/$name.vvp" "${files[@]}" > "$log" 2>&1; then
      vvp -n "simulation/$name.vvp" 2>&1 | tee "$log" | grep -E 'PASS|FAIL|FATAL|ERROR|DAYS|LCD|KEY' | tail -15
      pass=$(grep -E '^\s*PASS' "$log" | tail -1)
      bad=$(grep -m1 -E 'FAIL|FATAL|ERROR' "$log")
      if [[ -n "$pass" && -z "$bad" ]]; then res=PASS; detail="$(echo "$pass" | xargs)"
      else detail="$(echo "${bad:-no PASS line}" | xargs)"; fi
    else
      cat "$log"; res="COMPILE FAIL"
    fi
  fi
  dt=$(( $(date +%s) - t0 ))
  if [[ "$res" == PASS ]]; then echo "${G}${B}   PASS${N}  (${dt} s)"; else echo "${R}${B}   $res${N}  (${dt} s)"; fi
  names+=("$name"); results+=("$res"); details+=("$detail"); times+=("$dt")
done

# ---------------------------------------------------------------- summary
echo
echo "${B}Summary${N}"
failed=0
for i in "${!names[@]}"; do
  r="${results[$i]}"
  if [[ "$r" == PASS ]]; then col=$G; else col=$R; failed=$((failed + 1)); fi
  printf "  %-26s ${col}%-6s${N} %5ss  %s\n" "${names[$i]}" "$r" "${times[$i]}" "${details[$i]:0:70}"
done
total=$(( $(date +%s) - start_all ))
echo
echo "${B}$(( ${#names[@]} - failed )) of ${#names[@]} passed${N} in $((total / 60)) min $((total % 60)) s. Logs in $LOG/"
exit $failed
