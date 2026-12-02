#==============================================================================
# Makefile
#
# Build System for CNN Accelerator QEMU ARM v7 Simulation
# Target: Zynq-7010 (Zybo Z10) — ARM Cortex-A9
#
# Prerequisites:
#   - arm-none-eabi-gcc (GNU ARM Embedded Toolchain)
#   - qemu-system-arm (QEMU ARM system emulator)
#   - Optional: iverilog (Icarus Verilog for RTL simulation)
#
# Targets:
#   all       — Build ELF and binary images (default)
#   clean     — Remove build artifacts
#   run       — Run QEMU simulation
#   debug     — Run QEMU with GDB server (port 1234)
#   verilog   — Compile Verilog with Icarus Verilog
#   weights   — Run weight preload Python script
#
#==============================================================================

#------------------------------------------------------------------------------
# Toolchain Configuration
#------------------------------------------------------------------------------
CROSS_COMPILE  ?= arm-none-eabi-
CC             = $(CROSS_COMPILE)gcc
AS             = $(CROSS_COMPILE)as
LD             = $(CROSS_COMPILE)ld
OBJCOPY        = $(CROSS_COMPILE)objcopy
OBJDUMP        = $(CROSS_COMPILE)objdump
SIZE           = $(CROSS_COMPILE)size

# Verilog compiler
IVERILOG       ?= iverilog

# Python 3
PYTHON3        ?= python3

# QEMU
QEMU           ?= qemu-system-arm

#------------------------------------------------------------------------------
# Project Configuration
#------------------------------------------------------------------------------
PROJECT        = cnn_test

# Source files
ASM_SRCS       = qemu_startup.s
C_SRCS         = cnn_test.c

# Verilog source files
V_SRCS         = cnn_accel_dma.v cnn_accel_with_dma.v

# Output directory
BUILD_DIR      = build

# Output files
ELF            = $(BUILD_DIR)/$(PROJECT).elf
BIN            = $(BUILD_DIR)/$(PROJECT).bin
DIS            = $(BUILD_DIR)/$(PROJECT).dis
MAP            = $(BUILD_DIR)/$(PROJECT).map
HEX            = $(BUILD_DIR)/$(PROJECT).hex

# Object files
ASM_OBJS       = $(patsubst %.s,$(BUILD_DIR)/%.o,$(ASM_SRCS))
C_OBJS         = $(patsubst %.c,$(BUILD_DIR)/%.o,$(C_SRCS))
OBJS           = $(ASM_OBJS) $(C_OBJS)

# Verilog output
VVP            = $(BUILD_DIR)/cnn_accel_sim.vvp

# Linker script
LINKER_SCRIPT  = linker.ld

#------------------------------------------------------------------------------
# Compiler Flags
#------------------------------------------------------------------------------
# Common flags for both C and assembly
CPU_FLAGS      = -mcpu=cortex-a9 -marm

# C compiler flags
CFLAGS         = $(CPU_FLAGS)               \
                 -mfloat-abi=softfp          \
                 -mfpu=vfpv3-d16             \
                 -g3                         \
                 -O2                         \
                 -Wall                       \
                 -Wextra                     \
                 -Wno-unused-parameter       \
                 -ffreestanding              \
                 -nostdlib                   \
                 -nostartfiles               \
                 -fno-builtin                \
                 -fno-exceptions             \
                 -fno-unwind-tables          \
                 -ffunction-sections         \
                 -fdata-sections             \
                 -I.

# Assembler flags
ASFLAGS        = $(CPU_FLAGS) -g3

# Linker flags
LDFLAGS        = -T $(LINKER_SCRIPT)         \
                 -Map=$(MAP)                 \
                 --gc-sections               \
                 --print-memory-usage        \
                 -nostdlib                   \
                 -lgcc

#------------------------------------------------------------------------------
# QEMU Configuration
#------------------------------------------------------------------------------
QEMU_MACHINE   = xilinx-zynq-a9
QEMU_CPU       = cortex-a9
QEMU_MEM       = 1024
QEMU_FLAGS     = -M $(QEMU_MACHINE)          \
                 -cpu $(QEMU_CPU)             \
                 -m $(QEMU_MEM)               \
                 -nographic                   \
                 -semihosting                 \
                 -kernel $(ELF)

QEMU_DEBUG_FLAGS = $(QEMU_FLAGS) -s -S

#------------------------------------------------------------------------------
# Build Rules
#------------------------------------------------------------------------------

# Default target
.PHONY: all
all: $(ELF) $(BIN) $(DIS) $(HEX)
	@echo ""
	@echo "========================================"
	@echo " Build complete!"
	@echo "========================================"
	@echo " ELF:  $(ELF)"
	@echo " BIN:  $(BIN)"
	@echo " DIS:  $(DIS)"
	@echo " HEX:  $(HEX)"
	@echo " MAP:  $(MAP)"
	@echo "========================================"
	@$(SIZE) $(ELF)

# Create build directory
$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

# Link all object files into ELF
$(ELF): $(OBJS) $(LINKER_SCRIPT) | $(BUILD_DIR)
	@echo "[LD] Linking $(ELF)..."
	$(CC) $(CPU_FLAGS) -g3 $(LDFLAGS) -o $@ $(OBJS)

# Generate binary image from ELF
$(BIN): $(ELF)
	@echo "[OBJCOPY] Generating $(BIN)..."
	$(OBJCOPY) -O binary $< $@

# Generate disassembly listing
$(DIS): $(ELF)
	@echo "[OBJDUMP] Generating $(DIS)..."
	$(OBJDUMP) -D -S $< > $@

# Generate Intel HEX file
$(HEX): $(ELF)
	@echo "[OBJCOPY] Generating $(HEX)..."
	$(OBJCOPY) -O ihex $< $@

# Assemble startup.s -> startup.o
$(BUILD_DIR)/qemu_startup.o: qemu_startup.s | $(BUILD_DIR)
	@echo "[AS] Assembling $<..."
	$(CC) $(ASFLAGS) -c -o $@ $<

# Compile cnn_test.c -> cnn_test.o
$(BUILD_DIR)/cnn_test.o: cnn_test.c dma_driver.h | $(BUILD_DIR)
	@echo "[CC] Compiling $<..."
	$(CC) $(CFLAGS) -c -o $@ $<

#------------------------------------------------------------------------------
# Run Targets
#------------------------------------------------------------------------------

# Run QEMU simulation
.PHONY: run
run: $(ELF)
	@echo "[QEMU] Starting simulation..."
	@echo "[QEMU] Machine: $(QEMU_MACHINE), CPU: $(QEMU_CPU)"
	@echo "[QEMU] Press Ctrl+A, X to exit QEMU"
	@echo "========================================"
	$(QEMU) $(QEMU_FLAGS)

# Run QEMU with GDB debug server
.PHONY: debug
debug: $(ELF)
	@echo "[QEMU] Starting debug session (GDB server on :1234)..."
	@echo "[QEMU] Connect with: arm-none-eabi-gdb $(ELF)"
	@echo "[QEMU]   (gdb) target remote :1234"
	@echo "========================================"
	$(QEMU) $(QEMU_DEBUG_FLAGS)

# Run Verilog simulation
.PHONY: verilog
verilog: $(VVP)
	@echo "[IVERILOG] Running Verilog simulation..."
	cd $(BUILD_DIR) && ./cnn_accel_sim.vvp

$(VVP): $(V_SRCS) | $(BUILD_DIR)
	@echo "[IVERILOG] Compiling Verilog sources..."
	$(IVERILOG) -g2012 -o $@ $(V_SRCS)

# Run weight preload script
.PHONY: weights
weights:
	@echo "[PYTHON] Running weight preload script..."
	$(PYTHON3) weight_preload.py

#------------------------------------------------------------------------------
# Utility Targets
#------------------------------------------------------------------------------

# Clean build artifacts
.PHONY: clean
clean:
	@echo "[CLEAN] Removing build directory..."
	rm -rf $(BUILD_DIR)
	rm -f weight_data.bin weight_data.h qemu_mem_init.bin
	@echo "[CLEAN] Done."

# Show size information
.PHONY: size
size: $(ELF)
	@$(SIZE) $(ELF)

# Show section headers
.PHONY: sections
sections: $(ELF)
	@$(CROSS_COMPILE)readelf -S $(ELF)

# Show symbols
.PHONY: symbols
symbols: $(ELF)
	@$(CROSS_COMPILE)nm -n $(ELF)

# Dump the vector table (first 32 bytes at entry point)
.PHONY: dump_vectors
dump_vectors: $(DIS)
	@echo "Vector Table:"
	@rg -A2 "_vector_table" $(DIS) | head -20

# Check toolchain
.PHONY: check
check:
	@echo "Checking build tools..."
	@which $(CC) > /dev/null 2>&1 && echo "  [OK] $(CC) found" || echo "  [MISSING] $(CC) not found"
	@which $(QEMU) > /dev/null 2>&1 && echo "  [OK] $(QEMU) found" || echo "  [MISSING] $(QEMU) not found"
	@which $(IVERILOG) > /dev/null 2>&1 && echo "  [OK] $(IVERILOG) found" || echo "  [MISSING] $(IVERILOG) not found (optional)"
	@which $(PYTHON3) > /dev/null 2>&1 && echo "  [OK] $(PYTHON3) found" || echo "  [MISSING] $(PYTHON3) not found"
	@echo ""
	@echo "Toolchain version:"
	@$(CC) --version 2>/dev/null | head -1 || echo "  N/A"
	@$(QEMU) --version 2>/dev/null | head -1 || echo "  N/A"

# Help
.PHONY: help
help:
	@echo "CNN Accelerator QEMU ARM Simulation — Build System"
	@echo ""
	@echo "Targets:"
	@echo "  all        Build ELF and binary images (default)"
	@echo "  clean      Remove build artifacts"
	@echo "  run        Run QEMU simulation"
	@echo "  debug      Run QEMU with GDB server (port 1234)"
	@echo "  verilog    Compile and run Verilog simulation"
	@echo "  weights    Run weight preload Python script"
	@echo "  check      Check for required tools"
	@echo "  size       Show ELF size information"
	@echo "  sections   Show ELF section headers"
	@echo "  symbols    Show ELF symbol table"
	@echo "  help       Show this help message"
	@echo ""
	@echo "Variables:"
	@echo "  CROSS_COMPILE  Cross-compiler prefix (default: arm-none-eabi-)"
	@echo "  QEMU           QEMU binary (default: qemu-system-arm)"
	@echo "  IVERILOG       Icarus Verilog (default: iverilog)"
	@echo "  PYTHON3        Python 3 interpreter (default: python3)"

#------------------------------------------------------------------------------
# Dependencies
#------------------------------------------------------------------------------
-include $(OBJS:.o=.d)
