"""Draw the full circuit diagram (net-label schematic) of the 8088 board.

Every pin of every part is drawn, in its real DIP position, with a short wire
ending in a net label. Pins that carry the same label are connected.

The connections are read from rtl/breadboard/breadboard_8088.v (the same file
the tests use), so the drawing cannot disagree with the tested model. The one
addition is RV1, the LCD contrast trimmer, which the Verilog leaves out
(LCD pin 3 is "open" there because it has no effect on the logic).

Writes final_documentation/figures/sheetN.pdf (for LaTeX) and sheetN.png (for Word).

Usage:  python tools/make_schematic.py
"""
import re
import sys
from collections import defaultdict
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle, Arc, Polygon, FancyBboxPatch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import netlist_report as nr  # noqa: E402

ROOT = nr.ROOT
OUT = ROOT / "final_documentation" / "figures"

# Contrast trimmer: not in the Verilog (no logic effect), but on the real board.
EXTRA_NET_FOR_LCD_VO = "LCD_VO"

FONT = 6.2
PITCH = 0.2          # inch between pins (drawing, not real 0.1")
STUB = 0.28          # wire from chip edge to the label
SHEET_W, SHEET_H = 7.2, 9.9


# ------------------------------------------------------------------ helpers
def load():
    insts = nr.parse(nr.SRC.read_text(encoding="utf-8"))
    parts = {name: (mtype, ports) for mtype, name, ports in insts}
    # add the contrast trimmer to LCD pin 3
    mtype, ports = parts["LCD1"]
    ports = dict(ports)
    ports["pin3"] = EXTRA_NET_FOR_LCD_VO
    parts["LCD1"] = (mtype, ports)
    parts["RV1"] = ("trimmer", {"end1": "VCC", "wiper": EXTRA_NET_FOR_LCD_VO, "end2": "GND"})
    return parts


def bar(name, bold=False):
    """Active-low name 'RD_N' -> overlined RD; 'DT/R_N' -> DT/overline(R)."""
    if not name.endswith("_N"):
        return name
    base = name[:-2]
    head, sep, last = base.rpartition("/")
    font = "mathbf" if bold else "mathrm"
    return f"{head}{sep}" + "$\\overline{\\" + font + "{" + last.replace("_", r"\_") + "}}$"


def net_color(net):
    if net == "VCC":
        return "#c0392b"
    if net == "GND":
        return "#222222"
    if re.fullmatch(r"AD\d", net):
        return "#008080"
    if re.fullmatch(r"D\d", net):
        return "#1e8449"
    if re.fullmatch(r"(LA\d+|A\d+|A\d+_S\d)", net):
        return "#1f4fbf"
    if re.fullmatch(r"(PA\d|PC\d|LCD_\w+|KROW\d|KCOL\d)", net):
        return "#7d3c98"
    return "#b9640a"     # control, clock, reset, chip selects


USED = defaultdict(list)   # net -> list of "ref pin" drawn (for the self-check)


def label(ax, x, y, net, side):
    """Net label at (x, y). side='left' means the label extends to the left."""
    if net is None:
        # no-connect cross
        d = 0.045
        ax.plot([x - d, x + d], [y - d, y + d], color="#888", lw=0.8)
        ax.plot([x - d, x + d], [y + d, y - d], color="#888", lw=0.8)
        ax.text(x + (-0.08 if side == "left" else 0.08), y, "n.c.", fontsize=FONT - 0.8,
                color="#888", ha="right" if side == "left" else "left", va="center", style="italic")
        return
    c = net_color(net)
    ax.text(x + (-0.03 if side == "left" else 0.03), y, bar(net, bold=True), fontsize=FONT, color=c,
            ha="right" if side == "left" else "left", va="center", fontweight="bold",
            bbox=dict(boxstyle="round,pad=0.18", fc="white", ec=c, lw=0.6))


def chip(ax, x, ytop, ref, width=1.25, title=None):
    """DIP chip: pin 1 top-left, counting down the left and up the right."""
    mtype, ports = PARTS[ref]
    names = nr.PIN_NAMES[mtype]
    n = len(names)
    half = n // 2
    h = (half + 1) * PITCH
    ax.add_patch(Rectangle((x, ytop - h), width, h, fill=True, fc="#fbfbf4", ec="black", lw=1.1))
    ax.add_patch(Arc((x + width / 2, ytop), 0.22, 0.22, theta1=180, theta2=360, lw=0.9))  # notch
    ax.text(x + width / 2, ytop + 0.1, title or f"{ref}  {nr.PART_LABEL[mtype]}",
            ha="center", va="bottom", fontsize=FONT + 2, fontweight="bold")
    for i in range(1, n + 1):
        if i <= half:
            y, side, xe = ytop - i * PITCH, "left", x
        else:
            y, side, xe = ytop - (n + 1 - i) * PITCH, "right", x + width
        net = ports.get(f"pin{i}")
        sgn = -1 if side == "left" else 1
        ax.plot([xe, xe + sgn * STUB], [y, y], color="black", lw=0.8)
        ax.text(xe + sgn * 0.04, y + 0.035, str(i), fontsize=FONT - 1.2, color="#555",
                ha="right" if side == "left" else "left", va="bottom")
        ax.text(xe - sgn * 0.05, y, bar(names[i - 1]), fontsize=FONT, va="center",
                ha="left" if side == "left" else "right")
        label(ax, xe + sgn * STUB, y, net, side)
        if net:
            USED[net].append(f"{ref} pin {i}")
    return ytop - h


def connector(ax, x, ytop, ref, title, pin_label=None):
    """Single-row connector (LCD, keypad): pins down the left side only."""
    mtype, ports = PARTS[ref]
    names = nr.PIN_NAMES[mtype]
    n = len(names)
    h = (n + 1) * PITCH
    width = 0.95
    ax.add_patch(Rectangle((x, ytop - h), width, h, fc="#f2f6fb", ec="black", lw=1.1))
    ax.text(x + width / 2, ytop + 0.1, title, ha="center", va="bottom", fontsize=FONT + 2, fontweight="bold")
    for i in range(1, n + 1):
        y = ytop - i * PITCH
        net = ports.get(f"pin{i}")
        ax.plot([x, x - STUB], [y, y], color="black", lw=0.8)
        ax.text(x - 0.04, y + 0.035, str(i), fontsize=FONT - 1.2, color="#555", ha="right", va="bottom")
        ax.text(x + 0.05, y, (pin_label or {}).get(i, bar(names[i - 1])), fontsize=FONT, va="center", ha="left")
        label(ax, x - STUB, y, net, "left")
        if net:
            USED[net].append(f"{ref} pin {i}")
    return ytop - h


# ------------------------------------------------------------- two-terminal parts
def two_term(ax, x, y, ref, kind, value, n1, n2, t1="pin1", t2="pin2"):
    """Horizontal part from x to x+1.0 at height y, net labels on both ends."""
    L = 1.0
    a, b = x + 0.3, x + L - 0.3          # symbol body between a and b
    ax.plot([x, a], [y, y], color="black", lw=0.8)
    ax.plot([b, x + L], [y, y], color="black", lw=0.8)
    m = (a + b) / 2
    if kind == "R":
        ax.add_patch(Rectangle((a, y - 0.05), b - a, 0.1, fc="white", ec="black", lw=0.9))
    elif kind == "D":       # anode left, cathode (band) right
        ax.add_patch(Polygon([[a, y - 0.07], [a, y + 0.07], [b - 0.03, y]], closed=True, fc="black"))
        ax.plot([b - 0.03, b - 0.03], [y - 0.07, y + 0.07], color="black", lw=1.2)
        ax.plot([b - 0.03, b - 0.03 - 0.03], [y + 0.07, y + 0.07], color="black", lw=1.2)
        ax.plot([b - 0.03, b], [y, y], color="black", lw=0.8)
        ax.plot([b - 0.03, b - 0.03 + 0.03], [y - 0.07, y - 0.07], color="black", lw=1.2)
    elif kind == "C":       # polarised: + on the left
        ax.plot([m - 0.03, m - 0.03], [y - 0.09, y + 0.09], color="black", lw=1.3)
        ax.add_patch(Arc((m + 0.12, y), 0.2, 0.22, theta1=150, theta2=210, lw=1.3))
        ax.plot([a, m - 0.03], [y, y], color="black", lw=0.8)
        ax.plot([m + 0.025, b], [y, y], color="black", lw=0.8)
        ax.text(m - 0.08, y + 0.06, "+", fontsize=FONT, ha="center")
    elif kind == "X":       # crystal
        ax.plot([a + 0.04, a + 0.04], [y - 0.08, y + 0.08], color="black", lw=1.1)
        ax.plot([b - 0.04, b - 0.04], [y - 0.08, y + 0.08], color="black", lw=1.1)
        ax.add_patch(Rectangle((a + 0.08, y - 0.06), b - a - 0.16, 0.12, fc="white", ec="black", lw=0.9))
        ax.plot([a, a + 0.04], [y, y], color="black", lw=0.8)
        ax.plot([b - 0.04, b], [y, y], color="black", lw=0.8)
    elif kind == "SW":      # push button
        ax.plot([a, a + 0.04], [y, y], color="black", lw=0.8)
        ax.plot([b - 0.04, b], [y, y], color="black", lw=0.8)
        ax.add_patch(Rectangle((a + 0.02, y - 0.02), 0.04, 0.04, fc="white", ec="black", lw=0.6))
        ax.add_patch(Rectangle((b - 0.06, y - 0.02), 0.04, 0.04, fc="white", ec="black", lw=0.6))
        ax.plot([a, b], [y + 0.07, y + 0.07], color="black", lw=1.1)
        ax.plot([m, m], [y + 0.07, y + 0.14], color="black", lw=1.1)
        ax.plot([m - 0.05, m + 0.05], [y + 0.14, y + 0.14], color="black", lw=1.1)
    ax.text(m, y + 0.11 + (0.06 if kind == "SW" else 0), ref, ha="center", va="bottom",
            fontsize=FONT + 0.6, fontweight="bold")
    ax.text(m, y - 0.1, value, ha="center", va="top", fontsize=FONT - 0.4)
    label(ax, x, y, n1, "left")
    label(ax, x + L, y, n2, "right")
    USED[n1].append(f"{ref} {t1}")
    USED[n2].append(f"{ref} {t2}")


def part2(ax, x, y, ref, kind, value):
    mtype, p = PARTS[ref]
    if mtype == "diode_schottky":
        return two_term(ax, x, y, ref, kind, value, p["anode"], p["cathode"], "anode", "cathode (band)")
    if mtype == "reset_capacitor":
        return two_term(ax, x, y, ref, kind, value, p["pin_plus"], p["pin_minus"], "+", "-")
    return two_term(ax, x, y, ref, kind, value, p["pin1"], p["pin2"])


def trimmer(ax, x, y):
    _, p = PARTS["RV1"]
    a, b = x + 0.3, x + 0.7
    ax.plot([x, a], [y, y], color="black", lw=0.8)
    ax.plot([b, x + 1.0], [y, y], color="black", lw=0.8)
    ax.add_patch(Rectangle((a, y - 0.05), b - a, 0.1, fc="white", ec="black", lw=0.9))
    ax.annotate("", xy=(0.5 * (a + b), y - 0.05), xytext=(0.5 * (a + b), y - 0.3),
                arrowprops=dict(arrowstyle="-|>", lw=0.8, color="black", mutation_scale=6))
    ax.text(0.5 * (a + b), y + 0.11, "RV1", ha="center", va="bottom", fontsize=FONT + 0.6, fontweight="bold")
    ax.text(b + 0.06, y - 0.24, "10 kΩ trimmer (contrast)", ha="left", va="center", fontsize=FONT - 0.4)
    label(ax, x, y, p["end1"], "left")
    label(ax, x + 1.0, y, p["end2"], "right")
    label(ax, 0.5 * (a + b) + 0.0, y - 0.3, p["wiper"], "left")
    for t in ("end1", "wiper", "end2"):
        USED[p[t]].append(f"RV1 {t}")


# ------------------------------------------------------------------ sheets
def new_sheet(n, title):
    fig = plt.figure(figsize=(SHEET_W, SHEET_H))
    ax = fig.add_axes([0, 0, 1, 1])
    ax.set_xlim(0, SHEET_W)
    ax.set_ylim(0, SHEET_H)
    ax.axis("off")
    ax.add_patch(Rectangle((0.08, 0.08), SHEET_W - 0.16, SHEET_H - 0.16, fill=False, lw=1.2))
    # title block
    ax.add_patch(Rectangle((0.08, 0.08), SHEET_W - 0.16, 0.42, fill=False, lw=1.0))
    ax.text(0.2, 0.33, "8088 minimum-mode computer: days-lived calculator", fontsize=8.5, fontweight="bold", va="center")
    ax.text(0.2, 0.17, title, fontsize=8, va="center")
    ax.text(SHEET_W - 0.2, 0.33, f"Sheet {n} of 4", fontsize=8.5, fontweight="bold", ha="right", va="center")
    ax.text(SHEET_W - 0.2, 0.17, "Same net label = same wire. n.c. = not connected",
            fontsize=6.5, ha="right", va="center")
    return fig, ax


def note(ax, x, y, lines, w=3.0):
    txt = "\n".join(lines)
    ax.text(x, y, txt, fontsize=FONT + 0.3, va="top", ha="left", linespacing=1.45,
            bbox=dict(boxstyle="round,pad=0.4", fc="#fafafa", ec="#999", lw=0.6))


def legend(ax, x, y):
    items = [("VCC", "+5 V"), ("GND", "ground"), ("AD0", "CPU multiplexed address/data"),
             ("LA0", "address"), ("D0", "buffered data bus"), ("ALE", "control, clock, chip select"),
             ("PA0", "8255 I/O, LCD, keypad")]
    ax.text(x, y, "Label colours", fontsize=FONT + 1, fontweight="bold", va="top")
    for k, (net, txt) in enumerate(items):
        yy = y - 0.25 - k * 0.2
        c = net_color(net)
        ax.text(x + 0.02, yy, net, fontsize=FONT, color=c, fontweight="bold", va="center",
                bbox=dict(boxstyle="round,pad=0.18", fc="white", ec=c, lw=0.6))
        ax.text(x + 0.5, yy, txt, fontsize=FONT, va="center")


def sheet1():
    fig, ax = new_sheet(1, "CPU (U2), clock and reset generator (U1), crystal, reset circuit")
    chip(ax, 1.25, 9.2, "U2")
    bottom = chip(ax, 5.0, 9.2, "U1")
    y = bottom - 0.55
    ax.text(5.6, y, "Crystal", fontsize=FONT + 1.5, fontweight="bold", ha="center")
    part2(ax, 5.1, y - 0.4, "Y1", "X", "15 MHz")
    y -= 1.05
    ax.text(5.6, y, "Power-on / push-button reset", fontsize=FONT + 1.5, fontweight="bold", ha="center")
    part2(ax, 5.1, y - 0.4, "R1", "R", "10 kΩ")
    part2(ax, 5.1, y - 0.95, "C1", "C", "10 µF")
    part2(ax, 5.1, y - 1.55, "SW1", "SW", "push button")
    note(ax, 0.35, 4.6, [
        "U2 8088 runs in minimum mode (pin 33 MN/MX = +5 V).",
        "U1 8284A: 15 MHz crystal / 3 = 5 MHz CLK (33 % duty).",
        "RDY1, RDY2 = +5 V and AEN1 = GND: READY is always HIGH,",
        "so every bus cycle has no wait states.",
        "RES (pin 11) rises slowly through R1 + C1 at power-on, or",
        "drops when SW1 is pressed; U1 turns it into a clean RESET",
        "for the CPU and the 8255.",
        "A13, A14, A15 are not needed (8 KB chips use A0-A12).",
        "NMI, INTR, HOLD, TEST tied to GND: no interrupts or DMA.",
    ])
    legend(ax, 0.4, 2.5)
    return fig


def sheet2():
    fig, ax = new_sheet(2, "Address latches (U3, U4) and data bus transceiver (U5)")
    chip(ax, 1.3, 9.2, "U3", title="U3  74LS373  (latch A0-A7)")
    chip(ax, 5.0, 9.2, "U4", title="U4  74LS373  (latch A16-A19)")
    chip(ax, 1.3, 6.0, "U5", title="U5  74LS245  (data buffer)")
    note(ax, 3.85, 5.9, [
        "The 8088 sends the address and the data on the",
        "same pins (AD0-AD7, and A16-A19 shared with status).",
        "ALE goes HIGH at the start of every bus cycle:",
        "U3 and U4 hold the address (LA0-LA7, LA17-LA19)",
        "for the rest of the cycle.",
        "U4 inputs D0-D3 come from 8088 pins 38, 37, 36, 35",
        "(A16, A17, A18, A19). Its unused inputs are grounded.",
        "U5 connects AD0-AD7 to the data bus D0-D7 only",
        "while DEN is LOW; DT/R sets the direction",
        "(HIGH = CPU writes, LOW = CPU reads).",
        "A8-A12 are not multiplexed on the 8088, so they go",
        "straight from the CPU to the RAM and ROM (sheet 3).",
    ], w=3.2)
    legend(ax, 4.0, 2.6)
    return fig


def sheet3():
    fig, ax = new_sheet(3, "Address decoders (U6, U7), RAM (U8), EEPROM (U9)")
    chip(ax, 1.3, 9.2, "U6", title="U6  74LS138  (memory select)")
    chip(ax, 5.0, 9.2, "U7", title="U7  74LS138  (I/O select)")
    chip(ax, 1.3, 6.85, "U8", title="U8  UM6264  8 KB RAM")
    chip(ax, 5.0, 6.85, "U9", title="U9  AT28C64B  8 KB EEPROM")
    note(ax, 0.35, 3.55, [
        "Memory map (U6 decodes LA17-LA19 when IO/M is LOW):",
        "   Y0 -> RAM  00000h-01FFFh   (repeats up to 1FFFFh)",
        "   Y7 -> ROM  FE000h-FFFFFh   (repeats down from E0000h)",
        "I/O map (U7 decodes LA2-LA4 when IO/M is HIGH):",
        "   Y0 -> 8255  ports 00h-03h  (A, B, C, control)",
        "The CPU starts at FFFF0h = ROM offset 1FF0h, which",
        "holds a far jump to the start of the program.",
        "The EEPROM is read-only in the circuit (WE = +5 V).",
    ])
    legend(ax, 4.6, 3.45)
    return fig


def sheet4():
    fig, ax = new_sheet(4, "Parallel interface (U10), LCD, keypad")
    chip(ax, 1.3, 9.2, "U10", title="U10  82C55A  (8255)")
    lcd_bottom = connector(ax, 5.55, 9.2, "LCD1", "LCD1  16x2 HD44780")
    y = lcd_bottom - 0.4
    part2(ax, 4.75, y, "R2", "R", "220 Ω (backlight)")
    part2(ax, 4.75, y - 0.55, "R3", "R", "10 kΩ (E pull-down)")
    trimmer(ax, 4.75, y - 1.1)
    kp_top = 3.45
    connector(ax, 5.55, kp_top, "KP1", "KP1  4x4 keypad",
              pin_label={1: "R0 (1 2 3 A)", 2: "R1 (4 5 6 B)", 3: "R2 (7 8 9 C)", 4: "R3 (* 0 # D)",
                         5: "C0", 6: "C1", 7: "C2", 8: "C3"})
    ax.text(2.55, 4.7, "Keypad rows (band toward the 8255)", fontsize=FONT + 1, fontweight="bold", ha="center")
    for k in range(4):
        part2(ax, 2.05, 4.35 - k * 0.45, f"DR{k + 1}", "D", "BAT85 / 1N5817")
    ax.text(2.55, 2.62, "Keypad column pull-ups", fontsize=FONT + 1, fontweight="bold", ha="center")
    for k in range(4):
        part2(ax, 2.05, 2.3 - k * 0.45, f"R{k + 4}", "R", "10 kΩ")
    note(ax, 0.25, 4.45, [
        "Control word 88h:",
        "PA = out (LCD data)",
        "PB = out (PB0 RS, PB2 E)",
        "PC0-3 = out (rows)",
        "PC4-7 = in (columns)",
        "LCD RW = GND:",
        "write only.",
        "Decoupling: 100 nF",
        "VCC-GND at each IC",
        "and the LCD; 100 µF",
        "at the 5 V input.",
    ])
    return fig


def check():
    """Every pin/terminal of the Verilog model (plus RV1) must be drawn exactly once."""
    expected = defaultdict(int)
    for ref, (mtype, ports) in PARTS.items():
        for port, net in ports.items():
            if net:
                expected[net] += 1
    drawn = {net: len(v) for net, v in USED.items()}
    bad = [(n, expected[n], drawn.get(n, 0)) for n in set(expected) | set(drawn) if expected[n] != drawn.get(n, 0)]
    if bad:
        for n, e, d in sorted(bad):
            print(f"MISMATCH {n}: model {e} pins, drawn {d}", file=sys.stderr)
        sys.exit(1)
    single = [n for n, k in drawn.items() if k < 2]
    if single:
        print("WARNING nets with one pin:", single, file=sys.stderr)
    wires = sum(k - 1 for k in drawn.values())
    print(f"check OK: {sum(drawn.values())} connected pins on {len(drawn)} nets ({wires} wires), all drawn once")


PARTS = load()


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for n, fn in enumerate((sheet1, sheet2, sheet3, sheet4), start=1):
        fig = fn()
        fig.savefig(OUT / f"sheet{n}.pdf")
        fig.savefig(OUT / f"sheet{n}.png", dpi=250)
        plt.close(fig)
        print(f"wrote figures/sheet{n}.pdf/.png")
    check()


if __name__ == "__main__":
    main()
