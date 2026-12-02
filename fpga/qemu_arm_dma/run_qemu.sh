#!/bin/bash
#==============================================================================
# run_qemu.sh
#
# Build and Run QEMU ARM v7 Simulation for CNN Accelerator
# Target: Zynq-7010 (Zybo Z10) — QEMU xilinx-zynq-a9 machine
#
# This script:
#   1. Checks for QEMU and cross-compiler installation
#   2. Builds the project using the Makefile
#   3. Runs QEMU with proper flags
#   4. Captures UART output
#   5. Parses and displays classification results
#
# Usage:
#   ./run_qemu.sh              # Build and run
#   ./run_qemu.sh --debug      # Run with GDB server
#   ./run_qemu.sh --clean      # Clean build artifacts
#   ./run_qemu.sh --check      # Check toolchain only
#   ./run_qemu.sh --help       # Show help
#
#==============================================================================

set -e

#------------------------------------------------------------------------------
# Configuration
#------------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${SCRIPT_DIR}/build"
OUTPUT_LOG="${BUILD_DIR}/uart_output.log"
RESULT_FILE="${BUILD_DIR}/classification_result.txt"

# QEMU configuration
QEMU_BIN="${QEMU:-qemu-system-arm}"
QEMU_MACHINE="xilinx-zynq-a9"
QEMU_CPU="cortex-a9"
QEMU_MEMORY="1024"
QEMU_TIMEOUT=30  # seconds

# Cross-compiler
CROSS_COMPILE="${CROSS_COMPILE:-arm-none-eabi-}"
CC="${CROSS_COMPILE}gcc"

# Colors for terminal output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

#------------------------------------------------------------------------------
# Helper Functions
#------------------------------------------------------------------------------
print_banner() {
    echo -e "${CYAN}======================================================${NC}"
    echo -e "${CYAN}  CNN Accelerator — QEMU ARM v7 Simulation${NC}"
    echo -e "${CYAN}  Target: Zybo Z10 (Zynq-7010, Cortex-A9)${NC}"
    echo -e "${CYAN}======================================================${NC}"
    echo ""
}

print_status() {
    echo -e "${BLUE}[STATUS]${NC} $1"
}

print_ok() {
    echo -e "${GREEN}[  OK  ]${NC} $1"
}

print_warn() {
    echo -e "${YELLOW}[ WARN ]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR ]${NC} $1"
}

print_result() {
    echo -e "${GREEN}[RESULT]${NC} $1"
}

#------------------------------------------------------------------------------
# Tool Check Functions
#------------------------------------------------------------------------------
check_qemu() {
    if command -v "${QEMU_BIN}" &> /dev/null; then
        local version
        version=$("${QEMU_BIN}" --version 2>/dev/null | head -1)
        print_ok "QEMU found: ${version}"
        return 0
    else
        print_error "QEMU not found: ${QEMU_BIN}"
        echo "         Install with: sudo apt-get install qemu-system-arm"
        return 1
    fi
}

check_cross_compiler() {
    if command -v "${CC}" &> /dev/null; then
        local version
        version=$("${CC}" --version 2>/dev/null | head -1)
        print_ok "Cross-compiler found: ${version}"
        return 0
    else
        print_error "Cross-compiler not found: ${CC}"
        echo "         Install with: sudo apt-get install gcc-arm-none-eabi"
        return 1
    fi
}

check_python() {
    if command -v python3 &> /dev/null; then
        local version
        version=$(python3 --version 2>/dev/null)
        print_ok "Python3 found: ${version}"
        return 0
    else
        print_warn "Python3 not found (needed for weight_preload.py)"
        return 0  # Non-critical
    fi
}

check_tools() {
    print_status "Checking required tools..."
    echo ""

    local ret=0
    check_qemu || ret=1
    check_cross_compiler || ret=1
    check_python

    echo ""
    if [ $ret -ne 0 ]; then
        print_error "Required tools are missing. Please install them and try again."
        return 1
    fi

    print_ok "All required tools are available"
    return 0
}

#------------------------------------------------------------------------------
# Build Functions
#------------------------------------------------------------------------------
do_clean() {
    print_status "Cleaning build artifacts..."
    cd "${SCRIPT_DIR}"
    make clean
    print_ok "Clean complete"
}

do_build() {
    print_status "Building project..."
    cd "${SCRIPT_DIR}"

    # Run make
    if make all CROSS_COMPILE="${CROSS_COMPILE}"; then
        print_ok "Build successful"
        return 0
    else
        print_error "Build failed!"
        return 1
    fi
}

#------------------------------------------------------------------------------
# Run Functions
#------------------------------------------------------------------------------
run_qemu() {
    local elf_file="${BUILD_DIR}/cnn_test.elf"

    if [ ! -f "${elf_file}" ]; then
        print_error "ELF file not found: ${elf_file}"
        print_error "Run without --skip-build or build manually with 'make'"
        return 1
    fi

    mkdir -p "${BUILD_DIR}"

    print_status "Starting QEMU simulation..."
    print_status "  Machine: ${QEMU_MACHINE}"
    print_status "  CPU:     ${QEMU_CPU}"
    print_status "  Memory:  ${QEMU_MEMORY}MB"
    print_status "  Kernel:  ${elf_file}"
    print_status "  Timeout: ${QEMU_TIMEOUT}s"
    echo ""
    print_status "UART output (live):"
    echo -e "${CYAN}======================================================${NC}"

    # Run QEMU with timeout
    # -nographic: no graphical output, use serial console
    # -semihosting: enable ARM semihosting for debug output and exit
    # -serial stdio: redirect UART to stdin/stdout
    local qemu_cmd="${QEMU_BIN} \
        -M ${QEMU_MACHINE} \
        -cpu ${QEMU_CPU} \
        -m ${QEMU_MEMORY} \
        -nographic \
        -semihosting \
        -kernel ${elf_file}"

    # Run and capture output
    local exit_code=0

    # Use timeout if available
    if command -v timeout &> /dev/null; then
        timeout "${QEMU_TIMEOUT}s" ${qemu_cmd} 2>&1 | tee "${OUTPUT_LOG}" || exit_code=$?
    else
        # Fallback without timeout
        ${qemu_cmd} 2>&1 | tee "${OUTPUT_LOG}" &

        local qemu_pid=$!

        # Wait for QEMU to finish or timeout
        local count=0
        while kill -0 ${qemu_pid} 2>/dev/null && [ $count -lt ${QEMU_TIMEOUT} ]; do
            sleep 1
            count=$((count + 1))
        done

        if kill -0 ${qemu_pid} 2>/dev/null; then
            print_warn "QEMU timeout reached (${QEMU_TIMEOUT}s), killing process..."
            kill ${qemu_pid} 2>/dev/null
            exit_code=124
        else
            wait ${qemu_pid} || exit_code=$?
        fi
    fi

    echo -e "${CYAN}======================================================${NC}"
    echo ""

    # Check exit status
    if [ ${exit_code} -eq 124 ]; then
        print_warn "QEMU timed out after ${QEMU_TIMEOUT} seconds"
    elif [ ${exit_code} -ne 0 ]; then
        print_warn "QEMU exited with code: ${exit_code}"
    fi

    # Parse and display results
    parse_results

    return 0
}

run_qemu_debug() {
    local elf_file="${BUILD_DIR}/cnn_test.elf"

    if [ ! -f "${elf_file}" ]; then
        print_error "ELF file not found: ${elf_file}"
        return 1
    fi

    print_status "Starting QEMU with GDB server on port 1234..."
    print_status "Connect with: ${CROSS_COMPILE}gdb ${elf_file}"
    print_status "  (gdb) target remote :1234"
    echo ""

    ${QEMU_BIN} \
        -M ${QEMU_MACHINE} \
        -cpu ${QEMU_CPU} \
        -m ${QEMU_MEMORY} \
        -nographic \
        -semihosting \
        -s -S \
        -kernel ${elf_file}
}

#------------------------------------------------------------------------------
# Result Parsing
#------------------------------------------------------------------------------
parse_results() {
    if [ ! -f "${OUTPUT_LOG}" ]; then
        print_warn "No UART output log found"
        return 1
    fi

    print_status "Parsing classification results..."
    echo ""

    # Extract classification results
    local class_line
    class_line=$(grep -E "Class:" "${OUTPUT_LOG}" 2>/dev/null | head -1 || true)

    local confidence_line
    confidence_line=$(grep -E "Confidence:" "${OUTPUT_LOG}" 2>/dev/null | head -1 || true)

    local time_line
    time_line=$(grep -E "Time:" "${OUTPUT_LOG}" 2>/dev/null | head -1 || true)

    # Check for errors
    local errors
    errors=$(grep -E "\[ERROR\]" "${OUTPUT_LOG}" 2>/dev/null || true)

    if [ -n "${errors}" ]; then
        print_error "Errors detected during simulation:"
        echo "${errors}"
        echo ""
    fi

    # Display results
    if [ -n "${class_line}" ]; then
        echo -e "${GREEN}╔══════════════════════════════════════════════╗${NC}"
        echo -e "${GREEN}║         Classification Results               ║${NC}"
        echo -e "${GREEN}╠══════════════════════════════════════════════╣${NC}"
        echo -e "${GREEN}║${NC} ${class_line}"
        echo -e "${GREEN}║${NC} ${confidence_line}"
        echo -e "${GREEN}║${NC} ${time_line}"
        echo -e "${GREEN}╚══════════════════════════════════════════════╝${NC}"
        echo ""

        # Save to result file
        {
            echo "CNN Accelerator Classification Result"
            echo "====================================="
            echo "Timestamp: $(date)"
            echo "${class_line}"
            echo "${confidence_line}"
            echo "${time_line}"
        } > "${RESULT_FILE}"

        print_ok "Results saved to: ${RESULT_FILE}"
    else
        print_warn "No classification results found in UART output"
    fi

    # Check for successful completion
    if grep -q "\[DONE\] All tests completed successfully" "${OUTPUT_LOG}" 2>/dev/null; then
        print_ok "Simulation completed successfully!"
    elif grep -q "\[FATAL\]" "${OUTPUT_LOG}" 2>/dev/null; then
        print_error "Simulation encountered a fatal error"
    else
        print_warn "Simulation status unknown (may still be running or timed out)"
    fi

    echo ""
    print_status "Full UART log: ${OUTPUT_LOG}"
}

#------------------------------------------------------------------------------
# Usage
#------------------------------------------------------------------------------
show_help() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  (no options)   Build and run QEMU simulation"
    echo "  --debug        Run QEMU with GDB server on port 1234"
    echo "  --clean        Clean build artifacts"
    echo "  --check        Check for required tools only"
    echo "  --skip-build   Skip build step, run existing binary"
    echo "  --timeout N    Set QEMU timeout to N seconds (default: ${QEMU_TIMEOUT})"
    echo "  --help         Show this help message"
    echo ""
    echo "Environment Variables:"
    echo "  QEMU           Path to qemu-system-arm (default: qemu-system-arm)"
    echo "  CROSS_COMPILE  Cross-compiler prefix (default: arm-none-eabi-)"
}

#------------------------------------------------------------------------------
# Main
#------------------------------------------------------------------------------
main() {
    local skip_build=false
    local debug_mode=false
    local check_only=false
    local do_clean_flag=false

    # Parse command line arguments
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --debug)
                debug_mode=true
                shift
                ;;
            --clean)
                do_clean_flag=true
                shift
                ;;
            --check)
                check_only=true
                shift
                ;;
            --skip-build)
                skip_build=true
                shift
                ;;
            --timeout)
                QEMU_TIMEOUT="$2"
                shift 2
                ;;
            --help|-h)
                show_help
                exit 0
                ;;
            *)
                print_error "Unknown option: $1"
                show_help
                exit 1
                ;;
        esac
    done

    print_banner

    # Check tools
    if ! check_tools; then
        exit 1
    fi

    # Handle --check
    if ${check_only}; then
        exit 0
    fi

    # Handle --clean
    if ${do_clean_flag}; then
        do_clean
        exit 0
    fi

    # Build (unless skipped)
    if ! ${skip_build}; then
        if ! do_build; then
            exit 1
        fi
    else
        print_status "Skipping build (using existing binary)"
    fi

    # Run
    if ${debug_mode}; then
        run_qemu_debug
    else
        run_qemu
    fi
}

# Run main function with all arguments
main "$@"
