/* EVKLite PA06/PA07 SWD at a measured 300 MHz CPU clock.
 * Keep each data bit to six or five core cycles respectively.
 * FGPIO input propagation makes ACK and data sampling phase-sensitive.
 * Run from ILM (.fast) and keep instruction order within each bit period.
 */

.equ FGPIO_BASE,          0x000c0000
.equ FGPIO_DI_VAL_OFFSET, 0x000
.equ FGPIO_DO_VAL_OFFSET, 0x100
.equ FGPIO_DO_SET_OFFSET, 0x104
.equ FGPIO_DO_CLR_OFFSET, 0x108
.equ FGPIO_OE_SET_OFFSET, 0x204
.equ FGPIO_OE_CLR_OFFSET, 0x208
.equ SWDIO_SHIFT,         7
.equ SWCLK_OFFSET,        (1 << 6)
.equ SWDIO_OFFSET,        (1 << SWDIO_SHIFT)
.equ SWDIR_OFFSET,        (1 << 30)
.equ ACK_OK_MASK,         1
.equ ACK_WAIT_MASK,       2
.equ ACK_FAULT_MASK,      4
.equ ACK_ERROR_MASK,      8

.section .fast, "ax"

.macro sample_data_50 previous, next, bit
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    bexti   t6, \previous, SWDIO_SHIFT
    slli    t6, t6, \bit
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    or      a5, a5, t6
    lw      \next, FGPIO_DI_VAL_OFFSET(t0)
.endm

.macro sample_data_60 previous, next
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    bexti   t6, \previous, SWDIO_SHIFT
    sh1add  a5, a5, t6
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    lw      \next, FGPIO_DI_VAL_OFFSET(t0)
.endm

.align 2
.global swd_fast50_read
.type   swd_fast50_read, @function
swd_fast50_read:
    csrrci  zero, mstatus, 8
    li      t0, FGPIO_BASE
    li      t1, SWDIR_OFFSET
    li      t2, SWCLK_OFFSET

    /* Shift out the eight-bit request LSB first. */
    andi    t3, a0, 1
    .rept 8
    slli    t3, t3, SWDIO_SHIFT
    or      t3, t3, t1
    sw      t3, FGPIO_DO_VAL_OFFSET(t0)
    srli    a0, a0, 1
    andi    t3, a0, 1
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    .endr
    nop
    li      t3, SWDIO_OFFSET
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    sw      t1, FGPIO_DO_CLR_OFFSET(t0)
    sw      t3, FGPIO_OE_CLR_OFFSET(t0)
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    nop

    /* The target now owns SWDIO. */
    mv      a5, x0
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    nop
    nop
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    nop
    nop
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    nop
    nop
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    nop
    nop
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    nop
    nop
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    lw      a6, FGPIO_DI_VAL_OFFSET(t0)
    nop
    bexti   a0, a6, SWDIO_SHIFT
    nop
    nop
    nop
    lw      a6, FGPIO_DI_VAL_OFFSET(t0)
    nop
    bexti   a6, a6, SWDIO_SHIFT
    sh1add  a0, a6, a0
    nop
    li      t6, 0x80000000
    lw      a6, FGPIO_DI_VAL_OFFSET(t0)
    li      t3, ACK_OK_MASK
    bexti   a6, a6, SWDIO_SHIFT
    sh2add  a0, a6, a0
    bne     a0, t3, .L_50_bad_ack

.L_50_ack_ok:
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    nop
    nop
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    nop
    lw      a6, FGPIO_DI_VAL_OFFSET(t0)
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    nop
    nop
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    nop
    lw      a7, FGPIO_DI_VAL_OFFSET(t0)

    /* FGPIO data becomes visible one bit later at this sampling phase. */
    .set bit50, 0
    .rept 16
    sample_data_50 a7, a6, bit50
    .set bit50, bit50 + 1
    sample_data_50 a6, a7, bit50
    .set bit50, bit50 + 1
    .endr

    mv      t4, a7
    sw      t1, FGPIO_DO_SET_OFFSET(t0)
    bexti   t4, t4, SWDIO_SHIFT
    cpop    t5, a5
    andi    t5, t5, 1
    li      t3, SWDIO_OFFSET
    sw      t3, FGPIO_OE_SET_OFFSET(t0)
    sw      t3, FGPIO_DO_SET_OFFSET(t0)
    sw      a5, 0(a1)
    beq     t4, t5, .L_50_parity_done
    li      a0, ACK_ERROR_MASK

.L_50_parity_done:
    csrrsi  zero, mstatus, 8
    ret

.L_50_bad_ack:
    li      t4, ACK_WAIT_MASK
    li      t5, ACK_FAULT_MASK
    beq     a0, t4, .L_50_wait
    beq     a0, t5, .L_50_fault
    j       .L_50_illegal_ack

.L_50_wait:
.L_50_fault:
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    sw      t1, FGPIO_DO_SET_OFFSET(t0)
    li      t3, SWDIO_OFFSET
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    sw      t3, FGPIO_DO_SET_OFFSET(t0)
    sw      t3, FGPIO_OE_SET_OFFSET(t0)
    csrrsi  zero, mstatus, 8
    ret

.L_50_illegal_ack:
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    sw      t1, FGPIO_DO_SET_OFFSET(t0)
    li      t3, SWDIO_OFFSET
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    nop
    nop
    sw      t3, FGPIO_DO_SET_OFFSET(t0)
    sw      t3, FGPIO_OE_SET_OFFSET(t0)
    csrrsi  zero, mstatus, 8
    ret
.size swd_fast50_read, . - swd_fast50_read

.align 2
.global swd_fast60_seq
.type   swd_fast60_seq, @function
swd_fast60_seq:
    li      t0, FGPIO_BASE
    li      t1, SWDIR_OFFSET
    li      t2, SWCLK_OFFSET
    srli    a3, a0, 3
    andi    a4, a0, 0x7
    beqz    a3, swj_send_tail_start

swj_loop_send_pack_start:
    lbu     a6, 0(a1)
    addi    a1, a1, 1
    andi    t3, a6, 1
.rept 8
    slli    t3, t3, SWDIO_SHIFT
    sw      t3, FGPIO_DO_VAL_OFFSET(t0)
    srli    a6, a6, 1
    andi    t3, a6, 1
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
.endr
    addi    a3, a3, -1
    bnez    a3, swj_loop_send_pack_start# 循环向后跳转，BTFN 预测为 Taken

swj_send_tail_start:
    beqz    a4, swj_send_end
    lbu     a6, 0(a1)
    andi    t3, a6, 1

swj_loop_send_tail_start:
    slli    t3, t3, SWDIO_SHIFT
    sw      t3, FGPIO_DO_VAL_OFFSET(t0)
    srli    a6, a6, 1
    andi    t3, a6, 1
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    addi    a4, a4, -1
    bnez    a4, swj_loop_send_tail_start# 循环向后跳转，BTFN 预测为 Taken

swj_send_end:
    ret
.size swd_fast60_seq, . - swd_fast60_seq

.macro send_request
    csrrci  zero, mstatus, 8
    li      t0, FGPIO_BASE
    li      t2, SWCLK_OFFSET
    andi    t3, a0, 1
    .rept 8
    slli    t3, t3, SWDIO_SHIFT
    sw      t3, FGPIO_DO_VAL_OFFSET(t0)
    srli    a0, a0, 1
    andi    t3, a0, 1
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    .endr
.endm

    /* Three SWCLK pulses, then drain the delayed ACK samples. */

.macro sample_ack
    .rept 3
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    nop
    nop
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    lw      a6, FGPIO_DI_VAL_OFFSET(t0)
    .endr
    nop
    bexti   a0, a6, SWDIO_SHIFT
    nop
    nop
    lw      a6, FGPIO_DI_VAL_OFFSET(t0)
    nop
    bexti   a6, a6, SWDIO_SHIFT
    sh1add  a0, a6, a0
    nop
    lw      a6, FGPIO_DI_VAL_OFFSET(t0)
    nop
    bexti   a6, a6, SWDIO_SHIFT
    sh2add  a0, a6, a0
.endm

.macro return_to_host
    li      t3, SWDIO_OFFSET
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    nop
    nop
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    sw      t3, FGPIO_DO_SET_OFFSET(t0)
    sw      t3, FGPIO_OE_SET_OFFSET(t0)
.endm

.align 2
.global swd_fast60_write
.type swd_fast60_write, @function
swd_fast60_write:
    send_request
    lw      t6, 0(a1)
    li      t3, SWDIO_OFFSET
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    sw      t3, FGPIO_OE_CLR_OFFSET(t0)
    cpop    a5, t6
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    andi    a5, a5, 1
    sample_ack
    return_to_host
    li      t3, ACK_OK_MASK
    bne     a0, t3, .L_write_out
    andi    t3, t6, 1
    .rept 32
    slli    t3, t3, SWDIO_SHIFT
    sw      t3, FGPIO_DO_VAL_OFFSET(t0)
    srli    t6, t6, 1
    andi    t3, t6, 1
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    .endr
    slli    t3, a5, SWDIO_SHIFT
    sw      t3, FGPIO_DO_VAL_OFFSET(t0)
    li      t4, SWDIO_OFFSET
    nop
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    nop
    sw      t4, FGPIO_DO_SET_OFFSET(t0)

.L_write_out:
    csrrsi  zero, mstatus, 8
    ret

.size swd_fast60_write, . - swd_fast60_write

.align 2
.global swd_fast60_read
.type swd_fast60_read, @function
swd_fast60_read:
    send_request
    li      t3, SWDIO_OFFSET
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    sw      t3, FGPIO_OE_CLR_OFFSET(t0)
    mv      a5, zero
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    nop
    sample_ack
    li      t3, ACK_OK_MASK
    bne     a0, t3, .L_bad_read
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)

    /* Preload the reversal masks while the first data bits travel through FGPIO. */
    li      t1, 0x55555555
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    lw      a6, FGPIO_DI_VAL_OFFSET(t0)
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    li      a2, 0x33333333
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    lw      a7, FGPIO_DI_VAL_OFFSET(t0)
    sw      t2, FGPIO_DO_CLR_OFFSET(t0)
    li      a3, 0x0f0f0f0f
    sw      t2, FGPIO_DO_SET_OFFSET(t0)
    lw      a6, FGPIO_DI_VAL_OFFSET(t0)

    /* The five-cycle path has a two-bit pipeline delay. Capture one
     * FGPIO sample and merge an earlier sample in each clock period. */
    .rept 15
    sample_data_60 a6, a7
    sample_data_60 a7, a6
    .endr
    sample_data_60 a6, a7

    nop
    bexti   t6, a7, SWDIO_SHIFT
    sh1add  a5, a5, t6
    nop
    lw      t4, FGPIO_DI_VAL_OFFSET(t0)
    li      t3, SWDIO_OFFSET
    sw      t3, FGPIO_DO_SET_OFFSET(t0)
    sw      t3, FGPIO_OE_SET_OFFSET(t0)
    bexti   t4, t4, SWDIO_SHIFT
    cpop    t5, a5
    andi    t5, t5, 1
    beq     t4, t5, .L_reverse
    li      a0, ACK_ERROR_MASK

.L_reverse:
    srli    t4, a5, 1
    and     t4, t4, t1
    and     t5, a5, t1
    sh1add  a5, t5, t4
    srli    t4, a5, 2
    and     t4, t4, a2
    and     t5, a5, a2
    sh2add  a5, t5, t4
    srli    t4, a5, 4
    and     t4, t4, a3
    and     t5, a5, a3
    slli    t5, t5, 4
    or      a5, t4, t5
    rev8    a5, a5
    sw      a5, 0(a1)
    csrrsi  zero, mstatus, 8
    ret

.L_bad_read:
    return_to_host
    csrrsi  zero, mstatus, 8
    ret
.size swd_fast60_read, . - swd_fast60_read
