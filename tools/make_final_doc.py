"""Build the final documentation: LaTeX source -> Word.

  1. draws the circuit diagram         (tools/make_schematic.py -> figures/)
  2. writes generated/wirelist.tex     (every pin-to-pin wire, from the Verilog model)
  3. writes generated/partslist.tex    (every part)
  4. writes generated/code.tex         (programs/days_lived.S, unchanged)
  5. converts final_documentation.tex to final_documentation.docx with pandoc,
     then tidies the Word file (A4, margins, table borders, code font, page breaks).

The .tex also compiles on its own with pdflatex (for example on Overleaf):
upload the whole final_documentation folder.

Needs:  pip install matplotlib pypandoc_binary python-docx
Usage:  python tools/make_final_doc.py
"""
import hashlib
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_schematic as ms  # noqa: E402
import netlist_report as nr   # noqa: E402

ROOT = nr.ROOT
DOC = ROOT / "final_documentation"
GEN = DOC / "generated"
SRC_ASM = ROOT / "programs" / "days_lived.S"
ROM = ROOT / "build" / "days_lived.bin"


def tex(s):
    return (s.replace("\\", r"\textbackslash{}").replace("_", r"\_").replace("#", r"\#")
             .replace("&", r"\&").replace("%", r"\%"))


def endpoint(ref, port):
    mtype, _ = ms.PARTS[ref]
    m = re.fullmatch(r"pin(\d+)", port)
    if m and mtype in nr.PIN_NAMES:
        n = int(m.group(1))
        return f"{ref} pin {n} ({nr.PIN_NAMES[mtype][n - 1]})"
    if m:
        return f"{ref} pin {m.group(1)}"
    return f"{ref} {dict(pin_plus='+', pin_minus='-', anode='anode', cathode='cathode (band)', end1='end 1', end2='end 2', wiper='wiper').get(port, port)}"


def ref_key(ref):
    m = re.fullmatch(r"([A-Z]+)(\d+)", ref)
    order = ["U", "Y", "R", "RV", "C", "SW", "DR", "LCD", "KP"]
    return (order.index(m.group(1)) if m.group(1) in order else 99, int(m.group(2)))


def port_key(port):
    m = re.search(r"\d+", port)
    return int(m.group()) if m else 0


def wire_list():
    nets = {}
    for ref, (mtype, ports) in ms.PARTS.items():
        for port, net in ports.items():
            if net:
                nets.setdefault(net, []).append((ref, port))
    order = ["VCC", "GND"] + sorted((n for n in nets if n not in ("VCC", "GND")),
                                    key=lambda n: [int(t) if t.isdigit() else t for t in re.split(r"(\d+)", n)])
    rows, k = [], 0
    for net in order:
        eps = sorted(nets[net], key=lambda e: (ref_key(e[0]), port_key(e[1])))
        for a, b in zip(eps, eps[1:]):
            k += 1
            rows.append((k, net, endpoint(*a), endpoint(*b)))
    lines = [r"\begin{longtable}{|r|l|l|l|}", r"\hline",
             r"\textbf{No.} & \textbf{Net} & \textbf{From} & \textbf{To} \\", r"\hline", r"\endhead"]
    for k, net, a, b in rows:
        lines.append(f"{k} & {tex(net)} & {tex(a)} & {tex(b)} \\\\")
        lines.append(r"\hline")
    lines.append(r"\end{longtable}")
    (GEN / "wirelist.tex").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return len(rows), len(nets)


PART_TEXT = {
    "U1": ("8284A", "Clock generator and reset/ready synchroniser"),
    "U2": ("8088", "Microprocessor, minimum mode, 5 MHz"),
    "U3": ("74LS373", "Octal latch: address A0--A7"),
    "U4": ("74LS373", "Octal latch: address A16--A19"),
    "U5": ("74LS245", "Octal bus transceiver: data bus D0--D7"),
    "U6": ("74LS138", "3-to-8 decoder: RAM / ROM select"),
    "U7": ("74LS138", "3-to-8 decoder: 8255 select"),
    "U8": ("UM6264, 150 ns", "8 KB static RAM"),
    "U9": ("AT28C64B-15", "8 KB EEPROM holding the program"),
    "U10": ("82C55A", "Programmable peripheral interface (LCD and keypad)"),
    "Y1": ("15 MHz crystal", "Clock source for U1"),
    "R1": ("10 kΩ", "Reset pull-up"),
    "C1": ("10 µF electrolytic", "Power-on reset delay"),
    "SW1": ("Push button", "Manual reset"),
    "R2": ("220 Ω", "LCD backlight current"),
    "R3": ("10 kΩ", "LCD E pull-down (E stays LOW during reset)"),
    "RV1": ("10 kΩ trimmer", "LCD contrast"),
    "DR1": ("Schottky diode BAT85 / 1N5817", "Keypad row 0, band toward the 8255"),
    "DR2": ("Schottky diode BAT85 / 1N5817", "Keypad row 1"),
    "DR3": ("Schottky diode BAT85 / 1N5817", "Keypad row 2"),
    "DR4": ("Schottky diode BAT85 / 1N5817", "Keypad row 3"),
    "R4": ("10 kΩ", "Keypad column 0 pull-up"),
    "R5": ("10 kΩ", "Keypad column 1 pull-up"),
    "R6": ("10 kΩ", "Keypad column 2 pull-up"),
    "R7": ("10 kΩ", "Keypad column 3 pull-up"),
    "LCD1": ("16x2 LCD, HD44780", "Display, 8-bit mode, write only"),
    "KP1": ("4x4 membrane keypad", "Input: 1 2 3 A / 4 5 6 B / 7 8 9 C / * 0 # D"),
}


def parts_list():
    missing = set(ms.PARTS) - set(PART_TEXT)
    if missing:
        sys.exit(f"parts without a description: {missing}")
    lines = [r"\begin{longtable}{|l|l|l|}", r"\hline",
             r"\textbf{Ref} & \textbf{Part} & \textbf{Job} \\", r"\hline", r"\endhead"]
    for ref in sorted(ms.PARTS, key=ref_key):
        part, job = PART_TEXT[ref]
        lines.append(f"{ref} & {tex(part)} & {tex(job)} \\\\")
        lines.append(r"\hline")
    lines += [r"\multicolumn{3}{|l|}{Also: 100 nF ceramic capacitor from VCC to GND at every IC and at the LCD,} \\",
              r"\multicolumn{3}{|l|}{100 µF across the 5 V input, regulated 5 V supply (1 A).} \\", r"\hline",
              r"\end{longtable}"]
    (GEN / "partslist.tex").write_text("\n".join(lines) + "\n", encoding="utf-8")


def code_listing():
    src = SRC_ASM.read_text(encoding="utf-8")
    if any(ord(c) > 127 for c in src):
        sys.exit("days_lived.S contains non-ASCII characters; pdflatex listings would fail")
    if r"\end{lstlisting}" in src:
        sys.exit("source contains the listing terminator")
    body = r"\begin{lstlisting}" + "\n" + src.rstrip("\n") + "\n" + r"\end{lstlisting}" + "\n"
    (GEN / "code.tex").write_text(body, encoding="utf-8")
    sha = hashlib.sha256(ROM.read_bytes()).hexdigest() if ROM.exists() else "(build/days_lived.bin not built)"
    (GEN / "romhash.tex").write_text("\\newcommand{\\romhash}{" + sha + "}\n", encoding="utf-8")
    return len(src.splitlines()), sha


def to_word():
    import pypandoc
    from docx import Document
    from docx.enum.section import WD_ORIENT  # noqa: F401
    from docx.oxml import OxmlElement
    from docx.oxml.ns import qn
    from docx.shared import Cm, Pt

    tex_file = DOC / "final_documentation.tex"
    out = DOC / "final_documentation.docx"
    pypandoc.convert_file(str(tex_file), "docx", outputfile=str(out),
                          extra_args=["--resource-path", str(DOC), "--default-image-extension=png", "--toc", "--toc-depth=2"],
                          cworkdir=str(DOC))

    d = Document(str(out))
    for s in d.sections:
        s.page_width, s.page_height = Cm(21.0), Cm(29.7)
        s.left_margin = s.right_margin = Cm(2.0)
        s.top_margin = s.bottom_margin = Cm(2.0)
    st = d.styles
    for name in ("Normal", "Body Text", "First Paragraph", "Compact"):
        if name in [x.name for x in st]:
            st[name].font.name = "Calibri"
            st[name].font.size = Pt(11)
    for name in ("Source Code",):
        if name in [x.name for x in st]:
            st[name].font.size = Pt(8)
            pf = st[name].paragraph_format
            pf.space_before = pf.space_after = Pt(0)
    for name in ("Verbatim Char",):
        if name in [x.name for x in st]:
            st[name].font.name = "Consolas"
            st[name].font.size = Pt(8)
    if "Heading 1" in [x.name for x in st]:
        st["Heading 1"].paragraph_format.page_break_before = True

    # borders on every table, small font in the long tables
    for t in d.tables:
        tblPr = t._tbl.tblPr
        borders = OxmlElement("w:tblBorders")
        for edge in ("top", "left", "bottom", "right", "insideH", "insideV"):
            e = OxmlElement(f"w:{edge}")
            e.set(qn("w:val"), "single")
            e.set(qn("w:sz"), "4")
            e.set(qn("w:color"), "808080")
            borders.append(e)
        tblPr.append(borders)
        small = len(t.rows) > 20
        for row in t.rows:
            for cell in row.cells:
                for p in cell.paragraphs:
                    p.paragraph_format.space_before = p.paragraph_format.space_after = Pt(0)
                    for r in p.runs:
                        r.font.size = Pt(8 if small else 10)
    # the parts list starts on a new page instead of under the last sheet
    for p in d.paragraphs:
        if p.style.name.startswith("Heading") and p.text.strip() == "Parts list":
            p.paragraph_format.page_break_before = True
    # schematic sheets: as large as the A4 page allows
    for shape in d.inline_shapes:
        ratio = shape.height / shape.width
        shape.width = Cm(16.5)
        shape.height = int(Cm(16.5) * ratio)
    d.save(str(out))
    return out


def fill_toc(out):
    """Let Microsoft Word fill in the table of contents (pandoc leaves it empty).
    Skipped quietly where Word is not installed; Word then asks to update it on opening."""
    import subprocess
    ps = ("$w = New-Object -ComObject Word.Application; $w.Visible = $false; "
          f"$d = $w.Documents.Open('{out}'); $d.TablesOfContents | ForEach-Object {{ $_.Update() }}; "
          "$d.Save(); $d.Close(); $w.Quit()")
    try:
        r = subprocess.run(["powershell", "-NoProfile", "-Command", ps], capture_output=True, text=True, timeout=300)
        print("table of contents filled in by Word" if r.returncode == 0 else "Word not available: contents not filled in")
    except (OSError, subprocess.SubprocessError):
        print("Word not available: contents not filled in")


def main():
    GEN.mkdir(parents=True, exist_ok=True)
    ms.main()
    wires, nets = wire_list()
    parts_list()
    lines, sha = code_listing()
    print(f"generated: {wires} wires on {nets} nets, {len(ms.PARTS)} parts, {lines} source lines, ROM sha256 {sha}")
    if "--no-word" not in sys.argv:
        out = to_word()
        fill_toc(out)
        print(f"wrote {out.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
