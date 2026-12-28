.include "airink_count.inc"
# MMIO: 0 request, 4 mode, 8 ROM pointer, 12 query index,
# 16 query word, 20 ROM word, 24 accelerator start, 28 done,
# 32 accelerator distance, 36 result (write completes request).
li s0, 0x10000000
poll:
 lw t0, 0(s0)
 beq t0, zero, poll
 lw s1, 4(s0)
 li s2, 0
 li s3, 65535
 li s4, 0
 li s5, NT
next_template:
 bne s1, zero, accelerated
 li s6, 0
 li s7, 0
 slli t0, s2, 3
 slli t1, s2, 2
 add s8, t0, t1
scalar_word:
 add t0, s8, s7
 sw t0, 8(s0)
 sw s7, 12(s0)
 lw a0, 16(s0)
 lw a1, 20(s0)
 li a2, 4
scalar_byte:
 andi t0, a0, 255
 andi t1, a1, 255
 sub t0, t0, t1
 srai t1, t0, 31
 xor t0, t0, t1
 sub t0, t0, t1
 add s6, s6, t0
 srli a0, a0, 8
 srli a1, a1, 8
 addi a2, a2, -1
 bne a2, zero, scalar_byte
 addi s7, s7, 1
 slti t0, s7, 12
 bne t0, zero, scalar_word
 j compare
accelerated:
 sw s2, 24(s0)
wait_acc:
 lw t0, 28(s0)
 beq t0, zero, wait_acc
 lw s6, 32(s0)
compare:
 bgeu s6, s3, skip
 mv s3, s6
 mv s4, s2
skip:
 addi s2, s2, 1
 bltu s2, s5, next_template
 sw s4, 36(s0)
 j poll
