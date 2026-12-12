/* SPDX-License-Identifier: Apache-2.0 */
/* The existing boot copy loop relocates code and initialized data together.
   The lower 40 KiB are executable. Keep mutable data outside that prefix. */
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY {
  ROM (rx)  : ORIGIN = 0, LENGTH = 64K
  RAM (rwx) : ORIGIN = 0x80000000, LENGTH = 64K - 16
}
SECTIONS {
  .boot : { *(.text.init) . = ALIGN(4); } > ROM
  .image : {
    __data_start = .;
    *(.text*) *(.rodata*) *(.srodata*)
    . = 40K;
    __mutable = .;
    *(.data*) *(.sdata*) . = ALIGN(4); __data_end = .;
  } > RAM AT > ROM
  __data_load = LOADADDR(.image);
  .bss (NOLOAD) : { __bss_start = .; *(.bss*) *(.sbss*) *(COMMON) . = ALIGN(4); __bss_end = .; } > RAM
  __global_pointer$ = __mutable + 0x800;
  __stack_top = ORIGIN(RAM) + LENGTH(RAM);
}
