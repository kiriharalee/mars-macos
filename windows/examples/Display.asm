# Tools > Hardware lab > Bitmap. Each pixel is a 0x00RRGGBB word.
.text
.globl main
main:
    li    $t0, 0x10008000
    li    $t1, 0
pixel:
    andi  $t2, $t1, 15
    sll   $t2, $t2, 20
    srl   $t3, $t1, 4
    sll   $t3, $t3, 12
    or    $t4, $t2, $t3
    ori   $t4, $t4, 0x0099
    sw    $t4, 0($t0)
    addiu $t0, $t0, 4
    addiu $t1, $t1, 1
    blt   $t1, 256, pixel
    nop

    li    $t0, 0xFFFF0010
    li    $t1, 0x66
    sb    $t1, 1($t0)
    li    $t1, 0x5B
    sb    $t1, 0($t0)
    li    $v0, 10
    syscall
