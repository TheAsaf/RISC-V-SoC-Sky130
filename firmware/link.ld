OUTPUT_ARCH(riscv)
ENTRY(_reset_vector)

MEMORY {
    ROM (rx) : ORIGIN = 0x00000000, LENGTH = 8K
    SRAM (rw) : ORIGIN = 0x00010000, LENGTH = 1K
}

SECTIONS {
    .text : {
        KEEP(*(.text.init))
        *(.text .text.*)
        *(.rodata .rodata.* .srodata .srodata.*)
        . = ALIGN(4);
    } > ROM

    .data : {
        __data_start = .;
        *(.data .data.* .sdata .sdata.*)
        . = ALIGN(4);
        __data_end = .;
    } > SRAM AT> ROM
    __data_load = LOADADDR(.data);

    .bss (NOLOAD) : {
        __bss_start = .;
        *(.bss .bss.* .sbss .sbss.*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > SRAM

    __stack_top = ORIGIN(SRAM) + LENGTH(SRAM);
    __stack_bottom = __stack_top - 256;
    __trace_addr = __stack_bottom - 4;

    ASSERT(_reset_vector == ORIGIN(ROM), "reset vector moved")
    ASSERT(_irq_entry == ORIGIN(ROM) + 0x10, "IRQ vector moved")
    ASSERT(__data_load + SIZEOF(.data) <= ORIGIN(ROM) + LENGTH(ROM), "boot ROM overflow")
    ASSERT(__data_start >= ORIGIN(SRAM) && __bss_end <= __trace_addr, "data/BSS overlap the stack")
    ASSERT((__stack_top & 15) == 0, "stack is not 16-byte aligned")

    /DISCARD/ : { *(.comment .riscv.attributes .eh_frame .note.*) }
}
