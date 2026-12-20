"""Real-speed checks of the exact days_lived.bin: LCD timing, delays, and real keypads.

  [T] Timing at real 8088 speed. A full session (with an invalid date and a
      "before birth" error) runs with every instruction charged its Intel 8088 clock
      count at 5 MHz, the fastest the real chip can go. Every LCD write is checked
      against the HD44780 worst-case times, and the delay routines are measured.
  [K] Real keys. Each key's contact bounces (random chatter on press and release),
      is held long, tapped short, drops out while held, or is pressed together with
      a second key. The keypad's row parts are modelled electrically (1N4148,
      Schottky or 1 kOhm, with an 82C55A or 8255A-5). Each gesture must give exactly
      one digit, and whole sessions typed with bouncing keys must give 10376.
  [B] Memory and I/O access-time budget for a 5 MHz 8088 with no wait states.

Usage:  python tools/verify_realspeed.py [build/days_lived.bin] [--quick]
Needs:  pip install unicorn
"""
import hashlib
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from realspeed_8088 import Board, Keypad, KEYS, CLK_HZ  # noqa: E402

RELEASE_SHA256 = "6a4fe90c6d639d2ad7800c49a8f81b66f361ee8f00630a7c276d577c9e094299"
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
args = [a for a in sys.argv[1:] if not a.startswith("--")]
QUICK = "--quick" in sys.argv
bin_path = args[0] if args else os.path.join(root, "build", "days_lived.bin")
lst_path = os.path.splitext(bin_path)[0] + ".lst"
rom = open(bin_path, "rb").read()
sha = hashlib.sha256(rom).hexdigest()
print(f"ROM {bin_path}: SHA-256 {sha}")
print("  matches release v1.0" if sha == RELEASE_SHA256 else "  WARNING: not the release v1.0 image")

NDIG, BUF = 0x0208, 0x0200
MS = 1000.0
fails, notes = [], []


def fail(msg):
    fails.append(msg)
    print("  FAIL:", msg)


def new_board(row_part="schottky", ppi="cmos", corner="worst", seed=1, slowdown=1.0):
    kp = Keypad(row_part, ppi, corner, seed)
    b = Board(rom, lst_path, kp, slowdown)
    b.run_until(1200 * MS * slowdown)                 # power-up, LCD init, first prompt drawn
    return b


def digits(b):
    n = b.ram(NDIG)[0]
    return b.ram(BUF, n).decode("latin-1") if n <= 8 else "?" * n


def schedule(b, rng, key, down, up, bounce):
    """Key `key` closes at `down` and opens at `up` (us), each with up to `bounce` us chatter."""
    c = b.kp.keys[KEYS.index(key)]
    c.add_bouncy(down, True, rng.uniform(0, bounce) if bounce else 0, rng)
    c.add_bouncy(up, False, rng.uniform(0, bounce) if bounce else 0, rng)


def type_text(b, text, rng, hold=(60, 200), gap=(80, 300), bounce_ms=0.0, wait_ms=None):
    """Type `text` like a person: random hold and gap times; returns when done."""
    t = b.t + 50 * MS
    for ch in text:
        h = rng.uniform(*hold) * MS
        schedule(b, rng, ch, t, t + h, bounce_ms * MS)
        t += h + rng.uniform(*gap) * MS
        if ch == "#":
            t += 200 * MS                              # screen change
        b.run_until(t)
    b.run_until(t + (wait_ms if wait_ms is not None else 300) * MS)


# ================================================================ [T] timing at real speed
print("\n[T] LCD timing and delays at real 8088 speed (5 MHz, Intel clock counts)")
t0 = time.time()
b = new_board()
rng = random.Random(1)
first_write = b.lcd.writes[0][0] if b.lcd.writes else None
type_text(b, "31042000#", rng, wait_ms=1500)                   # invalid: 31 April
inv_shown = [w for w in b.lcd.writes if w[1] == 1 and chr(w[2]) == "I"]
type_text(b, "15071998#", rng)
type_text(b, "01011990#", rng, wait_ms=1500)                   # before birth
type_text(b, "11122026#", rng, wait_ms=500)
l1, l2 = b.lcd.line(1), b.lcd.line(2)
print(f"    screen: '{l1}' / '{l2}'   ({time.time() - t0:.0f} s)")
if (l1, l2) != ("DAYS LIVED:", "10376"):
    fail(f"timing session ended with '{l1}' / '{l2}'")

ds = [d for _, d in b.durations.get("delay_short", [])]
dm = b.durations.get("delay_ms", [])
print(f"    {len(b.lcd.writes)} LCD writes, {len(b.lcd.violations)} violations")
for v in b.lcd.violations[:10]:
    fail("LCD " + v)
print("    HD44780 rule (worst-case oscillator 190 kHz)           needed      shortest seen  margin")
need = {"power-up >= 40 ms before first write": 40000, "after 1st 0x30: 4.1 ms": 4100,
        "after 2nd 0x30: 100 us": 100, "command done (57 us worst)": 37 * 270 / 190 + 4,
        "clear/home done (2.16 ms worst)": 1520 * 270 / 190, "data write done (41 us worst)": 37 * 270 / 190 + 4}
timing_rows = []
for rule, slack in b.lcd.min_slack.items():
    n = need[rule]
    seen = n + slack
    timing_rows.append((rule, n, seen))
    print(f"      {rule:46s} {n / 1000:9.3f} ms {seen / 1000:9.3f} ms   x{seen / n:6.1f}")
print("    8255A -> LCD bus timing (OUT to OUT, less 0.35 us 8255A output delay)")
for rule, us in b.min_gap.items():
    worst = us - 0.35
    print(f"      {rule:55s} {worst:6.2f} us")
    req = 0.14 if "set up" in rule else 0.45
    if worst < req:
        fail(f"{rule}: {worst:.2f} us")
print("    measured delay routines (entry to RET, 5 MHz):")
print(f"      delay_short (after every LCD write)   {min(ds) / 1000:8.3f} ms  (designed >= 7.0 ms)")
per_ms = [d / n for (s, d), n in zip(dm, [1] * len(dm))]
deb = [d for s, d in dm if d < 100 * MS]
err = [d for s, d in dm if d > 500 * MS]
print(f"      debounce delay_ms(20)                 {min(deb) / 1000:8.3f} ms")
print(f"      error message delay_ms(1000)          {min(err) / 1000:8.1f} ms")
print(f"      power-up wait before first LCD write  {first_write / 1000:8.1f} ms  (needs >= 40 ms)")
summary_T = dict(delay_short=min(ds), debounce=min(deb), error=min(err), power=first_write)

# same session with the CPU at half speed (worst prefetch stalls): must still work
b2 = new_board(slowdown=2.0)
type_text(b2, "15071998#11122026#", random.Random(2), hold=(150, 250), gap=(250, 400), wait_ms=600)
print(f"    at half speed: '{b2.lcd.line(1)}' / '{b2.lcd.line(2)}', LCD violations {len(b2.lcd.violations)}")
if (b2.lcd.line(1), b2.lcd.line(2)) != ("DAYS LIVED:", "10376") or b2.lcd.violations:
    fail("half-speed session")

# ================================================================ [K] real keys
print("\n[K] real keys: bounce, holds, short taps, dropouts, two keys at once")
configs = [("schottky", "cmos", "worst"), ("schottky", "nmos", "worst"),
           ("diode", "cmos", "typ"), ("diode", "cmos", "worst"),
           ("resistor", "cmos", "worst"), ("resistor", "nmos", "worst")]
if QUICK:
    configs = configs[:1] + configs[3:5]

# gesture: (name, [(key, down ms, up ms)], keys pressed, how many digits may result).
# A gesture passes when every typed digit is one of its keys, no digit repeats, and the
# count is in range: one key -> exactly 1; two keys -> 1 or 2 (both, in order, is ideal).
gestures = [
    ("tap 100 ms", [("5", 0, 100)], "5", 1),
    ("tap 30 ms", [("5", 0, 30)], "5", 1),
    ("hold 3 s", [("5", 0, 3000)], "5", 1),
    ("hold 1.5 s with 1 ms dropouts", "dropout", "5", 1),
    ("same row together", [("4", 0, 150), ("5", 2, 150)], "45", 2),
    ("same column together", [("2", 0, 150), ("5", 2, 150)], "25", 2),
    ("diagonal together", [("1", 0, 150), ("5", 2, 150)], "15", 2),
    ("roll same column, first up first", [("2", 0, 200), ("5", 100, 300)], "25", 2),
    ("roll same column, second up first", [("2", 0, 300), ("5", 100, 200)], "25", 2),
    ("roll other column, first up first", [("1", 0, 200), ("5", 100, 300)], "15", 2),
    ("roll other column, second up first", [("1", 0, 300), ("5", 100, 200)], "15", 2),
]
seeds = range(3) if not QUICK else range(1)
results = {}
for cfg in configs:
    t0 = time.time()
    tag = "/".join(cfg)
    bad = []
    for name, keys, allowed, want in gestures:
        outs = set()
        for seed in seeds:
            b = new_board(*cfg, seed=seed)
            rng = random.Random(seed * 101 + 7)
            t = b.t + 20 * MS
            if keys == "dropout":
                c = b.kp.keys[KEYS.index("5")]
                c.add_bouncy(t, True, rng.uniform(0, 5 * MS), rng)
                for k in range(1, 30):
                    tt = t + k * 50 * MS + rng.uniform(0, 20 * MS)
                    c.edges += [(tt, False), (tt + 1 * MS, True)]
                c.add_bouncy(t + 1500 * MS, False, rng.uniform(0, 5 * MS), rng)
                end = t + 1500 * MS
            else:
                for k, d, u in keys:
                    schedule(b, rng, k, t + d * MS, t + u * MS, 5 * MS)
                end = t + max(u for _, _, u in keys) * MS
            b.run_until(end + 400 * MS)
            got = digits(b)
            outs.add(got)
            ok = (1 <= len(got) <= want and len(set(got)) == len(got)
                  and all(ch in allowed for ch in got))
            if not ok:
                bad.append(f"{name} (seed {seed}): typed '{got}'")
        results[(tag, name)] = sorted(outs)
    # whole sessions typed with bouncing keys
    for seed, bounce in [(11, 8.0), (12, 8.0), (13, 15.0)][: (3 if not QUICK else 1)]:
        b = new_board(*cfg, seed=seed)
        type_text(b, "15071998#11122026#", random.Random(seed), hold=(40, 250), gap=(40, 250),
                  bounce_ms=bounce, wait_ms=600)
        if (b.lcd.line(1), b.lcd.line(2)) != ("DAYS LIVED:", "10376"):
            bad.append(f"session with {bounce:.0f} ms bounce (seed {seed}): "
                       f"'{b.lcd.line(1)}' / '{b.lcd.line(2)}' digits '{digits(b)}'")
        results[(tag, f"session {bounce:.0f} ms bounce s{seed}")] = [b.lcd.line(2)]
    if tag == "schottky/cmos/worst":
        status = "PASS (recommended parts)" if not bad else f"{len(bad)} FAIL (recommended parts)"
    else:
        status = ("works" if not bad else
                  f"{len(bad)} problems - expected, these parts are not recommended")
    print(f"    {tag:24s} {status}   ({time.time() - t0:.0f} s)")
    for x in bad:
        print("        ", x)
    results[(tag, "_bad")] = bad

# The recommended build must pass every gesture; other builds are reported.
recommended = "schottky/cmos/worst"
for x in results[(recommended, "_bad")]:
    fail(f"{recommended}: {x}")
print("\n    gesture results (digits typed, all seeds):")
names = [g[0] for g in gestures]
for name in names:
    row = "  ".join(f"{'/'.join(c)[:14]:>14s}:{','.join(results[('/'.join(c), name)]):5s}" for c in configs)
    print(f"      {name:36s} {row}")

# fast typing: how quickly can keys follow each other before one is lost?
# (after accepting a key the program spends ~105 ms debouncing and redrawing line 2
# without scanning; a key pressed AND released inside that window is not seen)
print("\n    fast typing on the recommended build, 8 keys '12345678', no bounce:")
print("      hold \\ gap   " + "".join(f"{g:>8d} ms" for g in (20, 50, 100, 150)))
fast = {}
for hold in (40, 80, 120):
    row = []
    for gap in (20, 50, 100, 150):
        b = new_board()
        type_text(b, "12345678", random.Random(0), hold=(hold, hold), gap=(gap, gap), wait_ms=400)
        got = digits(b)
        fast[(hold, gap)] = got
        row.append(f"{len(got)}/8 ok" if got == "12345678" else f"{got or '-':>8s}")
    print(f"      {hold:4d} ms     " + "".join(f"{r:>11s}" for r in row))

# ================================================================ [B] bus access-time budget
print("\n[B] access-time budget, 5 MHz 8088, no wait states (data sheet worst cases)")
T = 1e9 / CLK_HZ                    # 200 ns
TCLAV, TCLRL, TDVCL, TCLLH = 110, 165, 30, 80      # Intel 8088 (5 MHz) A.C. characteristics
LS373_DQ, LS373_GQ, LS138, LS245 = 18, 30, 41, 12  # 74LS max: latch D->Q, LE->Q, '138 A->Y, '245 A->B
addr_at_latch = max(TCLAV + LS373_DQ, TCLLH + LS373_GQ)
sample = 3 * T - TDVCL - LS245                     # data must reach the 8088 side of the '245
rd_low = T + TCLRL
budget = []


def chk(name, ready, need_by):
    margin = need_by - ready
    budget.append((name, ready, margin))
    print(f"    {name:52s} data at {ready:5.0f} ns, needed by {need_by:4.0f} ns: margin {margin:+5.0f} ns")
    return margin


chk("6264 RAM, 150 ns, from address (tAA 150)", addr_at_latch + 150, sample)
chk("6264 RAM, from chip select via '138 (tCS 150)", addr_at_latch + LS138 + 150, sample)
chk("6264 RAM, from RD (tOE 70)", rd_low + 70, sample)
chk("AT28C64B-15, from address (tACC 150)", addr_at_latch + 150, sample)
chk("AT28C64B-15, from chip select via '138 (tCE 150)", addr_at_latch + LS138 + 150, sample)
chk("AT28C64B-15, from RD (tOE 70)", rd_low + 70, sample)
m_c = chk("82C55A (tRD 120)", rd_low + 120, sample)
m_5 = chk("8255A-5 / 82C55A-5 (tRD 200)", rd_low + 200, sample)
if m_c < 0:
    fail("82C55A read budget")
if m_5 < 0:
    notes.append(f"8255A-5 / 82C55A-5 read: worst-case margin {m_5:+.0f} ns (all parts at their "
                 "limits at once); the 82C55A (120 ns) has a positive margin")
print("    write side: 8088 WR pulse >= 2T-60 = 340 ns; 6264 needs tWP 90 ns; "
      "8255A-5 tWW 300 ns, 82C55A 100 ns: all met")

print()
for n in notes:
    print("NOTE:", n)
print(f"{len(fails)} failed checks")
print("RESULT: PASS" if not fails else "RESULT: FAIL")
sys.exit(1 if fails else 0)
