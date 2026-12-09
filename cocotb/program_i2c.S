/* I2C integration test, RV32I. Reports via bus 0x00400008, not UART TX. */
.section .text
.globl _start
.macro COMMAND cmd
    addi x5, x0, \cmd
    sw x5, 4(x20)
1:  lw x6, 8(x20)
    andi x7, x6, 1
    bne x7, x0, 1b
.endm
.macro WRITE byte
    addi x5, x0, \byte
    sw x5, 0(x20)
    COMMAND 4
.endm
.macro REPORT_STATUS
    sw x6, 8(x21)
.endm
.macro REPORT_DATA
    lw x8, 0(x20)
    sw x8, 8(x21)
.endm
_start:
    nop
    nop
    nop
    nop
    lui x20, 0x410   /* I2C base 0x00410000 */
    lui x21, 0x400   /* Existing result bus */
    COMMAND 1
    REPORT_STATUS
    WRITE 0xA0       /* 7-bit address 0x50, write */
    REPORT_STATUS
    WRITE 0x12       /* Register pointer */
    REPORT_STATUS
    COMMAND 1        /* repeated START */
    REPORT_STATUS
    WRITE 0xA1       /* address 0x50, read */
    REPORT_STATUS
    COMMAND 8        /* read first byte, master ACK */
    REPORT_STATUS
    REPORT_DATA
    COMMAND 0x18     /* read last byte, master NACK */
    REPORT_STATUS
    REPORT_DATA
    COMMAND 2
    REPORT_STATUS
    COMMAND 1
    REPORT_STATUS
    WRITE 0xA2       /* address 0x51, absent device */
    REPORT_STATUS
    COMMAND 2
    REPORT_STATUS
    addi x8, x0, 0x55
    sw x8, 8(x21)
fin:
    jal x0, fin
