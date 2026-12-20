"""Use the days-lived calculator on your computer, as if it were the real board.

The exact ROM file that is burned into the EEPROM (build/days_lived.bin) runs in an
8088 emulator at real 8088 speed. Your keyboard is the 4x4 keypad and the terminal
shows the 16x2 LCD.

  Keys:  0-9       digits
         Enter  #  enter the date
         Backspace *  delete the last digit
         d  D      clear the field
         a b c     the A, B, C keys (the program ignores them)
         q  Esc    quit

Usage:  ./play.sh                 (Linux / WSL)
        python tools/play_days_lived.py [--keys "15071998#11122026#"]
        --keys types the given keys by itself and prints the screens (no keyboard needed)
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from realspeed_8088 import Board, Keypad, KEYS  # noqa: E402

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(root, "build", "days_lived.bin")
LST = os.path.join(root, "build", "days_lived.lst")
MS = 1000.0

KEYMAP = {"\r": "#", "\n": "#", "#": "#", "\x7f": "*", "\b": "*", "*": "*",
          "d": "D", "D": "D", "a": "A", "A": "A", "b": "B", "B": "B", "c": "C", "C": "C"}
KEYMAP.update({str(i): str(i) for i in range(10)})

if not os.path.exists(BIN) or not os.path.exists(LST):
    sys.exit("build/days_lived.bin not found. Build it first: tools/build_rom.sh programs/days_lived.S")

board = Board(open(BIN, "rb").read(), LST, Keypad("schottky", "cmos", "typ"))
scripted = None
if "--keys" in sys.argv:
    scripted = sys.argv[sys.argv.index("--keys") + 1]
interactive = scripted is None and sys.stdin.isatty()


def screen(last_key=""):
    l1, l2 = board.lcd.line(1), board.lcd.line(2)
    box = ["+----------------+",
           "|" + l1.ljust(16)[:16] + "|",
           "|" + l2.ljust(16)[:16] + "|",
           "+----------------+"]
    if interactive:
        out = "\x1b[H\x1b[2J"
        out += "  8088 DAYS-LIVED CALCULATOR  (release ROM in an 8088 emulator)\n\n"
        out += "\n".join("   " + r for r in box) + "\n\n"
        out += "  Type the date as DDMMYYYY:  0-9 digits   Enter = #   Backspace = *\n"
        out += "                              d = clear field          q = quit\n"
        if last_key:
            out += f"\n  last key: {last_key}\n"
        sys.stdout.write(out)
        sys.stdout.flush()
    else:
        print(f"[{last_key or ' '}] " + " | ".join(box[1:3]))


scans = [0]
_read = board.kp.read_columns


def counted_read(rows, t):
    scans[0] += 1
    return _read(rows, t)


board.kp.read_columns = counted_read


def settle():
    """Run the program until it is idle and scanning the keypad for the next key.
    (During the 1 s error message it neither writes the LCD nor scans, so it keeps going.)"""
    t_start = board.t
    while True:
        n, s = len(board.lcd.writes), scans[0]
        board.run_until(board.t + 50 * MS)
        if interactive:
            screen(settle.last)
        idle = len(board.lcd.writes) == n and scans[0] > s
        if idle and board.t - t_start > 250 * MS:
            return
        if board.t - t_start > 10_000 * MS:
            return


settle.last = ""


def press(key):
    c = board.kp.keys[KEYS.index(key)]
    t = board.t + 10 * MS
    c.set(t, True)
    c.set(t + 150 * MS, False)                         # a normal 150 ms key press
    settle.last = key
    settle()


def read_key():
    return sys.stdin.read(1)


board.run_until(1200 * MS)                             # power-up and LCD start-up
settle()
if scripted is not None:
    screen()
    for ch in scripted:
        if ch in KEYMAP:
            press(KEYMAP[ch])
            screen(KEYMAP[ch])
    sys.exit(0)

if not interactive:
    sys.exit("Run this in a terminal, or use --keys \"15071998#11122026#\"")

import termios  # noqa: E402  (Linux / WSL terminal)
import tty      # noqa: E402

fd = sys.stdin.fileno()
saved = termios.tcgetattr(fd)
try:
    tty.setcbreak(fd)
    screen()
    while True:
        ch = read_key()
        if ch in ("q", "Q", "\x1b", ""):
            break
        if ch in KEYMAP:
            press(KEYMAP[ch])
            screen(settle.last)
finally:
    termios.tcsetattr(fd, termios.TCSADRAIN, saved)
    print("\n  Bye.")
