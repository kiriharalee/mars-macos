# Read a number from Run I/O and double it.
.data
prompt: .asciiz "Enter a number: "
reply:  .asciiz "Twice that is "

.text
.globl main
main:
    li    $v0, 4
    la    $a0, prompt
    syscall

    li    $v0, 5           # Read an integer
    syscall
    addu  $t0, $v0, $v0    # Double the input

    li    $v0, 4
    la    $a0, reply
    syscall
    li    $v0, 1
    move  $a0, $t0
    syscall

    li    $v0, 10
    syscall
