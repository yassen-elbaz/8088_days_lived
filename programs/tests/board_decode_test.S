# Board decode test ROM (Phase 6).
# Exercises the memory and I/O address map of the board in hardware/wiring.md.
# Each check stores its result in RAM at 0000:0400 + n; the testbench
# compares those bytes and the 8255A port pins after HLT.
#
# Build:  tools/build_rom.sh programs/tests/board_decode_test.S
# Image:  8 KB, burned at ROM offset 0 = physical FE000h.

    .intel_syntax noprefix
    .code16
    .section .text
    .global _start

_start:
    cli
    xor  ax, ax
    mov  ds, ax
    mov  es, ax
    mov  ss, ax
    mov  sp, 0x1FF0

# --- 0: basic RAM write/read at 00100h
    mov  byte ptr [0x0100], 0x11
    mov  al, byte ptr [0x0100]
    mov  byte ptr [0x0400], al          # expect 11

# --- 1: write through mirror 10100h, read at 00100h
    mov  ax, 0x1000
    mov  ds, ax
    mov  byte ptr [0x0100], 0x22        # physical 10100h
    xor  ax, ax
    mov  ds, ax
    mov  al, byte ptr [0x0100]
    mov  byte ptr [0x0401], al          # expect 22

# --- 2: read mirror 02100h (A13 not decoded)
    mov  al, byte ptr [0x2100]
    mov  byte ptr [0x0402], al          # expect 22

# --- 3: last RAM byte 01FFFh, read back through top mirror 1FFFFh
    mov  byte ptr [0x1FFF], 0x33
    mov  ax, 0x1E00
    mov  ds, ax
    mov  al, byte ptr [0x1FFF]          # physical 1FFFFh
    xor  bx, bx
    mov  ds, bx
    mov  byte ptr [0x0403], al          # expect 33

# --- 4/5: ROM signature at FE000h + sig and its mirror E0000h + sig
    mov  ax, 0xFE00
    mov  ds, ax
    mov  al, byte ptr [signature]
    mov  bx, 0xE000                     # BX, not AX: AL holds the first result
    mov  ds, bx
    mov  ah, byte ptr [signature]
    xor  bx, bx
    mov  ds, bx
    mov  byte ptr [0x0404], al          # expect C5
    mov  byte ptr [0x0405], ah          # expect C5

# --- 6: write to ROM is ignored (WE_N tied HIGH)
    mov  ax, 0xFE00
    mov  ds, ax
    mov  byte ptr [signature], 0x00
    mov  al, byte ptr [signature]
    xor  bx, bx
    mov  ds, bx
    mov  byte ptr [0x0406], al          # expect C5

# --- 7: write to unmapped 20100h must not reach RAM 00100h
    mov  ax, 0x2000
    mov  ds, ax
    mov  byte ptr [0x0100], 0x44
    xor  ax, ax
    mov  ds, ax
    mov  al, byte ptr [0x0100]
    mov  byte ptr [0x0407], al          # expect 22

# --- 8: 8255A setup and ports
    mov  al, 0x88                       # PA out, PB out, PC low out, PC high in
    out  0x03, al
    mov  al, 0x55
    out  0x00, al                       # PA = 55
    mov  al, 0x05
    out  0x01, al                       # PB = 05
    mov  al, 0x0E
    out  0x02, al                       # PC low = E (row 0 LOW)
    in   al, 0x02                       # PC high = columns from the testbench
    mov  byte ptr [0x0408], al          # expect BE (testbench holds PC6 LOW)
    in   al, 0x00
    mov  byte ptr [0x0409], al          # expect 55 (output latch read back)

# --- 9: I/O mirror and non-selected port
    mov  al, 0xAA
    out  0x20, al                       # A5 not decoded: still port A
    mov  al, 0x77
    out  0x04, al                       # A2 = 1: 8255A not selected

    mov  byte ptr [0x040F], 0xD0        # done marker
    hlt
halt_loop:
    jmp  halt_loop

signature:
    .byte 0xC5

# Reset vector: physical FFFF0h = ROM offset 1FF0h, JMP FAR FE00:0000
    .org 0x1FF0, 0xFF
    .byte 0xEA, 0x00, 0x00, 0x00, 0xFE
    .org 0x2000, 0xFF
