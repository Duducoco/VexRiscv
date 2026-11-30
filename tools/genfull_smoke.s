.section .text
.globl _start
_start:
    li t0, 6
    li t1, 7
    mul t2, t0, t1
    li t3, 42
    li t4, 0xF00FFF20
    bne t2, t3, fail
    sw zero, 0(t4)
    j .

fail:
    li t5, 1
    sw t5, 0(t4)
    j .
