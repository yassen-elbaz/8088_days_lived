# Days-lived calculator for the 8088 board (hardware/wiring.md).
#
#   1. LCD asks "DATE OF BIRTH:", user types DDMMYYYY, # to enter.
#   2. LCD asks "TODAY'S DATE:"  (the board has no clock chip).
#   3. LCD shows "DAYS LIVED:" and the number. Any key starts again.
#
# Keys: 0-9 type, # enter, * delete last digit, D clear the field.
# Invalid dates (bad day/month, year 0000, today before birth) show an
# error for about a second, then ask again. Gregorian leap years.
#
# Board: 8255A at ports 00h-03h, control word 88h.
#   PA0-PA7 -> LCD D0-D7, PB0 -> LCD RS, PB2 -> LCD E (RW grounded)
#   PC0-PC3 -> keypad rows (outputs), PC4-PC7 <- keypad columns (inputs, pulled up)
# Memory: ROM FE000h-FFFFFh (this image), RAM 00000h-01FFFh (variables, stack).
#
# Build:  tools/build_rom.sh programs/days_lived.S        -> build/days_lived.bin (burn this)
#         tools/build_rom.sh programs/days_lived.S --sim   -> short delays, simulation only

    .intel_syntax noprefix
    .code16
    .section .text
    .global _start

# ---------------------------------------------------------------- delays
# Real values: one LOOP pass takes at least 17 clocks = 3.4 us at 5 MHz.
.ifdef SIM
    .equ POWER_DELAY, 0x0010
    .equ SHORT_DELAY, 0x0004
    .equ MS_LOOPS,    2
.else
    .equ POWER_DELAY, 0xFFFF        # >= 223 ms LCD power-up
    .equ SHORT_DELAY, 0x0800        # >= 7.0 ms after each LCD write (Clear needs 1.52 ms)
    .equ MS_LOOPS,    300           # >= 1.02 ms per delay_ms unit
.endif
    .equ DEBOUNCE_MS, 20
    .equ ERROR_MS,    1000

# ---------------------------------------------------------------- I/O
    .equ PORT_A,    0x00
    .equ PORT_B,    0x01
    .equ PORT_C,    0x02
    .equ PORT_CTRL, 0x03
    .equ ROWS_IDLE, 0x0F            # all keypad rows HIGH

# ---------------------------------------------------------------- RAM variables (DS = 0)
    .equ BUF,        0x0200         # 8 typed ASCII digits
    .equ NDIG,       0x0208         # number of digits typed (byte)
    .equ DAY,        0x0210         # parsed date (words)
    .equ MON,        0x0212
    .equ YEAR,       0x0214
    .equ DOB_LO,     0x0220         # serial day number of the birth date
    .equ DOB_HI,     0x0222
    .equ PROMPT,     0x0240         # pointer to the current prompt string
    .equ YS,         0x0244         # scratch for date_serial
    .equ ACC_LO,     0x0246
    .equ ACC_HI,     0x0248
    .equ KEY_TMP,    0x024A
    .equ NUMBUF,     0x0250         # decimal digits, filled backwards, 0-terminated at +10

# ================================================================ start
_start:
    cli
    cld
    xor  ax, ax
    mov  ds, ax
    mov  es, ax
    mov  ss, ax
    mov  sp, 0x1FF0

    mov  al, 0x88                   # PA out, PB out, PC high in, PC low out
    out  PORT_CTRL, al
    mov  al, ROWS_IDLE
    out  PORT_C, al
    mov  al, 0x00                   # LCD E and RS LOW
    out  PORT_B, al

    mov  cx, POWER_DELAY
power_delay:
    loop power_delay

    mov  al, 0x30
    call lcd_command
    mov  al, 0x30
    call lcd_command
    mov  al, 0x30
    call lcd_command
    mov  al, 0x38                   # 8-bit, 2 lines, 5x8
    call lcd_command
    mov  al, 0x0C                   # display on, cursor off
    call lcd_command
    mov  al, 0x01                   # clear
    call lcd_command
    mov  al, 0x06                   # increment, no shift
    call lcd_command

# ================================================================ main loop
main:
    mov  si, offset msg_dob
    call read_date
    call date_serial
    mov  word ptr [DOB_LO], ax
    mov  word ptr [DOB_HI], dx

ask_today:
    mov  si, offset msg_today
    call read_date
    call date_serial                # DX:AX = today
    sub  ax, word ptr [DOB_LO]
    sbb  dx, word ptr [DOB_HI]
    jc   today_before_birth

    push dx
    push ax
    call lcd_clear
    mov  si, offset msg_result
    call lcd_print
    mov  al, 0xC0
    call lcd_command
    pop  ax
    pop  dx
    call print_u32
    call get_key                    # any key starts again
    jmp  main

today_before_birth:
    mov  si, offset msg_before
    call show_error
    jmp  ask_today

# ================================================================ read_date
# SI = prompt string (in ROM). Returns a valid date in DAY, MON, YEAR.
read_date:
    mov  word ptr [PROMPT], si
rd_restart:
    mov  byte ptr [NDIG], 0
    call lcd_clear
    mov  si, word ptr [PROMPT]
    call lcd_print
rd_redraw:
    call draw_field
rd_key:
    call get_key
    cmp  al, '0'
    jb   rd_not_digit
    cmp  al, '9'
    ja   rd_not_digit
    mov  bl, byte ptr [NDIG]
    cmp  bl, 8
    jae  rd_key                     # field full: ignore
    xor  bh, bh
    mov  byte ptr [bx + BUF], al
    inc  byte ptr [NDIG]
    jmp  rd_redraw

rd_not_digit:
    cmp  al, '*'
    jne  rd_not_delete
    cmp  byte ptr [NDIG], 0
    je   rd_key
    dec  byte ptr [NDIG]
    jmp  rd_redraw

rd_not_delete:
    cmp  al, 'D'
    jne  rd_not_clear
    mov  byte ptr [NDIG], 0
    jmp  rd_redraw

rd_not_clear:
    cmp  al, '#'
    jne  rd_key                     # A, B, C: ignore
    cmp  byte ptr [NDIG], 8
    jne  rd_key                     # incomplete: ignore
    call parse_date
    call validate_date
    jnc  rd_done
    mov  si, offset msg_invalid
    call show_error
    jmp  rd_restart
rd_done:
    ret

# Line 2: "DD/MM/YYYY" with typed digits, '_' for the rest.
draw_field:
    mov  al, 0xC0
    call lcd_command
    xor  cx, cx                     # CL = screen column 0..9
df_loop:
    cmp  cl, 2
    je   df_slash
    cmp  cl, 5
    je   df_slash
    mov  bl, cl                     # digit index = column - slashes before it
    cmp  cl, 2
    jb   df_idx1
    dec  bl
df_idx1:
    cmp  cl, 5
    jb   df_idx2
    dec  bl
df_idx2:
    cmp  bl, byte ptr [NDIG]
    jae  df_blank
    xor  bh, bh
    mov  al, byte ptr [bx + BUF]
    jmp  df_put
df_slash:
    mov  al, '/'
    jmp  df_put
df_blank:
    mov  al, '_'
df_put:
    push cx
    call lcd_data
    pop  cx
    inc  cl
    cmp  cl, 10
    jb   df_loop
    ret

# ================================================================ dates
# BUF "DDMMYYYY" -> DAY, MON, YEAR
parse_date:
    mov  si, offset BUF
    call two_digits
    mov  word ptr [DAY], ax
    call two_digits
    mov  word ptr [MON], ax
    call two_digits
    mov  bx, 100
    mul  bx
    push ax
    call two_digits
    pop  bx
    add  ax, bx
    mov  word ptr [YEAR], ax
    ret

# [SI], [SI+1] ASCII digits -> AX value; SI += 2
two_digits:
    mov  al, byte ptr [si]
    sub  al, '0'
    mov  ah, 10
    mul  ah                         # AX = AL * 10
    mov  bl, byte ptr [si + 1]
    sub  bl, '0'
    xor  bh, bh
    add  ax, bx
    add  si, 2
    ret

# CF = 1 if DAY/MON/YEAR is not a real date.
validate_date:
    mov  ax, word ptr [YEAR]
    or   ax, ax
    jz   vd_bad
    mov  ax, word ptr [MON]
    or   ax, ax
    jz   vd_bad
    cmp  ax, 12
    ja   vd_bad
    mov  ax, word ptr [DAY]
    or   ax, ax
    jz   vd_bad
    call days_in_month
    cmp  word ptr [DAY], ax
    ja   vd_bad
    clc
    ret
vd_bad:
    stc
    ret

# AX = number of days in MON of YEAR
days_in_month:
    mov  bx, word ptr [MON]
    cmp  bx, 2
    jne  dim_not_feb
    call is_leap
    mov  ax, 28
    adc  ax, 0                      # 29 in a leap year
    ret
dim_not_feb:
    mov  ax, 31
    cmp  bx, 4
    je   dim_30
    cmp  bx, 6
    je   dim_30
    cmp  bx, 9
    je   dim_30
    cmp  bx, 11
    je   dim_30
    ret
dim_30:
    mov  ax, 30
    ret

# CF = 1 if YEAR is a leap year (Gregorian).
is_leap:
    mov  ax, word ptr [YEAR]
    xor  dx, dx
    mov  cx, 400
    div  cx
    or   dx, dx
    jz   il_yes
    mov  ax, word ptr [YEAR]
    xor  dx, dx
    mov  cx, 100
    div  cx
    or   dx, dx
    jz   il_no
    mov  ax, word ptr [YEAR]
    test al, 3
    jz   il_yes
il_no:
    clc
    ret
il_yes:
    stc
    ret

# DX:AX = day number of DAY/MON/YEAR (only differences are meaningful).
#   y' = YEAR - (MON <= 2), m' = (MON + 9) mod 12
#   n  = 365 y' + y'/4 - y'/100 + y'/400 + (153 m' + 2) / 5 + DAY
date_serial:
    mov  ax, word ptr [YEAR]
    mov  bx, word ptr [MON]
    cmp  bx, 2
    ja   ds_march_on
    dec  ax
    add  bx, 12
ds_march_on:
    sub  bx, 3
    mov  word ptr [YS], ax

    mov  cx, 365
    mul  cx
    mov  word ptr [ACC_LO], ax
    mov  word ptr [ACC_HI], dx

    mov  ax, word ptr [YS]
    shr  ax, 1
    shr  ax, 1
    add  word ptr [ACC_LO], ax
    adc  word ptr [ACC_HI], 0

    mov  ax, word ptr [YS]
    xor  dx, dx
    mov  cx, 100
    div  cx
    sub  word ptr [ACC_LO], ax
    sbb  word ptr [ACC_HI], 0

    mov  ax, word ptr [YS]
    xor  dx, dx
    mov  cx, 400
    div  cx
    add  word ptr [ACC_LO], ax
    adc  word ptr [ACC_HI], 0

    mov  ax, bx
    mov  cx, 153
    mul  cx
    add  ax, 2
    xor  dx, dx
    mov  cx, 5
    div  cx
    add  word ptr [ACC_LO], ax
    adc  word ptr [ACC_HI], 0

    mov  ax, word ptr [DAY]
    add  word ptr [ACC_LO], ax
    adc  word ptr [ACC_HI], 0

    mov  ax, word ptr [ACC_LO]
    mov  dx, word ptr [ACC_HI]
    ret

# Print DX:AX in decimal at the LCD cursor.
print_u32:
    mov  di, offset NUMBUF + 10
    mov  byte ptr [di], 0
pu_loop:
    mov  cx, 10
    mov  bx, ax                     # low word
    mov  ax, dx
    xor  dx, dx
    div  cx                         # high / 10
    mov  si, ax                     # new high word
    mov  ax, bx
    div  cx                         # (rem:low) / 10
    add  dl, '0'
    dec  di
    mov  byte ptr [di], dl
    mov  dx, si
    mov  bx, ax
    or   bx, dx
    jnz  pu_loop
pu_print:
    mov  al, byte ptr [di]
    or   al, al
    jz   pu_done
    call lcd_data
    inc  di
    jmp  pu_print
pu_done:
    ret

# ================================================================ keypad
# Wait for a new key press (after the previous key is released).
# Returns AL = key character.
get_key:
gk_release:
    call scan_keys
    or   al, al
    jnz  gk_release
    mov  cx, DEBOUNCE_MS
    call delay_ms
    call scan_keys
    or   al, al
    jnz  gk_release
gk_press:
    call scan_keys
    or   al, al
    jz   gk_press
    mov  byte ptr [KEY_TMP], al
    mov  cx, DEBOUNCE_MS
    call delay_ms
    call scan_keys
    cmp  al, byte ptr [KEY_TMP]
    jne  gk_press
    ret

# One scan of the matrix. AL = key character, or 0 if none pressed.
scan_keys:
    push bx
    push cx
    xor  bl, bl                     # row
sk_row:
    mov  cl, bl
    mov  al, 1
    shl  al, cl
    not  al
    and  al, 0x0F                   # this row LOW, others HIGH
    out  PORT_C, al
    nop
    nop
    in   al, PORT_C
    mov  cl, 4
    shr  al, cl
    not  al
    and  al, 0x0F                   # 1 = column pulled LOW = key down
    jnz  sk_found
    inc  bl
    cmp  bl, 4
    jb   sk_row
    mov  al, ROWS_IDLE
    out  PORT_C, al
    xor  al, al
    pop  cx
    pop  bx
    ret
sk_found:
    xor  bh, bh                     # column = lowest set bit
sk_col:
    test al, 1
    jnz  sk_have
    shr  al, 1
    inc  bh
    jmp  sk_col
sk_have:
    mov  al, bl
    shl  al, 1
    shl  al, 1
    add  al, bh                     # index = row * 4 + column
    push ds
    push ax
    mov  ax, cs
    mov  ds, ax
    pop  ax
    mov  bx, offset key_table
    xlat                            # AL = key_table[AL]
    pop  ds
    push ax
    mov  al, ROWS_IDLE
    out  PORT_C, al
    pop  ax
    pop  cx
    pop  bx
    ret

# ================================================================ LCD
lcd_clear:
    mov  al, 0x01
    call lcd_command
    ret

# AL = command
lcd_command:
    out  PORT_A, al
    mov  al, 0x00                   # RS=0, E=0
    out  PORT_B, al
    mov  al, 0x04                   # RS=0, E=1
    out  PORT_B, al
    mov  al, 0x00                   # RS=0, E=0
    out  PORT_B, al
    call delay_short
    ret

# AL = character
lcd_data:
    out  PORT_A, al
    mov  al, 0x01                   # RS=1, E=0
    out  PORT_B, al
    mov  al, 0x05                   # RS=1, E=1
    out  PORT_B, al
    mov  al, 0x01                   # RS=1, E=0
    out  PORT_B, al
    call delay_short
    ret

# SI = 0-terminated string in ROM, printed at the cursor.
lcd_print:
    push ds
    mov  ax, cs
    mov  ds, ax
lp_loop:
    lodsb
    or   al, al
    jz   lp_done
    call lcd_data
    jmp  lp_loop
lp_done:
    pop  ds
    ret

# SI = message: clear, show it on line 1 for ERROR_MS.
show_error:
    call lcd_clear
    call lcd_print
    mov  cx, ERROR_MS
    call delay_ms
    ret

# ================================================================ delays
delay_short:
    mov  cx, SHORT_DELAY
ds_loop:
    loop ds_loop
    ret

# CX = milliseconds (at least)
delay_ms:
dm_outer:
    push cx
    mov  cx, MS_LOOPS
dm_inner:
    loop dm_inner
    pop  cx
    loop dm_outer
    ret

# ================================================================ ROM data
key_table:
    .ascii "123A"
    .ascii "456B"
    .ascii "789C"
    .ascii "*0#D"

msg_dob:     .asciz "DATE OF BIRTH:"
msg_today:   .asciz "TODAY'S DATE:"
msg_result:  .asciz "DAYS LIVED:"
msg_invalid: .asciz "INVALID DATE"
msg_before:  .asciz "BEFORE BIRTH!"

# Reset vector: physical FFFF0h = ROM offset 1FF0h, JMP FAR FE00:0000
    .org 0x1FF0, 0xFF
    .byte 0xEA, 0x00, 0x00, 0x00, 0xFE
    .org 0x2000, 0xFF
