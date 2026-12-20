"""Exhaustive check of the date maths inside the exact days_lived.bin ROM image.

Runs the real ROM bytes in an x86 emulator (unicorn, 16-bit real mode) and calls
the program's own routines:
  parse_date + validate_date + date_serial   for every date 01/01/0001..31/12/9999,
                                             every DD x MM pair 00..99 for many years,
                                             and the edge cases of every year 0000..9999
  print_u32                                  for 0..200000, all decimal boundaries,
                                             random 32-bit values, the largest result
Every answer is compared with Python's own calendar (datetime, proleptic Gregorian).

The ROM routines are not changed. A 12-byte test stub is written into the ROM's
unused 0xFF padding (offset 1000h) in the emulator's copy only, and the script
first checks that this area is padding in the real image.

Usage:  python tools/verify_date_math.py [build/days_lived.bin] [--quick]
Needs:  pip install unicorn
"""
import datetime
import hashlib
import os
import random
import re
import sys
import time

from unicorn import Uc, UC_ARCH_X86, UC_MODE_16, UC_HOOK_INSN
from unicorn.x86_const import (UC_X86_REG_AX, UC_X86_REG_DX, UC_X86_REG_CS,
                               UC_X86_REG_DS, UC_X86_REG_ES, UC_X86_REG_SS,
                               UC_X86_REG_SP, UC_X86_INS_OUT)

RELEASE_SHA256 = "6a4fe90c6d639d2ad7800c49a8f81b66f361ee8f00630a7c276d577c9e094299"
ROM_BASE = 0xFE000          # CS = FE00h, ROM offset 0 (hardware/wiring.md address map)
STUB = 0x1000               # stub offset inside the ROM padding
BUF, DAY, MON, YEAR = 0x0200, 0x0210, 0x0212, 0x0214
FLAGS_SAVE = 0x0300         # unused RAM byte pair (program variables end at 025Ah)
PORT_A, PORT_B = 0x00, 0x01

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
args = [a for a in sys.argv[1:] if not a.startswith("--")]
QUICK = "--quick" in sys.argv
bin_path = args[0] if args else os.path.join(root, "build", "days_lived.bin")
lst_path = os.path.splitext(bin_path)[0] + ".lst"

rom = open(bin_path, "rb").read()
sha = hashlib.sha256(rom).hexdigest()
print(f"ROM {bin_path}: {len(rom)} bytes, SHA-256 {sha}")
print("  matches release v1.0" if sha == RELEASE_SHA256 else "  WARNING: not the release v1.0 image")
assert len(rom) == 8192


# ---------------------------------------------------------------- label addresses from the listing
def labels(path):
    out, pending = {}, []
    for line in open(path, encoding="latin-1"):
        m = re.match(r"\s*\d+\s+([0-9a-f]{4}) ", line)
        if m:
            for name in pending:
                out[name] = int(m.group(1), 16)
            pending = []
            continue
        m = re.match(r"\s*\d+\s+([A-Za-z_]\w*):", line)
        if m:
            pending.append(m.group(1))
    return out


L = labels(lst_path)
for need in ("parse_date", "validate_date", "date_serial", "print_u32"):
    assert need in L, need
print("  routines: " + ", ".join(f"{k} {L[k]:04X}h" for k in
                                  ("parse_date", "validate_date", "date_serial", "print_u32")))
assert all(b == 0xFF for b in rom[STUB:STUB + 64]), "stub area is not padding"


# ---------------------------------------------------------------- emulator
def call(target, at):
    """E8 rel16 for a near CALL placed at ROM offset `at`."""
    rel = (target - (at + 3)) & 0xFFFF
    return bytes([0xE8, rel & 0xFF, rel >> 8])


s = STUB
stub = call(L["parse_date"], s) + call(L["validate_date"], s + 3)
stub += bytes([0x9C, 0x8F, 0x06, FLAGS_SAVE & 0xFF, FLAGS_SAVE >> 8])      # pushf; pop [FLAGS_SAVE]
stub += call(L["date_serial"], s + 11) + bytes([0xF4])                       # call; hlt
DATE_END = s + len(stub) - 1
s2 = STUB + 0x40
stub2 = call(L["print_u32"], s2) + bytes([0xF4])
PRINT_END = s2 + 3

image = bytearray(rom)
image[s:s + len(stub)] = stub
image[s2:s2 + len(stub2)] = stub2
assert image[:STUB] == rom[:STUB] and image[0x1FF0:] == rom[0x1FF0:]

lcd_chars, port_a = [], [0]


def on_out(uc, port, size, value, user):
    if port == PORT_A:
        port_a[0] = value & 0xFF
    elif port == PORT_B and (value & 0x05) == 0x05:   # RS=1, E rising: a character
        lcd_chars.append(chr(port_a[0]))


# unicorn on Windows can crash natively after about a million emu_start calls on one
# instance, so a fresh emulator is made every RENEW calls.
RENEW = 200000
emu = {"mu": None, "calls": RENEW}


def machine():
    if emu["calls"] >= RENEW:
        m = Uc(UC_ARCH_X86, UC_MODE_16)
        m.mem_map(0x00000, 0x10000)                  # RAM (program uses 0000h-1FFFh)
        m.mem_map(ROM_BASE, 0x2000)
        m.mem_write(ROM_BASE, bytes(image))
        m.hook_add(UC_HOOK_INSN, on_out, None, 1, 0, UC_X86_INS_OUT)
        emu["mu"], emu["calls"] = m, 0
    emu["calls"] += 1
    return emu["mu"]


def reset_regs(mu):
    for r in (UC_X86_REG_DS, UC_X86_REG_ES, UC_X86_REG_SS):
        mu.reg_write(r, 0)
    mu.reg_write(UC_X86_REG_CS, ROM_BASE >> 4)
    mu.reg_write(UC_X86_REG_SP, 0x1FF0)


def rom_check(dd, mm, yyyy):
    """Type DDMMYYYY into BUF and run the ROM. Returns (valid, serial)."""
    mu = machine()
    reset_regs(mu)
    mu.mem_write(BUF, f"{dd:02d}{mm:02d}{yyyy:04d}".encode())
    mu.emu_start(ROM_BASE + s, ROM_BASE + DATE_END)
    flags = int.from_bytes(mu.mem_read(FLAGS_SAVE, 2), "little")
    serial = (mu.reg_read(UC_X86_REG_DX) << 16) | mu.reg_read(UC_X86_REG_AX)
    return not (flags & 1), serial


def rom_print(n):
    mu = machine()
    reset_regs(mu)
    lcd_chars.clear()
    mu.reg_write(UC_X86_REG_AX, n & 0xFFFF)
    mu.reg_write(UC_X86_REG_DX, n >> 16)
    mu.emu_start(ROM_BASE + s2, ROM_BASE + PRINT_END)
    return "".join(lcd_chars)


def ref_valid(dd, mm, yyyy):
    try:
        datetime.date(yyyy, mm, dd)
        return True
    except ValueError:
        return False


fails = []


def fail(msg):
    fails.append(msg)
    if len(fails) <= 20:
        print("  FAIL:", msg)


# ---------------------------------------------------------------- 1. every valid date
t0 = time.time()
_, base = rom_check(1, 1, 1)
print("\n[1] every real date 01/01/0001 .. 31/12/9999: valid, and serial = calendar day number")
d = datetime.date(1, 1, 1)
last = datetime.date(9999, 12, 31)
one = datetime.timedelta(days=1)
n1 = 0
while True:
    if QUICK and d.year == 2:
        d = datetime.date(1896, 1, 1)              # --quick: years 1 and 1896-2104 only
        last = datetime.date(2104, 12, 31)
    ok, ser = rom_check(d.day, d.month, d.year)
    n1 += 1
    if not ok:
        fail(f"{d:%d/%m/%Y} rejected")
    elif ser - base != d.toordinal() - 1:
        fail(f"{d:%d/%m/%Y} serial {ser - base}, calendar {d.toordinal() - 1}")
    if d == last:
        break
    d += one
print(f"    {n1} dates, {time.time() - t0:.0f} s")

# ---------------------------------------------------------------- 2. every DD x MM pair 00..99
years = sorted({0, 1, 2, 3, 4, 99, 100, 101, 200, 300, 400, 800, 1600, 1700, 1800, 1900,
                1996, 1999, 2000, 2001, 2004, 2023, 2024, 2025, 2026, 2100, 2200, 2400,
                9000, 9600, 9996, 9997, 9999} | set(random.Random(8088).sample(range(10000), 60)))
t0 = time.time()
print(f"\n[2] every DD 00-99 x MM 00-99 for {len(years)} years (incl. 0000, 1900, 2000, 2100, 9999)")
n2 = 0
for y in years:
    for mm in range(100):
        for dd in range(100):
            ok, _ = rom_check(dd, mm, y)
            n2 += 1
            if ok != ref_valid(dd, mm, y):
                fail(f"{dd:02d}/{mm:02d}/{y:04d} ROM says {'valid' if ok else 'invalid'}")
print(f"    {n2} entries, {time.time() - t0:.0f} s")

# ---------------------------------------------------------------- 3. edge cases of every year
t0 = time.time()
print("\n[3] every year 0000-9999: day 00, last day, last day + 1 of each month, month 00 and 13")
n3 = 0
for y in range(10000) if not QUICK else range(1890, 2110):
    cases = [(1, 0), (1, 13), (29, 2), (30, 2)]
    for mm in range(1, 13):
        cases += [(0, mm), (28, mm), (29, mm), (30, mm), (31, mm), (32, mm)]
    for dd, mm in cases:
        ok, _ = rom_check(dd, mm, y)
        n3 += 1
        if ok != ref_valid(dd, mm, y):
            fail(f"{dd:02d}/{mm:02d}/{y:04d} ROM says {'valid' if ok else 'invalid'}")
print(f"    {n3} entries, {time.time() - t0:.0f} s")

# ---------------------------------------------------------------- 4. named cases from the review
print("\n[4] named cases")
named = [(0, 1, 2000, False), (31, 4, 2000, False), (31, 6, 2000, False), (31, 9, 2000, False),
         (31, 11, 2000, False), (30, 4, 2000, True), (29, 2, 1900, False), (29, 2, 2100, False),
         (29, 2, 2000, True), (29, 2, 2024, True), (29, 2, 2023, False), (1, 1, 0, False),
         (31, 12, 9999, True), (1, 1, 1, True)]
for dd, mm, y, want in named:
    ok, _ = rom_check(dd, mm, y)
    tag = "ok " if ok == want else "BAD"
    print(f"    {tag} {dd:02d}/{mm:02d}/{y:04d} -> {'valid' if ok else 'INVALID DATE'}")
    if ok != want:
        fail(f"named {dd:02d}/{mm:02d}/{y:04d}")
_, a = rom_check(15, 7, 1998)
_, b = rom_check(11, 12, 2026)
print(f"    15/07/1998 -> 11/12/2026 = {b - a} days (Phase 11 board result: 10376)")
if b - a != 10376:
    fail("Phase 11 example")
_, a = rom_check(1, 1, 1)
_, b = rom_check(31, 12, 9999)
span = b - a
print(f"    largest possible result 01/01/0001 -> 31/12/9999 = {span} days")
if span != datetime.date(9999, 12, 31).toordinal() - 1:
    fail("largest span")

# ---------------------------------------------------------------- 5. decimal printing
t0 = time.time()
values = list(range(200001 if not QUICK else 20001))
for k in range(1, 10):
    p = 10 ** k
    values += [p - 1, p, p + 1]
values += [span, span - 1, 0xFFFF, 0x10000, 0x10001, 0x7FFFFFFF, 0xFFFFFFFF, 0xFFFFFFFE]
rnd = random.Random(88)
values += [rnd.randrange(1 << 32) for _ in range(100000 if not QUICK else 5000)]
values += [rnd.randrange(span + 1) for _ in range(100000 if not QUICK else 5000)]
print(f"\n[5] print_u32 (the LCD result) for {len(values)} numbers: 0..200000, every 10^k +-1, "
      "largest result, random 32-bit")
for v in values:
    got = rom_print(v)
    if got != str(v):
        fail(f"print_u32({v}) printed {got!r}")
print(f"    {time.time() - t0:.0f} s")

# ---------------------------------------------------------------- result
total = n1 + n2 + n3 + len(named) + len(values)
print(f"\n{total} checks, {len(fails)} failed")
print("RESULT: PASS" if not fails else "RESULT: FAIL")
sys.exit(1 if fails else 0)
