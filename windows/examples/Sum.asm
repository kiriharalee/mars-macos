# Interactive MIPS Calculator — tests syscall 5 (read_int) and syscall 1 (print_int)
.data
prompt1: .asciiz "Enter first integer: "
prompt2: .asciiz "Enter second integer: "
result:  .asciiz "Sum = "
nl:      .asciiz "\n"

.text
.globl main
main:
    li   $v0, 4
    la   $a0, prompt1
    syscall

    li   $v0, 5             # read_int -> $v0
    syscall
    move $s0, $v0

    li   $v0, 4
    la   $a0, prompt2
    syscall

    li   $v0, 5
    syscall
    move $s1, $v0

    add  $s2, $s0, $s1

    li   $v0, 4
    la   $a0, result
    syscall

    li   $v0, 1
    move $a0, $s2
    syscall

    li   $v0, 4
    la   $a0, nl
    syscall

    li   $v0, 10
    syscall
