/******************************************************************************
 * qemu_startup.s
 *
 * ARM Cortex-A9 Bare-Metal Startup Code
 * Target: Zynq-7010 (Zybo Z10) — QEMU xilinx-zynq-a9 machine
 *
 * This startup code:
 *   1. Sets up the vector table
 *   2. Initializes stack pointer for each processor mode
 *   3. Configures MMU with flat (identity) mapping
 *   4. Invalidates caches and TLBs
 *   5. Enables VFP/NEON coprocessor
 *   6. Copies initialized data from ROM to RAM
 *   7. Zeroes the BSS section
 *   8. Branches to C main() function
 *
 * Memory Map (QEMU xilinx-zynq-a9):
 *   0x0000_0000 - 0x0003_FFFF : On-Chip Memory (OCM)
 *   0x0010_0000 - 0x3FFF_FFFF : DDR RAM (QEMU default)
 *   0xE000_1000 - 0xE000_1FFF : UART0
 *   0xF800_0000 - 0xF800_0FFF : System Level Control Registers
 *   0x4000_0000 - 0x4000_FFFF : CNN Accelerator registers
 *   0x4001_0000 - 0x4001_FFFF : DMA Controller registers
 *   0x4002_0000 - 0x4002_FFFF : CNN Weight BRAM
 *   0x4003_0000 - 0x4003_FFFF : CNN Pixel Input Buffer
 *   0x4004_0000 - 0x4004_FFFF : CNN Output Buffer
 *
 *****************************************************************************/

    .syntax unified
    .arch armv7-a
    .section .vectors, "ax"
    .global _vector_table
    .type   _vector_table, %function

/*============================================================================
 * ARM Exception Vector Table
 *============================================================================*/
_vector_table:
    b   _reset                  /* 0x00: Reset                   */
    b   _undef_handler          /* 0x04: Undefined Instruction   */
    b   _svc_handler            /* 0x08: Software Interrupt (SVC)*/
    b   _prefetch_handler       /* 0x0C: Prefetch Abort          */
    b   _data_handler           /* 0x10: Data Abort              */
    b   .                       /* 0x14: Reserved                */
    b   _irq_handler            /* 0x18: IRQ Interrupt           */
    b   _fiq_handler            /* 0x1C: FIQ Interrupt           */

/*============================================================================
 * Reset Handler — Entry Point
 *============================================================================*/
    .section .text.startup, "ax"
    .global _reset
    .type   _reset, %function

_reset:
    /*--------------------------------------------------------------
     * Step 1: Switch to SVC mode, disable interrupts
     *--------------------------------------------------------------*/
    cpsid   if, #0x13           /* SVC mode, IRQ/FIQ disabled     */

    /*--------------------------------------------------------------
     * Step 2: Check CPU ID — only CPU0 continues, CPU1 goes to WFI
     *--------------------------------------------------------------*/
    mrc     p15, 0, r0, c0, c0, 5   /* Read MPIDR              */
    and     r0, r0, #0x03           /* Extract CPU ID bits      */
    cmp     r0, #0x00
    beq     cpu0_init
    b       cpu1_wait

cpu1_wait:
    wfe
    b       cpu1_wait

cpu0_init:
    /*--------------------------------------------------------------
     * Step 3: Initialize Stack Pointers for all processor modes
     *--------------------------------------------------------------*/
    /* Stack base: top of 256KB, grows downward from 0x003F_FFFF */
    /* Using OCM for stack, DDR for heap                          */

    /* SVC mode stack (already in SVC mode) */
    ldr     sp, =_stack_top

    /* IRQ mode stack */
    cps     #0x12               /* Switch to IRQ mode            */
    ldr     sp, =(_stack_top - 0x1000)  /* 4KB IRQ stack        */

    /* FIQ mode stack */
    cps     #0x11               /* Switch to FIQ mode            */
    ldr     sp, =(_stack_top - 0x1800)  /* 2KB FIQ stack        */

    /* Abort mode stack */
    cps     #0x17               /* Switch to Abort mode          */
    ldr     sp, =(_stack_top - 0x2000)  /* 2KB Abort stack      */

    /* Undefined mode stack */
    cps     #0x1B               /* Switch to Undefined mode      */
    ldr     sp, =(_stack_top - 0x2800)  /* 2KB Undefined stack  */

    /* System mode stack (same as SVC) */
    cps     #0x1F               /* Switch to System mode         */
    ldr     sp, =_stack_top

    /* Return to SVC mode for rest of initialization */
    cps     #0x13

    /*--------------------------------------------------------------
     * Step 4: Enable VFP/NEON Coprocessor (CP10, CP11)
     *--------------------------------------------------------------*/
    mrc     p15, 0, r0, c1, c0, 2    /* Read CPACR             */
    orr     r0, r0, #(0xF << 20)     /* Enable CP10, CP11      */
    mcr     p15, 0, r0, c1, c0, 2    /* Write CPACR            */
    isb
    mov     r0, #0x40000000           /* Set EN bit in FPSCR    */
    vmsr    fpexc, r0

    /*--------------------------------------------------------------
     * Step 5: Invalidate Caches and TLBs
     *--------------------------------------------------------------*/
    /* Invalidate L1 I-cache */
    mov     r0, #0
    mcr     p15, 0, r0, c7, c5, 0     /* Invalidate entire I-cache */
    mcr     p15, 0, r0, c7, c5, 6     /* Invalidate BTB           */
    dsb
    isb

    /* Invalidate L1 D-cache (loop through sets/ways) */
    mov     r0, #0
inv_dcache_loop:
    mcr     p15, 0, r0, c7, c6, 2     /* Invalidate D-cache line  */
    add     r0, r0, #0x20              /* Next line (32 bytes)     */
    cmp     r0, #0x4000                /* 8KB D-cache size         */
    bne     inv_dcache_loop
    dsb

    /* Invalidate TLBs */
    mcr     p15, 0, r0, c8, c7, 0     /* Invalidate unified TLB  */
    mcr     p15, 0, r0, c8, c6, 0     /* Invalidate D-TLB        */
    mcr     p15, 0, r0, c8, c5, 0     /* Invalidate I-TLB        */
    dsb
    isb

    /*--------------------------------------------------------------
     * Step 6: Configure MMU — Flat (Identity) Mapping
     *--------------------------------------------------------------*/
    /* Create 4096 page table entries (4KB pages, 4GB address space) */
    /* Using section mappings (1MB) for simplicity — 4096 entries   */

    ldr     r0, =_ttb_base             /* Page table base address  */

    /* Fill all entries with: Section mapping, Normal memory,
     * Full access, Non-shareable, Non-executable */
    /* Section descriptor bits:
     *   [31:20] = PA[31:20] (physical address)
     *   [19]    = 0 (nG — non-global)
     *   [18]    = 0 (S — non-shared)
     *   [17]    = 0 (nG — non-Global, alias)
     *   [16]    = 0
     *   [15:14] = 0 (domain 0)
     *   [13:12] = 0
     *   [11:10] = 1 (TEX = 001 for normal cacheable memory)
     *   [9]     = 1 (AP[1] = 1 — full access)
     *   [8]     = 0
     *   [7:6]   = 0
     *   [5:4]   = 1 (AP[0] = 1, combined with AP[1] = RW)
     *   [3]     = 0 (not shared)
     *   [2:1]   = 0 (Outer Non-cacheable initially)
     *   [0]     = 1 (Section entry valid)
     *
     * Full section descriptor: PA | 0x15C2  (normal, cacheable, full access)
     * For device memory: PA | 0x1042 (device, full access)
     */

    mov     r1, #0                     /* Virtual address counter  */
    mov     r2, #4096                  /* Number of 1MB sections  */
    ldr     r3, =0x15C2                /* Normal cacheable memory  */

fill_tt_loop:
    orr     r4, r1, r3                 /* Combine PA + descriptor  */
    str     r4, [r0], #4               /* Store entry, advance ptr */
    add     r1, r1, #0x00100000        /* Next 1MB section         */
    subs    r2, r2, #1
    bne     fill_tt_loop

    /* Override device memory regions:
     *   UART0: 0xE000_1000 (1MB section at index 0xE00)
     *   System regs: 0xF800_0000 (1MB section at index 0xF80)
     *   CNN/DMA: 0x4000_0000 (1MB section at index 0x400)
     */
    ldr     r0, =_ttb_base
    ldr     r3, =0x1042                /* Device memory descriptor */

    /* UART and system registers at 0xE00 */
    ldr     r1, =0xE0000000
    orr     r4, r1, r3
    str     r4, [r0, #(0xE00 * 4)]

    /* System control registers at 0xF80 */
    ldr     r1, =0xF8000000
    orr     r4, r1, r3
    str     r4, [r0, #(0xF80 * 4)]

    /* CNN/DMA device registers at 0x400 */
    ldr     r1, =0x40000000
    orr     r4, r1, r3
    str     r4, [r0, #(0x400 * 4)]

    /* Set TTB0 (Translation Table Base 0) */
    ldr     r0, =_ttb_base
    mcr     p15, 0, r0, c2, c0, 0     /* Write TTBR0             */

    /* Set Domain Access Control — Domain 0 = Manager (full access) */
    mov     r0, #0x03
    mcr     p15, 0, r0, c3, c0, 0     /* Write DACR              */

    /* Enable MMU, I-cache, D-cache, Branch Prediction */
    mrc     p15, 0, r0, c1, c0, 0     /* Read SCTLR              */
    orr     r0, r0, #(1 << 12)        /* Enable I-cache (bit 12)  */
    orr     r0, r0, #(1 << 2)         /* Enable D-cache (bit 2)   */
    orr     r0, r0, #(1 << 11)        /* Enable branch prediction */
    orr     r0, r0, #(1 << 0)         /* Enable MMU (bit 0)       */
    mcr     p15, 0, r0, c1, c0, 0     /* Write SCTLR              */
    isb

    /*--------------------------------------------------------------
     * Step 7: Copy initialized data from ROM to RAM
     *--------------------------------------------------------------*/
    ldr     r0, =_data_load            /* Source (ROM address)     */
    ldr     r1, =_data_start           /* Destination (RAM start)  */
    ldr     r2, =_data_end             /* Destination (RAM end)    */
    cmp     r0, r1                     /* Skip if already in place */
    beq     copy_data_done

copy_data_loop:
    ldr     r3, [r0], #4
    str     r3, [r1], #4
    cmp     r1, r2
    bne     copy_data_loop

copy_data_done:

    /*--------------------------------------------------------------
     * Step 8: Zero the BSS section
     *--------------------------------------------------------------*/
    ldr     r0, =_bss_start
    ldr     r1, =_bss_end
    mov     r2, #0

zero_bss_loop:
    cmp     r0, r1
    strlt   r2, [r0], #4
    blt     zero_bss_loop

    /*--------------------------------------------------------------
     * Step 9: Initialize Zynq UART0 for debug output
     *--------------------------------------------------------------*/
    /* UART0 base: 0xE0001000 (already configured by QEMU) */
    /* For QEMU, the UART is pre-configured. Just enable. */

    /*--------------------------------------------------------------
     * Step 10: Branch to C main() function
     *--------------------------------------------------------------*/
    bl      main

    /*--------------------------------------------------------------
     * Step 11: If main() returns, halt using semihosting
     *--------------------------------------------------------------*/
halt:
    /* Semihosting angel_SWIreason_REPORT_EXCEPTION */
    mov     r0, #0x18                 /* ADP_Stopped_ApplicationExit */
    mov     r1, #0x20026              /* Parameter block              */
    bkpt    #0xAB                     /* Semihosting breakpoint       */
    b       halt

/*============================================================================
 * Exception Handlers
 *============================================================================*/

    .section .text, "ax"

_undef_handler:
    b       _undef_handler

_svc_handler:
    b       _svc_handler

_prefetch_handler:
    b       _prefetch_handler

_data_handler:
    b       _data_handler

/*--------------------------------------------------------------
 * IRQ Handler — Handles DMA and CNN completion interrupts
 *--------------------------------------------------------------*/
    .section .text, "ax"
    .global _irq_handler
    .type   _irq_handler, %function

_irq_handler:
    /* Save context */
    sub     lr, lr, #4               /* Adjust return address      */
    srsdb   sp!, #0x12               /* Save LR and SPSR to IRQ stack */
    cps     #0x13                     /* Switch to SVC mode         */
    push    {r0-r3, r12, lr}         /* Save working registers     */

    /* Check GIC Interrupt Acknowledge Register */
    ldr     r0, =0xF8F0010C          /* GIC CPU Interface: ICCIAR  */
    ldr     r1, [r0]                 /* Read interrupt ID          */
    and     r2, r1, #0x3FF           /* Extract interrupt ID       */

    /* DMA interrupt ID = 46 (Zynq PL IRQ) */
    cmp     r2, #46
    beq     dma_irq_handler

    /* CNN interrupt ID = 45 (Zynq PL IRQ) */
    cmp     r2, #45
    beq     cnn_irq_handler

    /* Unknown interrupt — just acknowledge */
    b       irq_done

dma_irq_handler:
    /* Clear DMA interrupt */
    ldr     r0, =0x40010020          /* DMA INTR_CLEAR register    */
    mov     r1, #1
    str     r1, [r0]

    /* Signal DMA completion to C code */
    ldr     r0, =dma_complete_flag
    mov     r1, #1
    str     r1, [r0]

    b       irq_done

cnn_irq_handler:
    /* Read CNN result */
    ldr     r0, =0x40000028          /* CNN RESULT register        */
    ldr     r1, [r0]
    ldr     r0, =cnn_result_value
    str     r1, [r0]

    /* Signal CNN completion to C code */
    ldr     r0, =cnn_complete_flag
    mov     r1, #1
    str     r1, [r0]

    b       irq_done

irq_done:
    /* Acknowledge interrupt in GIC */
    ldr     r0, =0xF8F00110          /* GIC CPU Interface: ICCEOIR */
    ldr     r1, =0xF8F0010C          /* Re-read ICCIAR value       */
    ldr     r2, [r1]
    str     r2, [r0]                 /* Write to ICCEOIR           */

    /* Restore context */
    pop     {r0-r3, r12, lr}         /* Restore working registers  */
    cps     #0x12                     /* Switch back to IRQ mode    */
    rfeia   sp!                       /* Return from exception      */

_fiq_handler:
    b       _fiq_handler

/*============================================================================
 * Shared Variables with C Code
 *============================================================================*/
    .section .bss
    .global dma_complete_flag
    .global cnn_complete_flag
    .global cnn_result_value

dma_complete_flag:
    .word   0

cnn_complete_flag:
    .word   0

cnn_result_value:
    .word   0

    .section .bss
    .align 14                         /* 16KB aligned for TTB      */
    .global _ttb_base
_ttb_base:
    .space 16384                      /* 16KB for translation table */

/*============================================================================
 * End of startup code
 *============================================================================*/
    .end
