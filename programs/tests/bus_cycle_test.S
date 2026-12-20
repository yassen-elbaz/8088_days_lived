# Bus-cycle test (simulation only, Phase 11).
# Checks two things a real 8088 does that the CPU model must match:
#   1. CMP with a memory operand reads it but never writes it back
#      (forms 38h, 39h, 3Ah, 80h /7, 81h /7, 83h /7; TEST F6h /0 too).
#   2. ADD / SUB with a memory destination still write the result.
# The phase is shown on port A so the testbench can count RAM writes per phase:
#   PA = 01  CMP / TEST section       expected RAM writes: 0
#   PA = 02  ADD / SUB section        expected RAM writes: 3 (1 byte + 1 word = 2 bytes)
#   PA = 03  all results correct, CPU halted
#   PA = EE  a flag result was wrong, CPU halted
#
# Build: tools/build_rom.sh programs/tests/bus_cycle_test.S

    .intel_syntax noprefix
    .code16
    .section .text
    .global _start

_start:
    cli
    xor  ax, ax
    mov  ds, ax
    mov  al, 0x88
    out  0x03, al
    mov  al, 0x00
    out  0x01, al                       # LCD E LOW
    out  0x00, al                       # PA = 00: setup

    mov  byte ptr [0x0100], 0x5A        # setup writes (phase 00)
    mov  word ptr [0x0102], 0x1234

    mov  al, 0x01
    out  0x00, al                       # ---- phase 01: CMP / TEST, no writes allowed
    mov  bl, 0x5A
    mov  cx, 0x1234
    cmp  byte ptr [0x0100], bl          # 38 /r   equal
    jne  bad
    cmp  word ptr [0x0102], cx          # 39 /r   equal
    jne  bad
    cmp  bl, byte ptr [0x0100]          # 3A /r   equal (register destination)
    jne  bad
    cmp  byte ptr [0x0100], 0x5B        # 80 /7   5A < 5B
    jae  bad
    cmp  word ptr [0x0102], 0x1233      # 81 /7   1234 > 1233
    jbe  bad
    cmp  word ptr [0x0102], 5           # 83 /7   1234 > 5
    jbe  bad
    test byte ptr [0x0100], 0x40        # F6 /0   5A has bit 6 set
    jz   bad

    mov  al, 0x02
    out  0x00, al                       # ---- phase 02: ADD / SUB must write
    add  byte ptr [0x0100], bl          # 00 /r   5A + 5A = B4  (1 byte write)
    sub  word ptr [0x0102], 0x0034      # 81 /5   1234 - 34 = 1200  (2 byte writes)
    cmp  byte ptr [0x0100], 0xB4        # results read back with CMP (no writes)
    jne  bad
    cmp  word ptr [0x0102], 0x1200
    jne  bad

    mov  al, 0x03
    out  0x00, al                       # ---- phase 03: OK
done:
    hlt
    jmp  done

bad:
    mov  al, 0xEE
    out  0x00, al
    jmp  done

    .org 0x1FF0, 0xFF
    .byte 0xEA, 0x00, 0x00, 0x00, 0xFE    # reset: JMP FAR FE00:0000
    .org 0x2000, 0xFF
