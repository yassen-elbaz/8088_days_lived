# Bring-up test 2: RAM test (all 8 KB), result on the PA0 LED.
# Needs: everything in bringup_blink plus the UM6264 RAM.
# Uses no stack until the RAM has passed.
#
#   LED blinks fast (~4 times a second)  RAM OK
#   LED stays ON                         RAM failed (data, address or select wiring)
#
# Method: write f(a) = low(a) XOR high(a) XOR 55h to every address 0000h-1FFFh,
# read all back; then the inverse pattern; then check the A13 mirror
# (02000h must read the same byte as 00000h). Two addresses that differ in any
# one address bit get different bytes, so a stuck or shorted address line,
# data line or chip select fails the test.
#
# Build:  tools/build_rom.sh programs/tests/bringup_ramtest.S   -> build/bringup_ramtest.bin

    .intel_syntax noprefix
    .code16
    .section .text
    .global _start

.ifdef SIM
    .equ RAM_SIZE,   0x0100         # simulation: first 256 bytes (full size takes too long)
    .equ FAST_INNER, 0x0008
.else
    .equ RAM_SIZE,   0x2000         # 8 KB
    .equ FAST_INNER, 0x8000         # 32768 x >= 3.4 us = >= 0.11 s per half-period
.endif

_start:
    cli
    cld
    mov  al, 0x88
    out  0x03, al
    mov  al, 0x00
    out  0x01, al                   # LCD E LOW
    out  0x00, al                   # LED off while testing
    xor  ax, ax
    mov  ds, ax

    mov  ah, 0x55                   # pass 1 pattern key
pass:
    # write
    xor  bx, bx
wr_loop:
    mov  al, bl
    xor  al, bh
    xor  al, ah
    mov  byte ptr [bx], al
    inc  bx
    cmp  bx, RAM_SIZE
    jb   wr_loop
    # verify
    xor  bx, bx
rd_loop:
    mov  al, bl
    xor  al, bh
    xor  al, ah
    cmp  byte ptr [bx], al
    jne  fail
    inc  bx
    cmp  bx, RAM_SIZE
    jb   rd_loop
    cmp  ah, 0x55
    jne  mirror
    mov  ah, 0xAA                   # pass 2: inverted pattern
    jmp  pass

mirror:
    mov  byte ptr [0x0000], 0x3C
    mov  al, byte ptr [0x2000]      # A13 not decoded: same RAM byte
    cmp  al, 0x3C
    jne  fail
    mov  byte ptr [0x0000], 0xC3
    mov  al, byte ptr [0x2000]
    cmp  al, 0xC3
    jne  fail

ok:                                 # fast blink forever
    xor  al, al
ok_loop:
    out  0x00, al
    not  al
    mov  cx, FAST_INNER
ok_wait:
    loop ok_wait
    jmp  ok_loop

fail:                               # LED solid on
    mov  al, 0xFF
    out  0x00, al
fail_loop:
    hlt
    jmp  fail_loop

    .org 0x1FF0, 0xFF
    .byte 0xEA, 0x00, 0x00, 0x00, 0xFE    # reset: JMP FAR FE00:0000
    .org 0x2000, 0xFF
