# Bitmap Display Demo — Open Tools -> Bitmap Display
# Settings: Base = 0x10008000 ($gp), Unit = 8x8, Display = 512x512 (64x64 units)
.text
.globl main
main:
    li   $s0, 0x10008000    # framebuffer base ($gp)
    li   $t0, 0             # y = 0..63
y_loop:
    li   $t1, 0             # x = 0..63
x_loop:
    # Compute warm Martian sunset RGB: R = 255 - y*2, G = 40 + x*2, B = 32 + y*2
    sll  $t2, $t0, 1
    li   $t3, 255
    sub  $t3, $t3, $t2      # R
    sll  $t4, $t1, 1
    addi $t4, $t4, 40       # G
    sll  $t5, $t0, 1
    addi $t5, $t5, 32       # B

    sll  $t3, $t3, 16
    sll  $t4, $t4, 8
    or   $t6, $t3, $t4
    or   $t6, $t6, $t5

    sw   $t6, 0($s0)
    addi $s0, $s0, 4
    addi $t1, $t1, 1
    blt  $t1, 64, x_loop

    addi $t0, $t0, 1
    blt  $t0, 64, y_loop

    li   $v0, 10
    syscall
