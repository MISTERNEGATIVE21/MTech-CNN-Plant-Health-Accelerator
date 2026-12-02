# QEMU ARM v7 Simulation Environment for CNN Accelerator

## Overview

This directory contains a complete QEMU-based simulation environment for the CNN accelerator
project targeting the **Digilent Zybo Z10** board (Xilinx Zynq-7010, ARM Cortex-A9 dual-core).

The simulation uses QEMU's `xilinx-zynq-a9` machine type to emulate the ARM Cortex-A9
Processing System (PS) and verifies the CNN accelerator's DMA-based data transfer, weight
loading, pixel input, and inference pipeline — all without physical hardware.

## Architecture

```
+---------------------------------------------------------------+
|                    QEMU xilinx-zynq-a9                        |
|                                                               |
|  +---------------------------+  +---------------------------+ |
|  |    ARM Cortex-A9 (CPU0)   |  |    ARM Cortex-A9 (CPU1)   | |
|  +------------+--------------+  +---------------------------+ |
|               |                                               |
|  +------------v----------------------------------------------+ |
|  |                  AXI Interconnect                         | |
|  +------+-------------------+-------------------+------------+ |
|         |                   |                   |              |
|  +------v------+   +-------v-------+   +-------v-------+     |
|  |  DDR3 Ctrl  |   |  CNN Accel    |   |  DMA Ctrl     |     |
|  |  0x00100000 |   |  0x4000_0000  |   |  0x4001_0000  |     |
|  +-------------+   +-------+-------+   +-------+-------+     |
|                             |                   |              |
|                    +--------v-------------------v--------+    |
|                    |          CNN Processing Core        |    |
|                    |  (Conv -> Pool -> FC -> Softmax)    |    |
|                    +-------------------------------------+    |
|                                                               |
|  +-------------------------------------------------------+   |
|  |              UART (0xE000_1000) - Console Output      |   |
|  +-------------------------------------------------------+   |
+---------------------------------------------------------------+
```

## Memory Map

| Address Range          | Size    | Description                       |
|------------------------|---------|-----------------------------------|
| `0x0010_0000`          | -       | QEMU RAM base (kernel load addr)  |
| `0x0000_0000`          | -       | Zynq PS DDR base                  |
| `0xE000_1000`          | 4 KB    | UART0 registers                   |
| `0xE000_2000`          | 4 KB    | UART1 registers                   |
| `0xF8F0_0000`          | -       | SCU (Snoop Control Unit)          |
| `0xF800_0000`          | -       | System Level Control Registers    |
| `0x4000_0000`          | 4 KB    | CNN Accelerator registers         |
| `0x4001_0000`          | 4 KB    | DMA Controller registers          |
| `0x4002_0000`          | 64 KB   | CNN Weight BRAM (simulated)       |
| `0x4003_0000`          | 16 KB   | CNN Pixel Input Buffer            |
| `0x4004_0000`          | 4 KB    | CNN Output Buffer                 |

## CNN Accelerator Register Map (Base: 0x4000_0000)

| Offset | Register      | Description                            |
|--------|---------------|----------------------------------------|
| 0x00   | CTRL          | Control register (bit0=start, bit1=reset) |
| 0x04   | STATUS        | Status register (bit0=busy, bit1=done, bit2=error) |
| 0x08   | LAYER_CFG     | Layer configuration (conv/pool/fc)     |
| 0x0C   | IMG_WIDTH     | Input image width                      |
| 0x10   | IMG_HEIGHT    | Input image height                     |
| 0x14   | IMG_CH        | Input image channels                   |
| 0x18   | KERNEL_SIZE   | Convolution kernel size                |
| 0x1C   | NUM_FILTERS   | Number of convolution filters          |
| 0x20   | STRIDE        | Convolution stride                     |
| 0x24   | POOL_SIZE     | Pooling window size                    |
| 0x28   | RESULT        | Classification result (class index)    |
| 0x2C   | RESULT_CONF   | Classification confidence              |
| 0x30   | INTR_MASK     | Interrupt mask                         |
| 0x34   | INTR_STATUS   | Interrupt status                       |

## DMA Controller Register Map (Base: 0x4001_0000)

| Offset | Register      | Description                            |
|--------|---------------|----------------------------------------|
| 0x00   | SRC_ADDR_LO   | Source address (low 32 bits)           |
| 0x04   | SRC_ADDR_HI   | Source address (high 32 bits)          |
| 0x08   | DST_ADDR_LO   | Destination address (low 32 bits)      |
| 0x0C   | DST_ADDR_HI   | Destination address (high 32 bits)     |
| 0x10   | XFER_LEN      | Transfer length in bytes               |
| 0x14   | CTRL          | Control (bit0=start, bit1=irq_en, bit2=16bit_mode) |
| 0x18   | STATUS        | Status (bit0=busy, bit1=done, bit2=error) |
| 0x1C   | XFER_COUNT    | Bytes transferred so far               |
| 0x20   | INTR_CLEAR    | Write 1 to clear interrupt             |

## Files

| File                | Description                                            |
|---------------------|--------------------------------------------------------|
| `cnn_accel_dma.v`   | DMA controller Verilog module                          |
| `cnn_accel_with_dma.v` | Top-level wrapper connecting CNN core + DMA         |
| `qemu_startup.s`    | ARM assembly startup code                              |
| `cnn_test.c`        | C test program for CNN inference                       |
| `dma_driver.h`      | C header with register definitions and helpers         |
| `linker.ld`         | Linker script for ARM Cortex-A9 bare-metal             |
| `Makefile`          | Build system with cross-compilation                    |
| `run_qemu.sh`       | Shell script to build and run QEMU simulation          |
| `weight_preload.py` | Python script for weight data conversion               |

## Prerequisites

### Required Tools

1. **QEMU** — ARM system emulator
   ```bash
   # Ubuntu/Debian
   sudo apt-get install qemu-system-arm

   # macOS
   brew install qemu
   ```

2. **ARM Cross-Compiler** — `arm-none-eabi-gcc` toolchain
   ```bash
   # Ubuntu/Debian
   sudo apt-get install gcc-arm-none-eabi

   # macOS (via ARM embed toolchain)
   brew install --cask gcc-arm-embedded
   ```

3. **Python 3** — For weight preload script
   ```bash
   # Usually pre-installed. Check:
   python3 --version
   ```

4. **Icarus Verilog** (optional) — For Verilog simulation
   ```bash
   sudo apt-get install iverilog
   ```

## Quick Start

```bash
# 1. Make the run script executable
chmod +x run_qemu.sh

# 2. Build and run the simulation
./run_qemu.sh

# 3. Or manually:
make clean && make
make run

# 4. Debug with GDB
make debug
# In another terminal:
arm-none-eabi-gdb cnn_test.elf
(gdb) target remote :1234
```

## Build Targets

| Target     | Description                                  |
|------------|----------------------------------------------|
| `all`      | Build ELF and binary images (default)        |
| `clean`    | Remove build artifacts                       |
| `run`      | Run QEMU simulation                          |
| `debug`    | Run QEMU with GDB server on port 1234        |
| `verilog`  | Compile Verilog with Icarus Verilog          |
| `weights`  | Run weight preload Python script             |

## Simulation Flow

1. **System Reset**: ARM CPU starts execution at `0x0010_0000`
2. **Startup Code**: `qemu_startup.s` initializes stack, MMU, and branches to `main()`
3. **Weight Loading**:
   - Configure DMA source = DDR weight location
   - Configure DMA destination = CNN weight BRAM
   - Start DMA transfer
   - Wait for DMA completion interrupt
4. **Pixel Transfer**:
   - Configure DMA source = DDR pixel buffer
   - Configure DMA destination = CNN input buffer
   - Start DMA transfer
   - Wait for DMA completion
5. **Inference**:
   - Configure CNN accelerator (image size, layers, etc.)
   - Write start bit to CNN CTRL register
   - Poll CNN STATUS register for completion
6. **Result Read**:
   - Read classification result from CNN RESULT register
   - Read confidence from RESULT_CONF register
   - Print via UART
7. **Shutdown**: Semihosting exit or infinite loop

## DMA Transfer Protocol

```
  ARM CPU                        DMA Controller               DDR / BRAM
    |                                |                           |
    | 1. Write SRC_ADDR              |                           |
    |------------------------------>|                           |
    | 2. Write DST_ADDR              |                           |
    |------------------------------>|                           |
    | 3. Write XFER_LEN              |                           |
    |------------------------------>|                           |
    | 4. Write CTRL (start=1)        |                           |
    |------------------------------>|                           |
    |                                | 5. Read burst from SRC    |
    |                                |-------------------------->|
    |                                | 6. Data return            |
    |                                |<--------------------------|
    |                                | 7. Write burst to DST     |
    |                                |-------------------------->|
    |                                |    ... repeat ...         |
    |                                |                           |
    |                                | 8. Set STATUS=done        |
    |                                | 9. Generate IRQ           |
    |<-------------------------------|                           |
    | 10. Clear interrupt            |                           |
    |------------------------------>|                           |
```

## Notes

- This is a **simulation environment**; the Verilog modules are for reference and
  Icarus Verilog simulation only. QEMU does not execute Verilog.
- The DMA operations in `cnn_test.c` are simulated via memory-mapped register
  reads/writes. QEMU's `xilinx-zynq-a9` machine provides the base peripherals
  (UART, timers, interrupts).
- For real hardware deployment on the Zybo Z10, the Verilog RTL would be
  synthesized through Vivado and the software would run on the bare-metal ARM PS.
- The QEMU simulation validates the **software driver logic** and **register
  interaction protocol** — not the actual CNN computation (which requires the
  programmed FPGA fabric).

## License

This project is part of the CNN Accelerator project for the Zybo Z10 board.
