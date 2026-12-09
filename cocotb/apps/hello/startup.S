.section .text.start, "ax"

.global _start
.type _start, @function

.option norelax

_start:
    nop
    nop
    nop
    nop

    # Inicializar stack
    la sp, __stack_top

    # Conservar la convencion original de IO
    li gp, 0x00400000

    # Copiar .data desde Flash hacia RAM
    la t0, __data_load
    la t1, __data_start
    la t2, __data_end

copy_data:
    bgeu t1, t2, clear_bss_init

    lw t3, 0(t0)
    sw t3, 0(t1)

    addi t0, t0, 4
    addi t1, t1, 4

    j copy_data

clear_bss_init:
    la t0, __bss_start
    la t1, __bss_end

clear_bss:
    bgeu t0, t1, run_main

    sw zero, 0(t0)
    addi t0, t0, 4

    j clear_bss

run_main:
    call main

halt:
    j halt
