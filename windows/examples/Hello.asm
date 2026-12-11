# MARS for Windows  ·  Hello world
.data
greeting: .asciiz "Hello from MARS for Windows!\n"

.text
.globl main
main:
    li    $v0, 4           # Print a string
    la    $a0, greeting
    syscall

    li    $v0, 10          # Exit
    syscall
