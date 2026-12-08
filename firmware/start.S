    .section .text.init, "ax"
    .option norvc
    .option norelax
    .global _reset_vector, _irq_entry
_reset_vector:
    j _start
    .org 0x10
_irq_entry:
    j irq_entry

_start:
    la sp, __stack_top
    la t0, __data_load
    la t1, __data_start
    la t2, __data_end
1:  beq t1, t2, 2f
    lw t3, 0(t0)
    sw t3, 0(t1)
    addi t0, t0, 4
    addi t1, t1, 4
    j 1b
2:  la t1, __bss_start
    la t2, __bss_end
3:  beq t1, t2, 4f
    sw zero, 0(t1)
    addi t1, t1, 4
    j 3b
4:  call main
5:  j 5b

    .section .text
    .macro caller_registers op
    \op ra,  0(sp)
    \op t0,  4(sp)
    \op t1,  8(sp)
    \op t2, 12(sp)
    \op t3, 16(sp)
    \op t4, 20(sp)
    \op t5, 24(sp)
    \op t6, 28(sp)
    \op a0, 32(sp)
    \op a1, 36(sp)
    \op a2, 40(sp)
    \op a3, 44(sp)
    \op a4, 48(sp)
    \op a5, 52(sp)
    \op a6, 56(sp)
    \op a7, 60(sp)
    .endm

irq_entry:
    addi sp, sp, -64
    caller_registers sw
    .word 0x0000850b        /* getq a0, q1: pending interrupt bitmap */
    call irq_handler
#ifdef DMA_BENCH
    /* The benchmark enables only DMA IRQ in its background function.
       Resume at its return path after servicing that IRQ. */
    li t0, -1
    .word 0x0602800b        /* maskirq zero, t0 */
    la t0, bench_resume
    .word 0x0202800b        /* setq q0, t0 */
#endif
    caller_registers lw
    addi sp, sp, 64
    .word 0x0400000b        /* retirq: return PC from q0 */

    .global enable_uart_irq
enable_uart_irq:
    li t0, -9
    .word 0x0602800b        /* maskirq zero, t0: enable external IRQ 3 */
    ret

    /* This smoke probe keeps caller-saved registers live across a real IRQ.
       All comparison scratch lives in ABI-preserved registers. */
    .macro probe_regs op
    \op t0
    \op t1
    \op t2
    \op t3
    \op t4
    \op t5
    \op t6
    \op a0
    \op a1
    \op a2
    \op a3
    \op a4
    \op a5
    \op a6
    \op a7
    \op gp
    \op tp
    .endm
    .macro init_probe reg
    mv \reg, s2
    .endm
    .macro check_probe reg
    bne \reg, s2, 7f
    .endm

    .global probe_context
probe_context:
    addi sp, sp, -32
    sw s0, 0(sp)
    sw s1, 4(sp)
    sw s2, 8(sp)
    sw s3, 12(sp)
    sw s4, 16(sp)
    sw gp, 20(sp)
    sw tp, 24(sp)
    la s0, irq_count
    li s2, 0x13579bdf
    mv s3, ra
    mv s4, sp
    probe_regs init_probe
6:  lw s1, 0(s0)
    beqz s1, 6b
    probe_regs check_probe
    bne ra, s3, 7f
    bne sp, s4, 7f
    li a0, 0
    j 8f
7:  li a0, 1
8:  mv ra, s3
    mv sp, s4
    lw s0, 0(sp)
    lw s1, 4(sp)
    lw s2, 8(sp)
    lw s3, 12(sp)
    lw s4, 16(sp)
    lw gp, 20(sp)
    lw tp, 24(sp)
    addi sp, sp, 32
    ret

    .global enable_dma_irq
enable_dma_irq:
    li t0, -17
    .word 0x0602800b        /* maskirq zero, t0: enable external IRQ 4 */
    ret

#ifdef DMA_BENCH
    .global bench_background, bench_resume, bench_cpu_work, bench_cpu_work_end
bench_background:
    li a1, 0
    li a2, 0
    la a3, background_memory
    li t0, -17
    .word 0x0602800b
    beqz a0, 2f
1:  lw a2, 0(a3)
    addi a2, a2, 1
    sw a2, 0(a3)
    addi a1, a1, 1
    j 1b
2:  addi a2, a2, 1
    addi a1, a1, 1
    j 2b
bench_resume:
    mv a0, a1
    ret

bench_cpu_work:
    la a3, background_memory
    lw a2, 0(a3)
    addi a2, a2, 1
    sw a2, 0(a3)
    ret
bench_cpu_work_end:
#endif
