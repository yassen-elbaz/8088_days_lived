.intel_syntax noprefix
.code16

.section .text
.global _start

# Delay loop counts. The burned ROM uses the real values (at 5 MHz one LOOP
# iteration takes at least 17 clocks = 3.4 us on a real 8088):
#   POWER_DELAY 0xFFFF -> >= 223 ms   (HD44780 needs > 15 ms after power-up)
#   SHORT_DELAY 0x0800 -> >= 7.0 ms   (longest command, Clear, needs 1.52 ms)
# A simulation build (build_rom.sh --sim) shortens them so the run finishes quickly.
.ifdef SIM
    .equ POWER_DELAY, 0x0010
    .equ SHORT_DELAY, 0x0004
.else
    .equ POWER_DELAY, 0xFFFF
    .equ SHORT_DELAY, 0x0800
.endif

_start:
    cli
    cld

    # DS points to program strings in ROM
    mov ax, cs
    mov ds, ax

    # ES and SS point to RAM
    xor ax, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x1ff0

    # Initialize 8255A
    # PA = output, PB = output
    # PC upper = input, PC lower = output
    mov al, 0x88
    out 0x03, al

    # LCD control outputs initially LOW
    mov al, 0x00
    out 0x01, al

    # Wait for LCD power-up
    mov cx, POWER_DELAY
power_delay:
    loop power_delay

    # HD44780 initialization
    mov al, 0x30
    call lcd_command

    mov al, 0x30
    call lcd_command

    mov al, 0x30
    call lcd_command

    mov al, 0x38
    call lcd_command

    mov al, 0x0c
    call lcd_command

    mov al, 0x01
    call lcd_command

    mov al, 0x06
    call lcd_command

    # Display first line
    mov si, offset message1

print_line1:
    lodsb
    test al, al
    jz second_line

    call lcd_data
    jmp print_line1

second_line:
    # Move LCD cursor to second line
    mov al, 0xc0
    call lcd_command

    # Display second line
    mov si, offset message2

print_line2:
    lodsb
    test al, al
    jz finished

    call lcd_data
    jmp print_line2

finished:
    jmp finished


# --------------------------------
# Send command to LCD
# AL = command
# --------------------------------
lcd_command:
    out 0x00, al

    # RS=0, E=0
    mov al, 0x00
    out 0x01, al

    # RS=0, E=1
    mov al, 0x04
    out 0x01, al

    # RS=0, E=0
    mov al, 0x00
    out 0x01, al

    call delay_short
    ret


# --------------------------------
# Send character to LCD
# AL = character
# --------------------------------
lcd_data:
    out 0x00, al

    # RS=1, E=0
    mov al, 0x01
    out 0x01, al

    # RS=1, E=1
    mov al, 0x05
    out 0x01, al

    # RS=1, E=0
    mov al, 0x01
    out 0x01, al

    call delay_short
    ret


# --------------------------------
# LCD processing delay
# --------------------------------
delay_short:
    mov cx, SHORT_DELAY

delay_loop:
    loop delay_loop

    ret


# --------------------------------
# LCD messages stored in ROM
# --------------------------------
message1:
    .asciz "DAYS LIVED"

message2:
    .asciz "ENTER DOB:"


# --------------------------------
# 8088 reset vector
# ROM starts at FE000h
# Reset address FFFF0h = ROM offset 1FF0h
# JMP FE00:0000
# --------------------------------
.org 0x1ff0, 0xff

reset_vector:
    .byte 0xea, 0x00, 0x00, 0x00, 0xfe

# Complete 8 KB ROM image
.org 0x2000, 0xff
