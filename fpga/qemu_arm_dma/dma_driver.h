/******************************************************************************
 * dma_driver.h
 *
 * Register Definitions and Helper Functions for
 * CNN Accelerator + DMA Controller on Zybo Z10 (Zynq-7010)
 *
 * Memory Map:
 *   0x4000_0000 : CNN Accelerator registers
 *   0x4001_0000 : DMA Controller registers
 *   0x4002_0000 : CNN Weight BRAM (64KB)
 *   0x4003_0000 : CNN Pixel Input Buffer (16KB)
 *   0x4004_0000 : CNN Output Buffer (4KB)
 *   0xE000_1000 : UART0
 *   0xF8F0_0100 : Private Timer (CPU0)
 *   0xF8F0_0000 : SCU Registers
 *   0xF8F0_0100 : Global Timer
 *   0xF8F0_0200 : Private Timer (CPU0)
 *   0xF8F0_0600 : GIC Distributor
 *   0xF8F0_0100 : GIC CPU Interface
 *
 *****************************************************************************/

#ifndef DMA_DRIVER_H
#define DMA_DRIVER_H

#ifdef __cplusplus
extern "C" {
#endif

#include <stdint.h>

/*============================================================================
 * Memory Map Base Addresses
 *============================================================================*/
#define CNN_BASE_ADDR           0x40000000U
#define DMA_BASE_ADDR           0x40010000U
#define WEIGHT_BRAM_BASE        0x40020000U
#define PIXEL_BUF_BASE          0x40030000U
#define OUTPUT_BUF_BASE         0x40040000U

/*============================================================================
 * Zynq PS Peripheral Base Addresses
 *============================================================================*/
#define UART0_BASE              0xE0001000U
#define UART1_BASE              0xE0002000U
#define SCU_BASE                0xF8F00000U
#define GIC_DIST_BASE           0xF8F01000U
#define GIC_CPU_BASE            0xF8F00100U
#define PRIVATE_TIMER_BASE      0xF8F00600U
#define GLOBAL_TIMER_BASE       0xF8F00200U
#define SLCR_BASE               0xF8000000U

/*============================================================================
 * CNN Accelerator Register Offsets (Base: 0x4000_0000)
 *============================================================================*/
#define CNN_CTRL                0x00U   /* Control register                */
#define CNN_STATUS              0x04U   /* Status register                 */
#define CNN_LAYER_CFG           0x08U   /* Layer configuration             */
#define CNN_IMG_WIDTH           0x0CU   /* Input image width               */
#define CNN_IMG_HEIGHT          0x10U   /* Input image height              */
#define CNN_IMG_CH              0x14U   /* Input image channels            */
#define CNN_KERNEL_SIZE         0x18U   /* Convolution kernel size         */
#define CNN_NUM_FILTERS         0x1CU   /* Number of convolution filters   */
#define CNN_STRIDE              0x20U   /* Convolution stride              */
#define CNN_POOL_SIZE           0x24U   /* Pooling window size             */
#define CNN_RESULT              0x28U   /* Classification result           */
#define CNN_RESULT_CONF         0x2CU   /* Classification confidence       */
#define CNN_INTR_MASK           0x30U   /* Interrupt mask                  */
#define CNN_INTR_STATUS         0x34U   /* Interrupt status                */

/*============================================================================
 * CNN CTRL Register Bit Definitions
 *============================================================================*/
#define CNN_CTRL_START          (1U << 0)   /* Bit 0: Start inference    */
#define CNN_CTRL_RESET          (1U << 1)   /* Bit 1: Reset accelerator  */
#define CNN_CTRL_IRQ_EN         (1U << 2)   /* Bit 2: Enable interrupt   */

/*============================================================================
 * CNN STATUS Register Bit Definitions
 *============================================================================*/
#define CNN_STATUS_BUSY         (1U << 0)   /* Bit 0: Accelerator busy   */
#define CNN_STATUS_DONE         (1U << 1)   /* Bit 1: Inference complete */
#define CNN_STATUS_ERROR        (1U << 2)   /* Bit 2: Error flag         */

/*============================================================================
 * CNN LAYER_CFG Register Bit Definitions
 *============================================================================*/
#define CNN_LAYER_CONV2D        0U          /* Convolution layer          */
#define CNN_LAYER_RELU          1U          /* ReLU activation            */
#define CNN_LAYER_MAXPOOL       2U          /* Max pooling                */
#define CNN_LAYER_FC            3U          /* Fully connected            */
#define CNN_LAYER_SOFTMAX       4U          /* Softmax                    */

/*============================================================================
 * DMA Controller Register Offsets (Base: 0x4001_0000)
 *============================================================================*/
#define DMA_SRC_ADDR_LO         0x00U   /* Source address (low 32 bits)    */
#define DMA_SRC_ADDR_HI         0x04U   /* Source address (high 32 bits)   */
#define DMA_DST_ADDR_LO         0x08U   /* Destination address (low 32)    */
#define DMA_DST_ADDR_HI         0x0CU   /* Destination address (high 32)   */
#define DMA_XFER_LEN            0x10U   /* Transfer length in bytes        */
#define DMA_CTRL                0x14U   /* Control register                */
#define DMA_STATUS              0x18U   /* Status register                 */
#define DMA_XFER_COUNT          0x1CU   /* Bytes transferred so far        */
#define DMA_INTR_CLEAR          0x20U   /* Write 1 to clear interrupt      */

/*============================================================================
 * DMA CTRL Register Bit Definitions
 *============================================================================*/
#define DMA_CTRL_START          (1U << 0)   /* Bit 0: Start transfer     */
#define DMA_CTRL_IRQ_EN         (1U << 1)   /* Bit 1: Enable interrupt   */
#define DMA_CTRL_16BIT          (1U << 2)   /* Bit 2: 16-bit data width  */
#define DMA_CTRL_SRC_INC        (1U << 3)   /* Bit 3: Source increment   */
#define DMA_CTRL_DST_INC        (1U << 4)   /* Bit 4: Dest increment     */

/*============================================================================
 * DMA STATUS Register Bit Definitions
 *============================================================================*/
#define DMA_STATUS_BUSY         (1U << 0)   /* Bit 0: Transfer in progress*/
#define DMA_STATUS_DONE         (1U << 1)   /* Bit 1: Transfer complete  */
#define DMA_STATUS_ERROR        (1U << 2)   /* Bit 2: Error flag         */

/*============================================================================
 * UART0 Register Offsets (Zynq PS UART — 16550 compatible)
 *============================================================================*/
#define UART_DR                 0x00U   /* Data register                   */
#define UART_IER                0x01U   /* Interrupt Enable Register        */
#define UART_IIR                0x02U   /* Interrupt ID Register            */
#define UART_FCR                0x02U   /* FIFO Control Register            */
#define UART_LCR                0x03U   /* Line Control Register            */
#define UART_MCR                0x04U   /* Modem Control Register           */
#define UART_LSR                0x05U   /* Line Status Register             */
#define UART_MS                0x06U   /* Modem Status Register           */
#define UART_SPR                0x07U   /* Scratch Pad Register             */
#define UART_DLL                0x00U   /* Divisor Latch Low (LCR.DLAB=1)  */
#define UART_DLH                0x01U   /* Divisor Latch High (LCR.DLAB=1) */

/* UART LSR bits */
#define UART_LSR_DR             (1U << 0)   /* Data Ready                */
#define UART_LSR_THRE           (1U << 5)   /* TX Holding Register Empty */

/*============================================================================
 * ARM Cortex-A9 Private Timer Registers
 *============================================================================*/
#define PTIMER_LOAD             0x00U   /* Load value register              */
#define PTIMER_COUNTER          0x04U   /* Current counter value            */
#define PTIMER_CTRL             0x08U   /* Control register                 */
#define PTIMER_ISR              0x0CU   /* Interrupt status register        */

/* Private Timer Control bits */
#define PTIMER_CTRL_ENABLE      (1U << 0)   /* Bit 0: Timer enable       */
#define PTIMER_CTRL_AUTO_RL     (1U << 1)   /* Bit 1: Auto-reload        */
#define PTIMER_CTRL_IRQ_EN      (1U << 2)   /* Bit 2: IRQ enable         */

/*============================================================================
 * GIC Distributor Registers
 *============================================================================*/
#define GICD_CTLR               0x000U  /* Distributor Control              */
#define GICD_TYPER              0x004U  /* Interrupt Controller Type        */
#define GICD_ISENABLE(n)        (0x100U + ((n) / 32) * 4) /* Set Enable   */
#define GICD_ICENABLE(n)        (0x180U + ((n) / 32) * 4) /* Clear Enable  */
#define GICD_ISPEND(n)          (0x200U + ((n) / 32) * 4) /* Set Pending   */
#define GICD_ICPEND(n)          (0x280U + ((n) / 32) * 4) /* Clear Pending */
#define GICD_IPRIORITY(n)       (0x400U + (n) * 1)        /* Priority      */
#define GICD_ITARGETSR(n)       (0x800U + (n) * 1)        /* Target        */
#define GICD_ICFGR(n)           (0xC00U + ((n) / 16) * 4) /* Config        */

/* GIC CPU Interface Registers */
#define GICC_CTLR               0x000U  /* CPU Interface Control            */
#define GICC_PMR                0x004U  /* Interrupt Priority Mask          */
#define GICC_IAR                0x00CU  /* Interrupt Acknowledge            */
#define GICC_EOIR               0x010U  /* End of Interrupt                 */

/*============================================================================
 * Zynq GIC SPI Interrupt IDs
 *============================================================================*/
#define IRQ_DMA_PL              46U     /* DMA PL interrupt (SPI 30)        */
#define IRQ_CNN_PL              45U     /* CNN PL interrupt (SPI 29)        */
#define IRQ_UART0               59U     /* UART0 interrupt                  */

/*============================================================================
 * Memory Access Macros
 *============================================================================*/
#define REG_READ(addr)          (*(volatile uint32_t *)(addr))
#define REG_WRITE(addr, val)    (*(volatile uint32_t *)(addr) = (val))

/* Convenience macros for specific peripherals */
#define CNN_REG_READ(offset)    REG_READ(CNN_BASE_ADDR + (offset))
#define CNN_REG_WRITE(offset, val) REG_WRITE(CNN_BASE_ADDR + (offset), (val))
#define DMA_REG_READ(offset)    REG_READ(DMA_BASE_ADDR + (offset))
#define DMA_REG_WRITE(offset, val) REG_WRITE(DMA_BASE_ADDR + (offset), (val))

/*============================================================================
 * Weight and Pixel Data Constants
 *============================================================================*/
#define WEIGHT_BRAM_SIZE        (64U * 1024U)    /* 64KB weight BRAM      */
#define PIXEL_BUF_SIZE          (16U * 1024U)    /* 16KB pixel buffer     */
#define OUTPUT_BUF_SIZE         (4U * 1024U)     /* 4KB output buffer     */

/* Default test image: 32x32 RGB = 3072 pixels = 3072 * 3 = 9216 bytes */
#define TEST_IMG_WIDTH          32U
#define TEST_IMG_HEIGHT         32U
#define TEST_IMG_CHANNELS       3U
#define TEST_IMG_SIZE           (TEST_IMG_WIDTH * TEST_IMG_HEIGHT * TEST_IMG_CHANNELS)

/* DDR locations for test data (pre-loaded by QEMU or debugger) */
#define DDR_WEIGHT_ADDR         0x01000000U   /* Weights stored in DDR    */
#define DDR_PIXEL_ADDR          0x01010000U   /* Pixel data stored in DDR */

/*============================================================================
 * Inline Helper Functions
 *============================================================================*/

/**
 * uart_putc — Send a single character over UART0
 * @c: Character to send
 */
static inline void uart_putc(char c)
{
    /* Wait until TX holding register is empty */
    while (!(REG_READ(UART0_BASE + UART_LSR) & UART_LSR_THRE))
        ;
    REG_WRITE(UART0_BASE + UART_DR, (uint32_t)c);
}

/**
 * uart_puts — Send a null-terminated string over UART0
 * @s: String to send
 */
static inline void uart_puts(const char *s)
{
    while (*s) {
        if (*s == '\n')
            uart_putc('\r');
        uart_putc(*s++);
    }
}

/**
 * uart_put_hex — Send a 32-bit value as hexadecimal string
 * @val: Value to display
 */
static inline void uart_put_hex(uint32_t val)
{
    const char hex_chars[] = "0123456789ABCDEF";
    int i;

    uart_puts("0x");
    for (i = 28; i >= 0; i -= 4) {
        uart_putc(hex_chars[(val >> i) & 0xF]);
    }
}

/**
 * uart_put_dec — Send a 32-bit unsigned value as decimal string
 * @val: Value to display
 */
static inline void uart_put_dec(uint32_t val)
{
    char buf[12];
    int i = 0;

    if (val == 0) {
        uart_putc('0');
        return;
    }

    while (val > 0) {
        buf[i++] = '0' + (val % 10);
        val /= 10;
    }

    while (--i >= 0) {
        uart_putc(buf[i]);
    }
}

/**
 * dma_configure — Set up a DMA transfer
 * @src: Source address in DDR
 * @dst: Destination address (Weight BRAM, Pixel Buffer, or DDR)
 * @len: Transfer length in bytes
 * @flags: DMA_CTRL flags (16-bit mode, incrementing, IRQ enable)
 *
 * This configures the DMA controller registers but does NOT start
 * the transfer. Call dma_start() after configuration.
 */
static inline void dma_configure(uint32_t src, uint32_t dst,
                                  uint32_t len, uint32_t flags)
{
    DMA_REG_WRITE(DMA_SRC_ADDR_LO, src);
    DMA_REG_WRITE(DMA_SRC_ADDR_HI, 0U);    /* High 32 bits = 0 for 32-bit addr */
    DMA_REG_WRITE(DMA_DST_ADDR_LO, dst);
    DMA_REG_WRITE(DMA_DST_ADDR_HI, 0U);
    DMA_REG_WRITE(DMA_XFER_LEN, len);
    DMA_REG_WRITE(DMA_CTRL, flags);
}

/**
 * dma_start — Start a previously configured DMA transfer
 */
static inline void dma_start(void)
{
    uint32_t ctrl = DMA_REG_READ(DMA_CTRL);
    DMA_REG_WRITE(DMA_CTRL, ctrl | DMA_CTRL_START);
}

/**
 * dma_is_busy — Check if DMA transfer is in progress
 * @return: 1 if busy, 0 if idle
 */
static inline int dma_is_busy(void)
{
    return (DMA_REG_READ(DMA_STATUS) & DMA_STATUS_BUSY) ? 1 : 0;
}

/**
 * dma_is_done — Check if DMA transfer has completed
 * @return: 1 if done, 0 if not done
 */
static inline int dma_is_done(void)
{
    return (DMA_REG_READ(DMA_STATUS) & DMA_STATUS_DONE) ? 1 : 0;
}

/**
 * dma_has_error — Check if DMA transfer encountered an error
 * @return: 1 if error, 0 if no error
 */
static inline int dma_has_error(void)
{
    return (DMA_REG_READ(DMA_STATUS) & DMA_STATUS_ERROR) ? 1 : 0;
}

/**
 * dma_get_xfer_count — Get the number of bytes transferred so far
 * @return: Byte count
 */
static inline uint32_t dma_get_xfer_count(void)
{
    return DMA_REG_READ(DMA_XFER_COUNT);
}

/**
 * dma_clear_interrupt — Clear the DMA completion interrupt
 */
static inline void dma_clear_interrupt(void)
{
    DMA_REG_WRITE(DMA_INTR_CLEAR, 1U);
}

/**
 * dma_wait_completion — Spin-wait for DMA transfer to complete
 * @timeout_ms: Timeout in milliseconds (0 = no timeout)
 * @return: 0 on success, -1 on error, -2 on timeout
 */
static inline int dma_wait_completion(uint32_t timeout_ms)
{
    volatile uint32_t countdown;

    while (1) {
        if (dma_is_done())
            return dma_has_error() ? -1 : 0;
        if (!dma_is_busy())
            return dma_has_error() ? -1 : 0;

        /* Simple timeout: rough loop count for ~1ms at ~667MHz */
        if (timeout_ms > 0) {
            countdown = 667000U;
            while (countdown--) {
                __asm__ volatile("nop");
            }
            timeout_ms--;
            if (timeout_ms == 0)
                return -2;
        }
    }
}

/**
 * dma_transfer_blocking — Perform a complete DMA transfer (blocking)
 * @src: Source address
 * @dst: Destination address
 * @len: Transfer length in bytes
 * @flags: DMA_CTRL flags
 * @return: 0 on success, negative on error/timeout
 */
static inline int dma_transfer_blocking(uint32_t src, uint32_t dst,
                                          uint32_t len, uint32_t flags)
{
    dma_configure(src, dst, len, flags | DMA_CTRL_SRC_INC | DMA_CTRL_DST_INC);
    dma_start();
    return dma_wait_completion(5000U); /* 5 second timeout */
}

/**
 * cnn_reset — Reset the CNN accelerator
 */
static inline void cnn_reset(void)
{
    CNN_REG_WRITE(CNN_CTRL, CNN_CTRL_RESET);
    CNN_REG_WRITE(CNN_CTRL, 0U);
}

/**
 * cnn_start_inference — Start CNN inference
 */
static inline void cnn_start_inference(void)
{
    CNN_REG_WRITE(CNN_CTRL, CNN_CTRL_START);
}

/**
 * cnn_is_busy — Check if CNN accelerator is processing
 * @return: 1 if busy, 0 if idle
 */
static inline int cnn_is_busy(void)
{
    return (CNN_REG_READ(CNN_STATUS) & CNN_STATUS_BUSY) ? 1 : 0;
}

/**
 * cnn_is_done — Check if CNN inference is complete
 * @return: 1 if done, 0 if not done
 */
static inline int cnn_is_done(void)
{
    return (CNN_REG_READ(CNN_STATUS) & CNN_STATUS_DONE) ? 1 : 0;
}

/**
 * cnn_get_result — Read the classification result
 * @return: Class index
 */
static inline uint32_t cnn_get_result(void)
{
    return CNN_REG_READ(CNN_RESULT);
}

/**
 * cnn_get_confidence — Read the classification confidence
 * @return: Confidence value (Q8 fixed-point)
 */
static inline uint32_t cnn_get_confidence(void)
{
    return CNN_REG_READ(CNN_RESULT_CONF);
}

/**
 * cnn_configure — Configure CNN accelerator for inference
 * @width: Input image width
 * @height: Input image height
 * @channels: Input image channels
 * @kernel: Convolution kernel size
 * @filters: Number of convolution filters
 * @stride_val: Convolution stride
 * @pool: Pooling window size
 */
static inline void cnn_configure(uint32_t width, uint32_t height,
                                  uint32_t channels, uint32_t kernel,
                                  uint32_t filters, uint32_t stride_val,
                                  uint32_t pool)
{
    CNN_REG_WRITE(CNN_IMG_WIDTH, width);
    CNN_REG_WRITE(CNN_IMG_HEIGHT, height);
    CNN_REG_WRITE(CNN_IMG_CH, channels);
    CNN_REG_WRITE(CNN_KERNEL_SIZE, kernel);
    CNN_REG_WRITE(CNN_NUM_FILTERS, filters);
    CNN_REG_WRITE(CNN_STRIDE, stride_val);
    CNN_REG_WRITE(CNN_POOL_SIZE, pool);
}

/**
 * timer_start — Start the ARM private timer
 * @load_value: Countdown value (CPU freq / 2 is the timer clock)
 */
static inline void timer_start(uint32_t load_value)
{
    REG_WRITE(PRIVATE_TIMER_BASE + PTIMER_ISR, 1U);   /* Clear ISR */
    REG_WRITE(PRIVATE_TIMER_BASE + PTIMER_LOAD, load_value);
    REG_WRITE(PRIVATE_TIMER_BASE + PTIMER_CTRL,
              PTIMER_CTRL_ENABLE | PTIMER_CTRL_IRQ_EN);
}

/**
 * timer_stop — Stop the ARM private timer
 */
static inline void timer_stop(void)
{
    REG_WRITE(PRIVATE_TIMER_BASE + PTIMER_CTRL, 0U);
}

/**
 * timer_get_count — Read the current timer counter value
 * @return: Current countdown value
 */
static inline uint32_t timer_get_count(void)
{
    return REG_READ(PRIVATE_TIMER_BASE + PTIMER_COUNTER);
}

/**
 * timer_get_elapsed — Get elapsed ticks since timer was loaded
 * @load_value: The value originally loaded into the timer
 * @return: Number of elapsed ticks
 */
static inline uint32_t timer_get_elapsed(uint32_t load_value)
{
    return load_value - REG_READ(PRIVATE_TIMER_BASE + PTIMER_COUNTER);
}

/**
 * gic_init — Initialize the GIC (Generic Interrupt Controller)
 */
static inline void gic_init(void)
{
    /* Disable distributor */
    REG_WRITE(GIC_DIST_BASE + GICD_CTLR, 0U);

    /* Enable CPU interface */
    REG_WRITE(GIC_CPU_BASE + GICC_CTLR, 1U);

    /* Set priority mask to lowest (allow all priorities) */
    REG_WRITE(GIC_CPU_BASE + GICC_PMR, 0xFFU);

    /* Enable distributor */
    REG_WRITE(GIC_DIST_BASE + GICD_CTLR, 1U);
}

/**
 * gic_enable_irq — Enable a specific interrupt in the GIC
 * @irq_num: Interrupt ID (SPI number)
 */
static inline void gic_enable_irq(uint32_t irq_num)
{
    /* Set target to CPU0 */
    REG_WRITE(GIC_DIST_BASE + GICD_ITARGETSR(irq_num), 0x01U);

    /* Set priority */
    REG_WRITE(GIC_DIST_BASE + GICD_IPRIORITY(irq_num), 0xA0U);

    /* Set as level-sensitive (for DMA/CNN) */
    uint32_t cfg_offset = GICD_ICFGR(irq_num);
    uint32_t cfg_shift = (irq_num % 16) * 2;
    uint32_t cfg_val = REG_READ(GIC_DIST_BASE + cfg_offset);
    cfg_val &= ~(3U << cfg_shift);     /* Clear config bits */
    cfg_val |= (1U << cfg_shift);       /* Set to level-sensitive */
    REG_WRITE(GIC_DIST_BASE + cfg_offset, cfg_val);

    /* Enable the interrupt */
    REG_WRITE(GIC_DIST_BASE + GICD_ISENABLE(irq_num),
              1U << (irq_num % 32));
}

/**
 * gic_disable_irq — Disable a specific interrupt in the GIC
 * @irq_num: Interrupt ID
 */
static inline void gic_disable_irq(uint32_t irq_num)
{
    REG_WRITE(GIC_DIST_BASE + GICD_ICENABLE(irq_num),
              1U << (irq_num % 32));
}

/**
 * gic_acknowledge_irq — Acknowledge an interrupt
 * @return: Interrupt ID that was acknowledged
 */
static inline uint32_t gic_acknowledge_irq(void)
{
    return REG_READ(GIC_CPU_BASE + GICC_IAR);
}

/**
 * gic_end_of_interrupt — Signal end of interrupt handling
 * @irq_num: Interrupt ID to end
 */
static inline void gic_end_of_interrupt(uint32_t irq_num)
{
    REG_WRITE(GIC_CPU_BASE + GICC_EOIR, irq_num);
}

#ifdef __cplusplus
}
#endif

#endif /* DMA_DRIVER_H */
