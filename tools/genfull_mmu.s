.section .text
.global _start
_start:
    # Return to M-mode, which clears MPP on this GenFull configuration.
    la t0, after_mret
    csrw mepc, t0
    mret
after_mret:
    li t0, 0x80080001
    csrw satp, t0
    li t0, 0x20000
    csrs mstatus, t0
    li t0, 0xc0000000
    lw t1, 0(t0)
    li t2, 0x12345678
    bne t1, t2, fail
    li t0, 0xf00fff20
    sw zero, 0(t0)
1:  j 1b
fail:
    li t0, 0xf00fff20
    sw t1, 0(t0)
    j fail
