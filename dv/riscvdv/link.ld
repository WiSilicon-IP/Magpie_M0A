OUTPUT_ARCH("riscv")
ENTRY(_start)
SECTIONS {
 . = 0x4000;
 .text : { *(.text*) }
 . = ALIGN(16);
 .data : { *(.data*) *(.region*) }
 ASSERT(. <= 0xe000, "code and stack overlap scratch space")
 . = 0xfff0;
 .tohost : { *(.tohost) }
}
