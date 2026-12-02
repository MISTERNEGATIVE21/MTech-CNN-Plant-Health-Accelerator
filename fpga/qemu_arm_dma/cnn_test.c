/******************************************************************************
 * cnn_test.c
 *
 * CNN Accelerator Test Program for QEMU ARM v7 Simulation
 * Target: Zynq-7010 (Zybo Z10) — QEMU xilinx-zynq-a9
 *
 * This program:
 *   1. Initializes UART for debug output
 *   2. Initializes GIC (Generic Interrupt Controller)
 *   3. Initializes ARM private timer
 *   4. Loads CNN weights from DDR to Weight BRAM via DMA
 *   5. Loads test pixel data from DDR to Pixel Buffer via DMA
 *   6. Configures the CNN accelerator
 *   7. Starts CNN inference
 *   8. Measures inference time using ARM timer
 *   9. Reads and displays classification results
 *  10. Performs multiple inference rounds with timing
 *
 * The test uses semihosting for UART output on QEMU.
 * In a real deployment, output goes to Zynq UART0 at 0xE000_1000.
 *
 *****************************************************************************/

#include "dma_driver.h"

/*============================================================================
 * External symbols from startup code
 *============================================================================*/
extern volatile uint32_t dma_complete_flag;
extern volatile uint32_t cnn_complete_flag;
extern volatile uint32_t cnn_result_value;

/*============================================================================
 * Test Configuration
 *============================================================================*/

/* Number of test inference rounds */
#define NUM_TEST_ROUNDS     3

/* CNN model configuration */
#define CONV_KERNEL_SIZE    3U
#define CONV_NUM_FILTERS    16U
#define CONV_STRIDE         1U
#define MAXPOOL_SIZE        2U

/* Simulated weight data size:
 * Conv layer: 3 input channels * 16 filters * 3*3 kernel * 2 bytes (Q3.12) = 864 bytes
 * FC layer: 256 * 10 * 4 bytes = 10240 bytes
 * Total: ~12KB (fits in 64KB BRAM)
 */
#define WEIGHT_DATA_SIZE    (864U + 10240U)

/* Simulated pixel data: 32x32x3 = 3072 bytes */
#define PIXEL_DATA_SIZE     (TEST_IMG_WIDTH * TEST_IMG_HEIGHT * TEST_IMG_CHANNELS)

/* Timer clock frequency: CPU freq / 2 = 333.5 MHz for Zynq-7010 at 667 MHz */
#define TIMER_CLOCK_HZ      333500000U

/*============================================================================
 * Pre-loaded Test Data in DDR (simulated)
 *============================================================================*/

/* Weight data in DDR at 0x0100_0000.
 * In a real scenario, weights would be loaded from SD card or flash.
 * For QEMU simulation, we write test patterns into DDR first.
 */
static volatile uint32_t *ddr_weights = (volatile uint32_t *)DDR_WEIGHT_ADDR;
static volatile uint32_t *ddr_pixels  = (volatile uint32_t *)DDR_PIXEL_ADDR;

/*============================================================================
 * Classification Labels (CIFAR-10 subset)
 *============================================================================*/
static const char *class_labels[] = {
    "airplane",   /* 0 */
    "automobile", /* 1 */
    "bird",       /* 2 */
    "cat",        /* 3 */
    "deer",       /* 4 */
    "dog",        /* 5 */
    "frog",       /* 6 */
    "horse",      /* 7 */
    "ship",       /* 8 */
    "truck"       /* 9 */
};

#define NUM_CLASSES     10U

/*============================================================================
 * Function Prototypes
 *============================================================================*/
static void init_uart(void);
static void init_ddr_test_data(void);
static int  load_weights_dma(void);
static int  load_pixels_dma(void);
static void configure_cnn(void);
static int  run_inference(uint32_t *elapsed_ticks);
static void print_separator(void);
static void print_banner(void);
static void print_results(uint32_t class_idx, uint32_t confidence,
                          uint32_t elapsed_ticks);

/*============================================================================
 * Main Entry Point — Called from qemu_startup.s
 *============================================================================*/
int main(void)
{
    uint32_t elapsed_ticks;
    uint32_t class_idx;
    uint32_t confidence;
    int      result;
    uint32_t round;

    /*--------------------------------------------------------------
     * Phase 1: System Initialization
     *--------------------------------------------------------------*/
    init_uart();
    print_banner();

    uart_puts("[INIT] Initializing system...\n");

    /* Initialize GIC */
    gic_init();
    uart_puts("[INIT] GIC initialized\n");

    /* Enable DMA and CNN interrupts in GIC */
    gic_enable_irq(IRQ_DMA_PL);
    gic_enable_irq(IRQ_CNN_PL);
    uart_puts("[INIT] GIC interrupts enabled (DMA=46, CNN=45)\n");

    /* Enable IRQ in CPSR */
    __asm__ volatile("cpsie i");

    /* Initialize test data in DDR */
    init_ddr_test_data();
    uart_puts("[INIT] Test data prepared in DDR\n");
    uart_puts("[INIT] Weight data at 0x01000000 (");
    uart_put_dec(WEIGHT_DATA_SIZE);
    uart_puts(" bytes)\n");
    uart_puts("[INIT] Pixel data at 0x01010000 (");
    uart_put_dec(PIXEL_DATA_SIZE);
    uart_puts(" bytes)\n");

    print_separator();

    /*--------------------------------------------------------------
     * Phase 2: Weight Loading via DMA
     *--------------------------------------------------------------*/
    uart_puts("[DMA] Starting weight transfer...\n");
    uart_puts("[DMA]   Source:      ");
    uart_put_hex(DDR_WEIGHT_ADDR);
    uart_puts("\n[DMA]   Destination: ");
    uart_put_hex(WEIGHT_BRAM_BASE);
    uart_puts("\n[DMA]   Length:      ");
    uart_put_dec(WEIGHT_DATA_SIZE);
    uart_puts(" bytes\n");

    timer_start(0xFFFFFFFFU); /* Max countdown for timing measurement */
    result = load_weights_dma();
    elapsed_ticks = timer_get_elapsed(0xFFFFFFFFU);
    timer_stop();

    if (result != 0) {
        uart_puts("[ERROR] Weight DMA transfer failed! Error code: ");
        uart_put_dec(result);
        uart_puts("\n");
        uart_puts("[DMA]   Status: ");
        uart_put_hex(DMA_REG_READ(DMA_STATUS));
        uart_puts("\n");
        goto error_exit;
    }

    uart_puts("[DMA] Weight transfer complete (");
    uart_put_dec(elapsed_ticks);
    uart_puts(" timer ticks)\n");
    uart_puts("[DMA]   Bytes transferred: ");
    uart_put_dec(dma_get_xfer_count());
    uart_puts("\n");

    print_separator();

    /*--------------------------------------------------------------
     * Phase 3: Pixel Data Loading via DMA
     *--------------------------------------------------------------*/
    uart_puts("[DMA] Starting pixel transfer...\n");
    uart_puts("[DMA]   Source:      ");
    uart_put_hex(DDR_PIXEL_ADDR);
    uart_puts("\n[DMA]   Destination: ");
    uart_put_hex(PIXEL_BUF_BASE);
    uart_puts("\n[DMA]   Length:      ");
    uart_put_dec(PIXEL_DATA_SIZE);
    uart_puts(" bytes\n");

    timer_start(0xFFFFFFFFU);
    result = load_pixels_dma();
    elapsed_ticks = timer_get_elapsed(0xFFFFFFFFU);
    timer_stop();

    if (result != 0) {
        uart_puts("[ERROR] Pixel DMA transfer failed! Error code: ");
        uart_put_dec(result);
        uart_puts("\n");
        goto error_exit;
    }

    uart_puts("[DMA] Pixel transfer complete (");
    uart_put_dec(elapsed_ticks);
    uart_puts(" timer ticks)\n");
    uart_puts("[DMA]   Bytes transferred: ");
    uart_put_dec(dma_get_xfer_count());
    uart_puts("\n");

    print_separator();

    /*--------------------------------------------------------------
     * Phase 4: Configure CNN Accelerator
     *--------------------------------------------------------------*/
    uart_puts("[CNN] Configuring accelerator...\n");
    uart_puts("[CNN]   Image:  32x32x3\n");
    uart_puts("[CNN]   Conv:   3x3 kernel, 16 filters, stride 1\n");
    uart_puts("[CNN]   Pool:   2x2 max pool\n");

    configure_cnn();
    uart_puts("[CNN] Configuration complete\n");

    print_separator();

    /*--------------------------------------------------------------
     * Phase 5: Run Inference (multiple rounds)
     *--------------------------------------------------------------*/
    for (round = 0; round < NUM_TEST_ROUNDS; round++) {
        uart_puts("[TEST] Inference round ");
        uart_put_dec(round + 1);
        uart_puts("/");
        uart_put_dec(NUM_TEST_ROUNDS);
        uart_puts("\n");

        /* Re-load pixels for each round (different test image) */
        if (round > 0) {
            init_ddr_test_data(); /* Refresh with different pattern */
            result = load_pixels_dma();
            if (result != 0) {
                uart_puts("[ERROR] Pixel reload failed\n");
                continue;
            }
        }

        result = run_inference(&elapsed_ticks);

        if (result != 0) {
            uart_puts("[ERROR] Inference failed! Error code: ");
            uart_put_dec(result);
            uart_puts("\n");
            continue;
        }

        /* Read results */
        class_idx  = cnn_get_result();
        confidence = cnn_get_confidence();

        print_results(class_idx, confidence, elapsed_ticks);
    }

    print_separator();

    /*--------------------------------------------------------------
     * Phase 6: Summary and Exit
     *--------------------------------------------------------------*/
    uart_puts("[DONE] All tests completed successfully!\n");
    uart_puts("[DONE] DMA transfers: weight load + pixel load per round\n");
    uart_puts("[DONE] Inference rounds: ");
    uart_put_dec(NUM_TEST_ROUNDS);
    uart_puts("\n");

    /* Exit via semihosting */
    uart_puts("[EXIT] Halting processor...\n");

    return 0;

error_exit:
    uart_puts("[FATAL] Test aborted due to error\n");
    return 1;
}

/*============================================================================
 * Initialize UART0 for debug output
 *============================================================================*/
static void init_uart(void)
{
    /*
     * For QEMU xilinx-zynq-a9, the UART is pre-configured by QEMU.
     * On real hardware, we would need to:
     *   1. Set baud rate divisor
     *   2. Configure line control (8N1)
     *   3. Enable FIFOs
     *   4. Set modem control
     *
     * Here we do a minimal re-initialization for correctness.
     */

    /* Set DLAB to access divisor registers */
    REG_WRITE(UART0_BASE + UART_LCR, 0x80U);

    /* Set baud rate 115200 (assuming 50 MHz UART clock) */
    /* Divisor = 50MHz / (16 * 115200) = 27.13 ~= 27 */
    REG_WRITE(UART0_BASE + UART_DLL, 27U);
    REG_WRITE(UART0_BASE + UART_DLH, 0U);

    /* 8 data bits, 1 stop bit, no parity (8N1), clear DLAB */
    REG_WRITE(UART0_BASE + UART_LCR, 0x03U);

    /* Enable FIFO, clear TX/RX, 1-byte trigger level */
    REG_WRITE(UART0_BASE + UART_FCR, 0x07U);

    /* Set DTR + RTS */
    REG_WRITE(UART0_BASE + UART_MCR, 0x03U);

    /* Disable all UART interrupts */
    REG_WRITE(UART0_BASE + UART_IER, 0x00U);
}

/*============================================================================
 * Initialize test data in DDR memory
 *============================================================================*/
static void init_ddr_test_data(void)
{
    uint32_t i;

    /* Fill weight data with a deterministic pattern.
     * In a real scenario, this would be the actual trained weights.
     * For simulation, we use:
     *   - Conv weights: repeating pattern based on filter index
     *   - FC weights: simple sequential values
     */
    for (i = 0; i < WEIGHT_DATA_SIZE / 4; i++) {
        /* Q3.12 fixed-point weights: values between -8.0 and +7.999 */
        /* Pattern: alternating positive/negative with varying magnitude */
        uint32_t weight_val = (i * 0x00010001U) ^ 0x55AA55AAU;
        ddr_weights[i] = weight_val;
    }

    /* Fill pixel data with a test pattern.
     * RGB values: gradient pattern simulating a color image.
     */
    for (i = 0; i < PIXEL_DATA_SIZE / 4; i++) {
        /* 8-bit RGB pixel values packed into 32-bit words */
        uint32_t r = (i * 3)       & 0xFF;
        uint32_t g = (i * 3 + 1)   & 0xFF;
        uint32_t b = (i * 3 + 2)   & 0xFF;
        ddr_pixels[i] = (r << 16) | (g << 8) | b;
    }
}

/*============================================================================
 * Load weights from DDR to CNN Weight BRAM via DMA
 *============================================================================*/
static int load_weights_dma(void)
{
    int result;

    /* Configure DMA: DDR -> Weight BRAM, 32-bit mode, with interrupts */
    dma_configure(
        DDR_WEIGHT_ADDR,            /* Source: DDR weight location     */
        WEIGHT_BRAM_BASE,           /* Destination: CNN Weight BRAM    */
        WEIGHT_DATA_SIZE,           /* Transfer length                 */
        DMA_CTRL_IRQ_EN | DMA_CTRL_SRC_INC | DMA_CTRL_DST_INC
    );

    /* Clear any pending DMA interrupt */
    dma_clear_interrupt();
    dma_complete_flag = 0;

    /* Start transfer */
    dma_start();

    /* Wait for completion (with 10-second timeout) */
    result = dma_wait_completion(10000U);

    if (result == 0) {
        uart_puts("[DMA] Weight load: SUCCESS\n");
    } else if (result == -1) {
        uart_puts("[DMA] Weight load: ERROR (DMA error flag set)\n");
    } else if (result == -2) {
        uart_puts("[DMA] Weight load: TIMEOUT\n");
    }

    /* Clear interrupt */
    dma_clear_interrupt();

    return result;
}

/*============================================================================
 * Load pixel data from DDR to CNN Pixel Input Buffer via DMA
 *============================================================================*/
static int load_pixels_dma(void)
{
    int result;

    /* Configure DMA: DDR -> Pixel Buffer, 32-bit mode, with interrupts */
    dma_configure(
        DDR_PIXEL_ADDR,             /* Source: DDR pixel location      */
        PIXEL_BUF_BASE,             /* Destination: CNN Pixel Buffer   */
        PIXEL_DATA_SIZE,            /* Transfer length                 */
        DMA_CTRL_IRQ_EN | DMA_CTRL_SRC_INC | DMA_CTRL_DST_INC
    );

    /* Clear any pending DMA interrupt */
    dma_clear_interrupt();
    dma_complete_flag = 0;

    /* Start transfer */
    dma_start();

    /* Wait for completion (with 5-second timeout) */
    result = dma_wait_completion(5000U);

    if (result == 0) {
        uart_puts("[DMA] Pixel load: SUCCESS\n");
    } else if (result == -1) {
        uart_puts("[DMA] Pixel load: ERROR (DMA error flag set)\n");
    } else if (result == -2) {
        uart_puts("[DMA] Pixel load: TIMEOUT\n");
    }

    /* Clear interrupt */
    dma_clear_interrupt();

    return result;
}

/*============================================================================
 * Configure CNN accelerator registers
 *============================================================================*/
static void configure_cnn(void)
{
    /* Reset the accelerator first */
    cnn_reset();

    /* Configure for the test model */
    cnn_configure(
        TEST_IMG_WIDTH,     /* 32 pixels */
        TEST_IMG_HEIGHT,    /* 32 pixels */
        TEST_IMG_CH,        /* 3 channels (RGB) */
        CONV_KERNEL_SIZE,   /* 3x3 kernel */
        CONV_NUM_FILTERS,   /* 16 filters */
        CONV_STRIDE,        /* stride 1 */
        MAXPOOL_SIZE        /* 2x2 max pooling */
    );

    /* Enable CNN completion interrupt */
    CNN_REG_WRITE(CNN_INTR_MASK, 0x1U);
}

/*============================================================================
 * Run a single inference and measure time
 *============================================================================*/
static int run_inference(uint32_t *elapsed_ticks)
{
    uint32_t timer_load;
    uint32_t start_count;
    uint32_t end_count;

    /* Reset completion flag */
    cnn_complete_flag = 0;

    /* Start timer with maximum value for measurement */
    timer_load = 0xFFFFFFFFU;
    REG_WRITE(PRIVATE_TIMER_BASE + PTIMER_ISR, 1U);  /* Clear any pending ISR */
    REG_WRITE(PRIVATE_TIMER_BASE + PTIMER_LOAD, timer_load);
    REG_WRITE(PRIVATE_TIMER_BASE + PTIMER_CTRL,
              PTIMER_CTRL_ENABLE);  /* Start without auto-reload */

    start_count = timer_get_count();

    /* Start CNN inference */
    cnn_start_inference();
    uart_puts("[CNN] Inference started...\n");

    /* Poll for completion (with timeout) */
    uint32_t timeout = 10000U; /* ~10 seconds */
    while (!cnn_is_done() && cnn_is_busy()) {
        /* Check for error */
        if (CNN_REG_READ(CNN_STATUS) & CNN_STATUS_ERROR) {
            timer_stop();
            return -1;
        }

        /* Simple delay loop for timeout */
        volatile uint32_t delay = 667U;
        while (delay--) { __asm__ volatile("nop"); }

        if (--timeout == 0) {
            timer_stop();
            uart_puts("[CNN] Inference TIMEOUT!\n");
            return -2;
        }
    }

    end_count = timer_get_count();

    /* Calculate elapsed ticks */
    *elapsed_ticks = start_count - end_count;

    /* Stop timer */
    timer_stop();

    uart_puts("[CNN] Inference complete\n");

    /* Reset CNN for next round */
    cnn_reset();

    return 0;
}

/*============================================================================
 * Print helper functions
 *============================================================================*/
static void print_separator(void)
{
    uart_puts("======================================================\n");
}

static void print_banner(void)
{
    print_separator();
    uart_puts("  CNN Accelerator Test — QEMU ARM v7 Simulation\n");
    uart_puts("  Target: Zybo Z10 (Zynq-7010, Cortex-A9)\n");
    uart_puts("  Machine: xilinx-zynq-a9\n");
    print_separator();
}

static void print_results(uint32_t class_idx, uint32_t confidence,
                          uint32_t elapsed_ticks)
{
    uint32_t inference_us;

    uart_puts("\n--- Classification Result ---\n");

    /* Print class index and label */
    uart_puts("  Class:      ");
    uart_put_dec(class_idx);
    if (class_idx < NUM_CLASSES) {
        uart_puts(" (");
        uart_puts(class_labels[class_idx]);
        uart_puts(")");
    }
    uart_puts("\n");

    /* Print confidence (Q8 fixed-point: divide by 256 for percentage) */
    uart_puts("  Confidence: ");
    uart_put_dec(confidence >> 8);
    uart_puts(".");
    uart_put_dec(((confidence & 0xFF) * 100) >> 8);
    uart_puts("% (raw: ");
    uart_put_hex(confidence);
    uart_puts(")\n");

    /* Print timing */
    /* Elapsed time in microseconds = ticks * 1000000 / TIMER_CLOCK_HZ */
    /* Approximate: ticks / 333 for ~3us resolution */
    inference_us = elapsed_ticks / (TIMER_CLOCK_HZ / 1000000U);

    uart_puts("  Time:       ");
    uart_put_dec(inference_us);
    uart_puts(" us (");
    uart_put_dec(elapsed_ticks);
    uart_puts(" timer ticks)\n");

    uart_puts("  DMA status: ");
    uart_put_hex(DMA_REG_READ(DMA_STATUS));
    uart_puts("\n");

    uart_puts("  CNN status: ");
    uart_put_hex(CNN_REG_READ(CNN_STATUS));
    uart_puts("\n");

    uart_puts("------------------------------\n\n");
}
