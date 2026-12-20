# Bring-up test 1: blink port A.
# Needs only: 8284A, 8088, both 74LS373, 74LS245, both 74LS138, ROM, 8255A.
# Uses no RAM and no stack, so it runs before the RAM is fitted.
#
# Put an LED + 1k resistor from PA0 (8255A pin 4) to GND. It blinks about
# once a second (on ~0.45 s, off ~0.45 s). All of port A toggles together.
# PB2 (LCD E) is held LOW.
#
# Build:  tools/build_rom.sh programs/tests/bringup_blink.S   -> build/bringup_blink.bin

    .intel_syntax noprefix
    .code16
    .section .text
    .global _start

.ifdef SIM
    .equ BLINK_OUTER, 2
    .equ BLINK_INNER, 0x0010
.else
    .equ BLINK_OUTER, 2             # 2 x 65535 LOOP passes x >= 3.4 us = >= 0.45 s
    .equ BLINK_INNER, 0xFFFF
.endif

_start:
    cli
    mov  al, 0x88                   # PA, PB, PC low = outputs; PC high = inputs
    out  0x03, al
    mov  al, 0x00
    out  0x01, al                   # LCD E and RS LOW
    xor  al, al
blink:
    out  0x00, al                   # PA = 00 or FF
    not  al
    mov  dx, BLINK_OUTER
outer:
    mov  cx, BLINK_INNER
inner:
    loop inner
    dec  dx
    jnz  outer
    jmp  blink

    .org 0x1FF0, 0xFF
    .byte 0xEA, 0x00, 0x00, 0x00, 0xFE    # reset: JMP FAR FE00:0000
    .org 0x2000, 0xFF
