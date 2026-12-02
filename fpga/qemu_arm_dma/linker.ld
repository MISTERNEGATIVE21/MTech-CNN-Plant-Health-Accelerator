/******************************************************************************
 * linker.ld
 *
 * Linker Script for ARM Cortex-A9 Bare-Metal
 * Target: Zynq-7010 (Zybo Z10) — QEMU xilinx-zynq-a9 machine
 *
 * Memory Layout:
 *   0x0010_0000 : QEMU kernel load address (entry point)
 *   0x0010_0000 - 0x0FFF_FFFF : DDR RAM (256MB in QEMU default config)
 *   0x0000_0000 - 0x0003_FFFF : On-Chip Memory (OCM, 256KB)
 *
 * The code is loaded at 0x0010_0000 by QEMU's -kernel flag.
 * Stack uses OCM (fast, low-latency) at the top of the address space.
 * Heap is placed after BSS in DDR.
 *
 *****************************************************************************/

/* Entry point — matches _reset label in qemu_startup.s */
ENTRY(_reset)

/* Memory regions */
MEMORY
{
    /* On-Chip Memory: 256KB at 0x0000_0000
     * Used for: Translation table, stacks, critical data */
    OCM (rwx) : ORIGIN = 0x00000000, LENGTH = 0x00040000   /* 256KB */

    /* DDR RAM: starts at 0x0010_0000 (QEMU default load address)
     * Used for: Code, data, heap
     * QEMU xilinx-zynq-a9 default: 1GB DDR from 0x0010_0000 */
    DDR (rwx) : ORIGIN = 0x00100000, LENGTH = 0x3FF00000   /* ~1GB */

    /* Device memory — not directly used by linker, but for reference */
    DEV (rw)  : ORIGIN = 0x40000000, LENGTH = 0x00050000   /* CNN + DMA */
}

SECTIONS
{
    /*======================================================================
     * Vector Table — Must be at the load address for QEMU
     *======================================================================*/
    .vectors 0x00100000 :
    {
        KEEP(*(.vectors))          /* Exception vector table           */
        . = ALIGN(4);
    } > DDR

    /*======================================================================
     * Text Section — Code
     *======================================================================*/
    .text :
    {
        *(.text.startup)           /* _reset and init code first       */
        *(.text .text.*)           /* All other code                   */
        . = ALIGN(4);
    } > DDR

    /*======================================================================
     * Read-Only Data
     *======================================================================*/
    .rodata :
    {
        *(.rodata .rodata.*)       /* Constants, string literals       */
        . = ALIGN(4);
    } > DDR

    /*======================================================================
     * ARM Exidx — Exception index tables (C++ unwind info)
     *======================================================================*/
    .ARM.exidx :
    {
        __exidx_start = .;
        *(.ARM.exidx*)
        __exidx_end = .;
        . = ALIGN(4);
    } > DDR

    /*======================================================================
     * Data Section — Initialized variables
     * The load address (LMA) is in DDR, virtual address (VMA) is also DDR
     * since we use flat mapping.
     *======================================================================*/
    _data_load = LOADADDR(.data);

    .data :
    {
        _data_start = .;
        *(.data .data.*)           /* Initialized global/static vars   */
        . = ALIGN(4);
        _data_end = .;
    } > DDR

    /*======================================================================
     * BSS Section — Zero-initialized variables
     *======================================================================*/
    .bss :
    {
        _bss_start = .;
        __bss_start__ = .;        /* GCC compatibility alias          */
        *(.bss .bss.*)             /* Uninitialized global/static     */
        *(COMMON)                  /* Common symbols                   */
        . = ALIGN(4);
        _bss_end = .;
        __bss_end__ = .;          /* GCC compatibility alias          */
    } > DDR

    /*======================================================================
     * Stack Configuration
     * Stack grows downward from top of OCM.
     * Layout (top of OCM = 0x0003_FFFF):
     *   0x0003_FFFF  _stack_top (SVC stack)
     *   0x0003_EFFF  IRQ stack
     *   0x0003_E7FF  FIQ stack
     *   0x0003_DFFF  Abort stack
     *   0x0003_D7FF  Undefined stack
     *   0x0003_CFFF  System stack
     *   0x0003_C000  Translation table base (16KB aligned)
     *======================================================================*/
    _stack_top = 0x00040000;       /* Top of OCM (grows downward)      */
    _ttb_base  = 0x0003C000;      /* Translation table in OCM         */

    /*======================================================================
     * Heap — Starts after BSS, grows upward
     *======================================================================*/
    . = ALIGN(8);
    _heap_start = .;
    _heap_end   = 0x40000000;     /* Before CNN device memory region  */
    _heap_size  = _heap_end - _heap_start;

    /*======================================================================
     * Discarded Sections
     *======================================================================*/
    /DISCARD/ :
    {
        *(.ARM.attributes)
        *(.comment)
        *(.note.*)
        *(.eh_frame*)
    }
}
