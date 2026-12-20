"""Run a ROM image at real 8088 speed: unicorn executes the exact bytes, and every
instruction is charged its Intel-published 8088 clock count, so emulated time is the
time the real 5 MHz chip needs (a lower bound: prefetch-queue stalls on the 8-bit bus
can only make a real 8088 slower, never faster).

Attached models (all from hardware/wiring.md):
  8255A at ports 00h-03h, LCD HD44780 on PA (data), PB0 (RS), PB2 (E)
  4x4 keypad on PC0-PC3 (rows, outputs) / PC4-PC7 (columns, 10k pull-ups), with
  an electrical model of the row parts (1N4148, Schottky, or 1k resistor) and
  a time-varying contact model for each key (bounce, holds, dropouts).

Used by tools/verify_realspeed.py. Needs: pip install unicorn
"""
import random
import re

from unicorn import Uc, UC_ARCH_X86, UC_MODE_16, UC_HOOK_CODE, UC_HOOK_INSN
from unicorn.x86_const import (UC_X86_REG_CS, UC_X86_REG_IP, UC_X86_REG_CL,
                               UC_X86_INS_IN, UC_X86_INS_OUT)

CLK_HZ = 5_000_000          # 15 MHz crystal / 3 (8284A)
ROM_BASE = 0xFE000
KEYS = "123A456B789C*0#D"   # index = row*4 + col (programs/days_lived.S key_table)


# ================================================================ 8088 clock counts
# Intel 8086 Family User's Manual / 8088 data sheet, instruction timing table.
# 8088: +4 clocks for every 16-bit memory transfer (8-bit bus). EA = effective-address time.
def ea_clocks(mem):
    inner = mem.strip("[]").replace(" ", "")
    parts = inner.split("+")
    regs = [p for p in parts if p in ("bx", "bp", "si", "di")]
    disp = [p for p in parts if p not in ("bx", "bp", "si", "di")]
    if not regs:
        return 6                                   # direct address
    if len(regs) == 1:
        return 9 if disp else 5                    # [reg+disp] / [reg]
    return (11 if disp else 7) + (1 if set(regs) in ({"bp", "di"}, {"bx", "si"}) else 0)


R8 = {"al", "ah", "bl", "bh", "cl", "ch", "dl", "dh"}
R16 = {"ax", "bx", "cx", "dx", "si", "di", "sp", "bp"}
SREG = {"cs", "ds", "es", "ss"}
ALU = {"add", "sub", "adc", "sbb", "and", "or", "xor", "cmp", "test"}


def kind(op):
    op = op.strip()
    if op in R8:
        return "r8"
    if op in R16:
        return "r16"
    if op in SREG:
        return "sreg"
    if "[" in op:
        return "m16" if op.startswith("word") else "m8"
    return "imm"


def clocks(text, opcode):
    """(base clocks, extra if branch taken, shift-by-CL flag) for one instruction."""
    t = re.sub(r"\s+", " ", text.split("#")[0].strip())
    mn, _, rest = t.partition(" ")
    ops = [o.strip() for o in re.split(r",(?![^\[]*\])", rest)] if rest else []
    ops = [re.sub(r"^(word|byte) ptr ", lambda m: m.group(1) + " ", o) for o in ops]
    ks = [kind(o) for o in ops]
    mem = next((o for o in ops if "[" in o), None)
    ea = ea_clocks(mem[mem.index("["):]) if mem else 0
    w = 4 if "m16" in ks else 0                    # one 16-bit transfer on the 8-bit bus

    if mn in ("cli", "sti", "cld", "std", "clc", "stc", "cmc"):
        return 2, 0, False
    if mn == "nop":
        return 3, 0, False
    if mn == "mov":
        if opcode in (0xA0, 0xA1, 0xA2, 0xA3):      # accumulator <-> direct address
            return 10 + w, 0, False
        a, b = ks
        if a in ("r8", "r16") and b in ("r8", "r16"):
            return 2, 0, False
        if "sreg" in ks:
            return 2, 0, False
        if a in ("r8", "r16") and b == "imm":
            return 4, 0, False
        if a.startswith("m") and b == "imm":
            return 10 + ea + w, 0, False
        if a.startswith("m"):
            return 9 + ea + w, 0, False
        return 8 + ea + w, 0, False
    if mn in ALU:
        a, b = ks
        if mn == "test":
            return (4 if b == "imm" else 3), 0, False
        if a in ("r8", "r16") and b in ("r8", "r16"):
            return 3, 0, False
        if a in ("r8", "r16") and b == "imm":
            return 4, 0, False
        if a in ("r8", "r16"):
            return 9 + ea + w, 0, False             # reg, mem
        if mn == "cmp":
            return (10 if b == "imm" else 9) + ea + w, 0, False
        return (17 if b == "imm" else 16) + ea + 2 * w, 0, False   # mem op= : read + write
    if mn in ("inc", "dec"):
        if ks[0] == "r16":
            return 2, 0, False
        if ks[0] == "r8":
            return 3, 0, False
        return 15 + ea + 2 * w, 0, False
    if mn == "not":
        return 3, 0, False
    if mn in ("shl", "shr", "sal", "sar"):
        return (8, 0, True) if ops[1] == "cl" else (2, 0, False)
    if mn == "mul":
        return (70 if ks[0] == "r8" else 118), 0, False      # minimum of 70-77 / 118-133
    if mn == "div":
        return (80 if ks[0] == "r8" else 144), 0, False      # minimum of 80-90 / 144-162
    if mn == "push":
        return (14 if ks[0] == "sreg" else 15), 0, False     # 10/11 + 4
    if mn == "pop":
        return 12, 0, False                                  # 8 + 4
    if mn == "pushf":
        return 14, 0, False
    if mn == "call":
        return 23, 0, False                                  # 19 + 4 (pushes IP)
    if mn == "ret":
        return 20, 0, False                                  # 16 + 4
    if mn == "jmp":
        return 15, 0, False
    if mn == "loop":
        return 5, 12, False                                  # 17 taken, 5 not taken
    if mn.startswith("j"):
        return 4, 12, False                                  # 16 taken, 4 not taken
    if mn in ("in", "out"):
        return 10, 0, False                                  # byte port, immediate
    if mn == "lodsb":
        return 12, 0, False
    if mn == "xlat":
        return 11, 0, False
    raise ValueError(f"no clock count for: {text}")


def parse_listing(path, code_end):
    """{rom offset: (text, opcode, length)} for every instruction below code_end."""
    rows = []
    for line in open(path, encoding="latin-1"):
        m = re.match(r"\s*\d+\s+([0-9a-f]{4}) ([0-9A-F]+)\s*\t\s*(.*)", line)
        if m:
            a = int(m.group(1), 16)
            if a < code_end:
                rows.append((a, int(m.group(2)[:2], 16), m.group(3).rstrip()))
    rows.sort()
    out = {}
    for i, (a, op, text) in enumerate(rows):
        n = rows[i + 1][0] - a if i + 1 < len(rows) else 1
        out[a] = (text, op, n)
    return out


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


# ================================================================ keypad
class Contact:
    """One key's contact over time: a sorted list of (t_us, closed)."""

    def __init__(self):
        self.edges = [(0.0, False)]

    def closed(self, t):
        state = False
        for te, s in self.edges:
            if te > t:
                break
            state = s
        return state

    def set(self, t, closed):
        self.edges = [e for e in self.edges if e[0] < t] + [(t, closed)]

    def add_bouncy(self, t, closed, bounce_us, rng):
        """Change state at t; for bounce_us after, the contact chatters (50 us-1 ms pieces)."""
        self.edges = [e for e in self.edges if e[0] < t]
        s, te = closed, t
        while te < t + bounce_us:
            self.edges.append((te, s))
            te += rng.uniform(50, 1000)
            s = not s
        self.edges.append((max(te, t + bounce_us), closed))


class Keypad:
    """Electrical model of the 4x4 matrix with its row parts and 10k column pull-ups.

    A pressed key's column carries about (5 V - 0.85 V) / 10k = 0.4 mA into the LOW row.
    row_part (forward drop at 0.4 mA, typical / worst case):
      'diode'    1N4148              0.58 V / 0.65 V
      'schottky' BAT85 / 1N5817 type 0.25 V / 0.30 V
      'resistor' 1 kOhm              0.4 V drop, but a HIGH row also drives the column
    ppi: 'cmos' (82C55A: VOL 0.1 / 0.2 V, VOH 4.4 V) or 'nmos' (8255A-5: VOL 0.1 / 0.2 V,
         VOH as low as 2.4 V). corner: 'typ' or 'worst'.
    A column voltage between VIL 0.8 V and VIH 2.0 V is undefined; it is read as a
    random bit (an adversarial stand-in for an input sitting in its threshold region).
    """
    VIL, VIH = 0.8, 2.0
    VF = {"diode": (0.58, 0.65), "schottky": (0.25, 0.30)}

    def __init__(self, row_part="schottky", ppi="cmos", corner="worst", seed=1):
        self.row_part, self.ppi, self.corner = row_part, ppi, corner
        self.keys = [Contact() for _ in range(16)]
        self.rng = random.Random(seed)
        self.undefined_reads = 0
        self.low_volts = []                 # voltages seen on a column pulled LOW

    def column_volts(self, c, rows_out, t):
        w = self.corner == "worst"
        vol = 0.2 if w else 0.1
        voh = 4.4 if self.ppi == "cmos" else (2.4 if w else 3.5)
        conn = [r for r in range(4) if self.keys[r * 4 + c].closed(t)]
        if self.row_part in self.VF:
            vf = self.VF[self.row_part][1 if w else 0]
            if any(not (rows_out >> r) & 1 for r in conn):
                return vol + vf
            return 5.0
        num, den = 5.0 / 10e3, 1 / 10e3
        for r in conn:
            v = voh if (rows_out >> r) & 1 else vol
            num += v / 1e3
            den += 1 / 1e3
        return num / den

    def read_columns(self, rows_out, t):
        bits = 0
        for c in range(4):
            v = self.column_volts(c, rows_out, t)
            if v <= self.VIL:
                hi = 0
            elif v >= self.VIH:
                hi = 1
            else:
                self.undefined_reads += 1
                self.low_volts.append(v)
                hi = self.rng.getrandbits(1)
            bits |= hi << c
        return bits


# ================================================================ LCD (HD44780, write-only)
class LCD:
    # Worst-case execution times: datasheet values at fosc = 270 kHz, scaled to the
    # slowest guaranteed oscillator (190 kHz, HD44780U at 5 V, Rf = 91k).
    SLOW = 270 / 190
    T_EXEC = 37 * SLOW + 4            # us, normal instruction / data write (+ tADD 4 us)
    T_CLEAR = 1520 * SLOW             # us, clear display / return home

    def __init__(self):
        self.ddram = [" "] * 128
        self.addr = 0
        self.busy_until = 0.0
        self.writes = []              # (t_us, rs, value)
        self.violations = []
        self.init_seq = 0             # counts the three 0x30 resets
        self.min_slack = {}           # rule -> smallest margin seen (us)

    def _slack(self, rule, slack):
        self.min_slack[rule] = min(self.min_slack.get(rule, 1e18), slack)
        if slack < 0:
            self.violations.append(f"{rule}: short by {-slack:.1f} us")

    def strobe(self, t, rs, value):
        """E falling edge at time t (us)."""
        if not self.writes:
            self._slack("power-up >= 40 ms before first write", t - 40000)
        else:
            rule = self.next_rule
            self._slack(rule, t - self.busy_until)
        self.writes.append((t, rs, value))
        if rs:
            self.ddram[self.addr & 0x7F] = chr(value)
            self.addr = (self.addr + 1) & 0x7F
            self.busy_until, self.next_rule = t + self.T_EXEC, "data write done (41 us worst)"
            return
        if value == 0x30 and self.init_seq < 3:
            self.init_seq += 1
            wait = {1: 4100, 2: 100, 3: self.T_EXEC}[self.init_seq]
            self.busy_until = t + wait
            self.next_rule = {1: "after 1st 0x30: 4.1 ms", 2: "after 2nd 0x30: 100 us",
                              3: "command done (57 us worst)"}[self.init_seq]
            return
        if value == 0x01:
            self.ddram = [" "] * 128
            self.addr = 0
        elif value & 0x80:
            self.addr = value & 0x7F
        slow = value in (0x01, 0x02, 0x03)
        self.busy_until = t + (self.T_CLEAR if slow else self.T_EXEC)
        self.next_rule = "clear/home done (2.16 ms worst)" if slow else "command done (57 us worst)"

    def line(self, n):
        base = 0x00 if n == 1 else 0x40
        return "".join(self.ddram[base:base + 16]).rstrip()


# ================================================================ machine
class Board:
    def __init__(self, rom, lst_path, keypad, slowdown=1.0):
        self.L = labels(lst_path)
        code_end = self.L.get("key_table", 0x1FF0)
        self.ins = parse_listing(lst_path, code_end)
        self.cost = {}
        for a, (text, op, n) in self.ins.items():
            self.cost[a] = clocks(text, op)
        # reset vector at 1FF0h: JMP FAR FE00:0000 (15 clocks)
        self.cost[0x1FF0] = (15, 0, False)
        self.ins[0x1FF0] = ("jmp far", 0xEA, 5)
        self.slowdown = slowdown
        self.kp, self.lcd = keypad, LCD()
        self.cyc = 0
        self.prev = None             # (addr, len, taken_extra)
        self.port = {0: 0, 1: 0, 2: 0x0F, 3: 0}
        self.e_high_since = None
        self.min_gap = {}            # bus-level OUT-to-OUT gaps (us)
        self.last_out = {}
        self.stop_at = None
        self.durations = {}          # routine -> list of (start us, length us), CALL to RET done
        self.mu = Uc(UC_ARCH_X86, UC_MODE_16)
        self.mu.mem_map(0x00000, 0x10000)
        self.mu.mem_map(ROM_BASE, 0x2000)
        self.mu.mem_write(ROM_BASE, rom)
        self.mu.hook_add(UC_HOOK_CODE, self._code, None, ROM_BASE, ROM_BASE + 0x1FFF)
        self.mu.hook_add(UC_HOOK_INSN, self._in, None, 1, 0, UC_X86_INS_IN)
        self.mu.hook_add(UC_HOOK_INSN, self._out, None, 1, 0, UC_X86_INS_OUT)
        # time the delay routines: from their first instruction to the end of their RET
        self.entry, self.exit, self.open = {}, {}, {}
        for n in ("delay_short", "delay_ms"):
            if n in self.L:
                a = self.L[n]
                self.entry[a] = n
                self.exit[min(x for x, v in self.ins.items() if x > a and v[0].strip() == "ret")] = n
        self.pc = 0x1FF0

    # time in microseconds at the current instruction
    @property
    def t(self):
        return self.cyc * self.slowdown / CLK_HZ * 1e6

    def _code(self, uc, address, size, user):
        a = address - ROM_BASE
        if self.prev is not None:
            pa, pn, extra = self.prev
            if extra and a != pa + pn:
                self.cyc += extra
        entered_by_call = self.prev is not None and self.ins[self.prev[0]][0].lstrip().startswith("call")
        if self.stop_at is not None and self.t >= self.stop_at:
            uc.emu_stop()                 # resume point is read back from IP
            self.prev = None
            return
        base, extra, by_cl = self.cost[a]
        if by_cl:
            base += 4 * uc.reg_read(UC_X86_REG_CL)
        if a in self.entry and entered_by_call:     # delay_ms shares its address with a loop label
            self.open[self.entry[a]] = self.cyc
        self.cyc += base
        if a in self.exit:
            n = self.exit[a]
            t0 = self.open.pop(n) * self.slowdown / CLK_HZ * 1e6
            self.durations.setdefault(n, []).append((t0, self.t - t0))
        self.prev = (a, self.ins[a][2], extra)

    def _in(self, uc, port, size, user):
        if port == 2:
            rows = self.port[2] & 0x0F
            return (self.kp.read_columns(rows, self.t) << 4) | rows
        return 0xFF

    def _out(self, uc, port, size, value, user):
        t = self.t
        value &= 0xFF
        if port == 1:
            old = self.port[1]
            if not (old & 0x04) and (value & 0x04):            # E rising
                self.e_rise = t
                self._gap("RS/data set up before E rises (>= 0.14 us + 8255 0.35 us)",
                          t - max(self.last_out.get(0, -1e9), self.last_rs_change))
            if (old & 0x04) and not (value & 0x04):            # E falling
                self._gap("E high width (>= 0.45 us + 8255 0.35 us)", t - self.e_rise)
                self.lcd.strobe(t, old & 0x01, self.port[0])
            if (old ^ value) & 0x01:
                self.last_rs_change = t
        self.port[port] = value
        self.last_out[port] = t

    last_rs_change = -1e9
    e_rise = 0.0

    def _gap(self, rule, us):
        self.min_gap[rule] = min(self.min_gap.get(rule, 1e18), us)

    def run_until(self, t_us):
        """Run the program until emulated time t_us."""
        self.stop_at = t_us
        while self.t < t_us:
            self.mu.reg_write(UC_X86_REG_CS, ROM_BASE >> 4)
            self.mu.reg_write(UC_X86_REG_IP, self.pc)
            self.mu.emu_start(ROM_BASE + self.pc, 0)
            self.pc = self.mu.reg_read(UC_X86_REG_IP)

    def ram(self, addr, n=1):
        return bytes(self.mu.mem_read(addr, n))
