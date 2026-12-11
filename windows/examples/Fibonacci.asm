# Fibonacci sequence  ·  first 12 terms
.data
title:  .asciiz "Fibonacci sequence:\n"
space:  .asciiz "  "
terms:  .space  48

.text
.globl main
main:
    la    $a0, title
    li    $v0, 4
    syscall

    la    $s0, terms        # Address of the next term
    li    $t0, 0            # Current value
    li    $t1, 1            # Next value
    li    $t2, 12           # Terms remaining

loop:
    sw    $t0, 0($s0)
    move  $a0, $t0
    li    $v0, 1            # Print the current term
    syscall
    la    $a0, space
    li    $v0, 4
    syscall

    addu  $t3, $t0, $t1
    move  $t0, $t1
    move  $t1, $t3
    addiu $s0, $s0, 4
    addiu $t2, $t2, -1
    bnez  $t2, loop
    nop

    li    $v0, 10
    syscall
