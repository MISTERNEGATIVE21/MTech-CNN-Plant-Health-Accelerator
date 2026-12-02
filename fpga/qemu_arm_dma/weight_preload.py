#!/usr/bin/env python3
"""
weight_preload.py

CNN Accelerator Weight Data Preprocessing Tool
Target: Zybo Z10 (Zynq-7010, ARM Cortex-A9)

This script:
  1. Reads .mem weight files from the CNN accelerator project
  2. Converts weight data to raw binary format for DMA transfer
  3. Generates a C header with weight data embedded as arrays
  4. Creates QEMU-compatible memory initialization file

Weight formats supported:
  - Verilog $readmemh format (.mem): 32-bit hex values, one per line
  - Raw binary format (.bin)
  - Q3.12 fixed-point format (16-bit, signed)
  - Floating-point format (32-bit, IEEE 754)

Usage:
  python3 weight_preload.py [OPTIONS]

Options:
  --input-dir DIR      Directory containing .mem weight files (default: ../rtl)
  --output-dir DIR     Output directory (default: .)
  --format FORMAT      Output format: binary, header, qemu_mem (default: all)
  --quantize           Quantize floating-point weights to Q3.12 fixed-point
  --verbose            Verbose output
  --help               Show help message

Memory Map (for reference):
  0x0100_0000 : DDR location for weight data (DMA source)
  0x4002_0000 : CNN Weight BRAM (DMA destination)
"""

import argparse
import os
import struct
import sys
from pathlib import Path
from typing import List, Tuple, Optional

# ============================================================================
# Constants
# ============================================================================

# CNN model configuration (matches cnn_test.c)
CONV_KERNEL_SIZE = 3
CONV_NUM_FILTERS = 16
CONV_INPUT_CHANNELS = 3
FC_INPUT_SIZE = 256  # After conv + pool on 32x32 image
FC_OUTPUT_SIZE = 10  # Number of classes (CIFAR-10)

# Memory map
DDR_WEIGHT_ADDR = 0x01000000
WEIGHT_BRAM_ADDR = 0x40020000
PIXEL_BUF_ADDR = 0x40030000

# Q3.12 fixed-point format: 1 sign bit, 3 integer bits, 12 fractional bits
Q3_12_SCALE = 1 << 12  # 4096
Q3_12_MAX = 7.999755859375   # (2^3 - 1) + (1 - 2^-12) = 7 + 4095/4096
Q3_12_MIN = -8.0

# Weight file names (expected in input directory)
WEIGHT_FILES = {
    'conv1_weights': {
        'shape': (CONV_NUM_FILTERS, CONV_INPUT_CHANNELS, CONV_KERNEL_SIZE, CONV_KERNEL_SIZE),
        'dtype': 'q3.12',
        'description': 'Conv layer 1 weights: 16 filters, 3 channels, 3x3 kernel',
        'ddr_offset': 0x0000,
    },
    'conv1_bias': {
        'shape': (CONV_NUM_FILTERS,),
        'dtype': 'q3.12',
        'description': 'Conv layer 1 bias: 16 values',
        'ddr_offset': 0x0400,
    },
    'fc_weights': {
        'shape': (FC_OUTPUT_SIZE, FC_INPUT_SIZE),
        'dtype': 'int8',
        'description': 'Fully connected layer weights: 10x256',
        'ddr_offset': 0x0800,
    },
    'fc_bias': {
        'shape': (FC_OUTPUT_SIZE,),
        'dtype': 'q3.12',
        'description': 'Fully connected layer bias: 10 values',
        'ddr_offset': 0x3000,
    },
}


# ============================================================================
# Weight Data Generation
# ============================================================================

def generate_test_weights_conv1() -> List[int]:
    """
    Generate test weights for Conv layer 1.
    Shape: (16, 3, 3, 3) = 432 values
    Format: Q3.12 fixed-point (16-bit signed)
    
    Uses Xavier/Glorot initialization pattern for reproducibility.
    Fan_in = 3 * 3 * 3 = 27, fan_out = 16 * 3 * 3 = 144
    Scale = sqrt(2 / (fan_in + fan_out)) ≈ 0.096
    """
    import math
    fan_in = CONV_INPUT_CHANNELS * CONV_KERNEL_SIZE * CONV_KERNEL_SIZE
    fan_out = CONV_NUM_FILTERS * CONV_KERNEL_SIZE * CONV_KERNEL_SIZE
    scale = math.sqrt(2.0 / (fan_in + fan_out))
    
    weights = []
    seed = 42  # Deterministic pseudo-random
    
    for f in range(CONV_NUM_FILTERS):
        for c in range(CONV_INPUT_CHANNELS):
            for kh in range(CONV_KERNEL_SIZE):
                for kw in range(CONV_KERNEL_SIZE):
                    # Simple LCG random number generator
                    seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
                    # Convert to range [-1, 1]
                    val = (seed / 0x7FFFFFFF) * 2.0 - 1.0
                    # Apply Xavier scaling
                    val *= scale
                    # Quantize to Q3.12
                    q_val = float_to_q3_12(val)
                    weights.append(q_val)
    
    return weights


def generate_test_bias_conv1() -> List[int]:
    """Generate test bias for Conv layer 1. Shape: (16,)"""
    return [0] * CONV_NUM_FILTERS  # Zero-initialized bias


def generate_test_weights_fc() -> List[int]:
    """
    Generate test weights for FC layer.
    Shape: (10, 256) = 2560 values
    Format: Q3.12 fixed-point (16-bit signed)
    """
    import math
    fan_in = FC_INPUT_SIZE
    fan_out = FC_OUTPUT_SIZE
    scale = math.sqrt(2.0 / (fan_in + fan_out))
    
    weights = []
    seed = 137  # Different seed from conv
    
    for o in range(FC_OUTPUT_SIZE):
        for i in range(FC_INPUT_SIZE):
            seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
            val = (seed / 0x7FFFFFFF) * 2.0 - 1.0
            val *= scale
            q_val = float_to_q3_12(val)
            weights.append(q_val)
    
    return weights


def generate_test_bias_fc() -> List[int]:
    """Generate test bias for FC layer. Shape: (10,)"""
    return [0] * FC_OUTPUT_SIZE


def generate_test_pixels() -> List[int]:
    """
    Generate test pixel data for a 32x32 RGB image.
    Format: 8-bit unsigned per channel, packed as RGB triplets.
    Returns a list of 32-bit words (ARGB format, A=0).
    """
    pixels = []
    for y in range(32):
        for x in range(32):
            # Create a gradient test pattern
            r = (x * 8) & 0xFF       # Horizontal gradient (red)
            g = (y * 8) & 0xFF       # Vertical gradient (green)
            b = ((x + y) * 4) & 0xFF # Diagonal pattern (blue)
            
            # Pack as 32-bit word: [0, R, G, B]
            pixel = (r << 16) | (g << 8) | b
            pixels.append(pixel)
    
    return pixels


# ============================================================================
# Format Conversion Functions
# ============================================================================

def float_to_q3_12(value: float) -> int:
    """
    Convert a floating-point value to Q3.12 fixed-point format.
    
    Q3.12 format:
      - 1 sign bit
      - 3 integer bits (range: -8 to +7.999755859375)
      - 12 fractional bits
    
    Args:
        value: Floating-point value to convert
    
    Returns:
        16-bit signed integer in Q3.12 format
    """
    # Clamp to valid range
    value = max(Q3_12_MIN, min(Q3_12_MAX, value))
    
    # Scale and round
    scaled = value * Q3_12_SCALE
    q_val = int(round(scaled))
    
    # Clamp to 16-bit signed range
    q_val = max(-32768, min(32767, q_val))
    
    return q_val


def q3_12_to_float(q_val: int) -> float:
    """
    Convert a Q3.12 fixed-point value to floating-point.
    
    Args:
        q_val: 16-bit signed integer in Q3.12 format
    
    Returns:
        Floating-point value
    """
    # Handle negative values (two's complement)
    if q_val & 0x8000:
        q_val = q_val - 0x10000
    
    return q_val / Q3_12_SCALE


def q3_12_to_bytes(q_val: int) -> bytes:
    """Convert Q3.12 value to 2 bytes (little-endian)."""
    return struct.pack('<h', q_val)


def int32_to_bytes(val: int) -> bytes:
    """Convert 32-bit value to 4 bytes (little-endian)."""
    return struct.pack('<I', val & 0xFFFFFFFF)


# ============================================================================
# .mem File Reading
# ============================================================================

def read_mem_file(filepath: Path) -> List[int]:
    """
    Read a Verilog $readmemh format file.
    
    The file contains 32-bit hexadecimal values, one per line.
    Lines starting with @ are address annotations (ignored).
    Lines starting with // are comments (ignored).
    Empty lines are ignored.
    
    Args:
        filepath: Path to the .mem file
    
    Returns:
        List of 32-bit integer values
    """
    values = []
    
    with open(filepath, 'r') as f:
        for line in f:
            line = line.strip()
            
            # Skip empty lines
            if not line:
                continue
            
            # Skip comments
            if line.startswith('//'):
                continue
            
            # Skip address annotations
            if line.startswith('@'):
                continue
            
            # Parse hex value
            try:
                val = int(line, 16)
                values.append(val)
            except ValueError:
                print(f"Warning: Skipping invalid line in {filepath}: {line}")
    
    return values


def find_mem_files(input_dir: Path) -> dict:
    """
    Search for .mem weight files in the input directory.
    
    Args:
        input_dir: Directory to search
    
    Returns:
        Dictionary mapping weight name to file path
    """
    found = {}
    
    if not input_dir.exists():
        print(f"Warning: Input directory not found: {input_dir}")
        return found
    
    # Search for common weight file patterns
    patterns = [
        'conv1_weights.mem', 'conv1_weight.mem',
        'conv1_bias.mem',
        'fc_weights.mem', 'fc_weight.mem',
        'fc_bias.mem',
        '*.mem',  # Catch-all
    ]
    
    for pattern in patterns:
        for f in input_dir.glob(pattern):
            name = f.stem
            if name not in found:
                found[name] = f
                print(f"  Found: {f}")
    
    return found


# ============================================================================
# Output Generation
# ============================================================================

def generate_binary_output(all_weights: dict, output_dir: Path) -> Path:
    """
    Generate raw binary weight file for DMA transfer.
    
    The binary file can be loaded at DDR_WEIGHT_ADDR (0x0100_0000)
    and DMA-transferred to the CNN Weight BRAM.
    
    Args:
        all_weights: Dictionary of {name: (values, metadata)}
        output_dir: Output directory
    
    Returns:
        Path to the generated binary file
    """
    output_path = output_dir / 'weight_data.bin'
    
    with open(output_path, 'wb') as f:
        # Write header: magic number + version + total size
        magic = 0x434E4E57  # "CNNW"
        version = 1
        f.write(struct.pack('<II', magic, version))
        
        # Write each weight block
        for name, (values, meta) in all_weights.items():
            ddr_offset = meta.get('ddr_offset', 0)
            
            # Write block header: offset + count + data_type
            count = len(values)
            data_type = 0 if meta.get('dtype') == 'q3.12' else 1
            f.write(struct.pack('<III', ddr_offset, count, data_type))
            
            # Write weight values
            if meta.get('dtype') == 'q3.12':
                # Q3.12: pack as pairs of 16-bit values into 32-bit words
                for i in range(0, len(values), 2):
                    lo = values[i] & 0xFFFF
                    hi = values[i + 1] & 0xFFFF if i + 1 < len(values) else 0
                    word = (hi << 16) | lo
                    f.write(struct.pack('<I', word))
            else:
                # 32-bit values
                for val in values:
                    f.write(struct.pack('<I', val & 0xFFFFFFFF))
    
    print(f"  Binary output: {output_path} ({output_path.stat().st_size} bytes)")
    return output_path


def generate_c_header(all_weights: dict, pixels: List[int],
                      output_dir: Path) -> Path:
    """
    Generate C header file with weight and pixel data embedded as arrays.
    
    This allows the test program to use weight data directly without
    requiring DMA from external DDR locations.
    
    Args:
        all_weights: Dictionary of {name: (values, metadata)}
        pixels: List of pixel values (32-bit words)
        output_dir: Output directory
    
    Returns:
        Path to the generated header file
    """
    output_path = output_dir / 'weight_data.h'
    
    with open(output_path, 'w') as f:
        # File header
        f.write("/*\n")
        f.write(" * weight_data.h\n")
        f.write(" *\n")
        f.write(" * Auto-generated CNN weight data for QEMU simulation.\n")
        f.write(" * Generated by weight_preload.py\n")
        f.write(" *\n")
        f.write(" * DO NOT EDIT — regenerate with: python3 weight_preload.py --format header\n")
        f.write(" */\n\n")
        f.write("#ifndef WEIGHT_DATA_H\n")
        f.write("#define WEIGHT_DATA_H\n\n")
        f.write('#include <stdint.h>\n\n')
        
        # Memory map constants
        f.write("/* Memory map for weight data in DDR */\n")
        f.write(f"#define DDR_WEIGHT_BASE      0x{DDR_WEIGHT_ADDR:08X}U\n")
        f.write(f"#define WEIGHT_BRAM_BASE     0x{WEIGHT_BRAM_ADDR:08X}U\n")
        f.write(f"#define PIXEL_BUF_BASE       0x{PIXEL_BUF_ADDR:08X}U\n\n")
        
        # Generate weight arrays
        total_weight_bytes = 0
        
        for name, (values, meta) in all_weights.items():
            desc = meta.get('description', name)
            dtype = meta.get('dtype', 'q3.12')
            shape = meta.get('shape', (len(values),))
            ddr_offset = meta.get('ddr_offset', 0)
            
            f.write(f"/* {desc} */\n")
            f.write(f"/* Shape: {shape}, Format: {dtype} */\n")
            f.write(f"/* DDR offset: 0x{ddr_offset:04X} */\n")
            
            # Determine C type
            if dtype == 'q3.12':
                c_type = 'int16_t'
                bytes_per_val = 2
            else:
                c_type = 'uint32_t'
                bytes_per_val = 4
            
            array_size = len(values)
            total_weight_bytes += array_size * bytes_per_val
            
            f.write(f"static const {c_type} {name}[{array_size}] = {{\n")
            
            # Write values, 8 per line
            for i in range(0, array_size, 8):
                chunk = values[i:i+8]
                if dtype == 'q3.12':
                    line = ', '.join(f'{v:6d}' for v in chunk)
                else:
                    line = ', '.join(f'0x{v:08X}U' for v in chunk)
                f.write(f"    {line}")
                if i + 8 < array_size:
                    f.write(',')
                f.write('\n')
            
            f.write("};\n\n")
        
        # Generate pixel array
        f.write(f"/* Test pixel data: 32x32 RGB image */\n")
        f.write(f"/* Format: ARGB (A=0), {len(pixels)} pixels = {len(pixels) * 4} bytes */\n")
        f.write(f"static const uint32_t test_pixels[{len(pixels)}] = {{\n")
        
        for i in range(0, len(pixels), 8):
            chunk = pixels[i:i+8]
            line = ', '.join(f'0x{v:08X}U' for v in chunk)
            f.write(f"    {line}")
            if i + 8 < len(pixels):
                f.write(',')
            f.write('\n')
        
        f.write("};\n\n")
        
        # Summary
        f.write(f"/* Total weight data size: {total_weight_bytes} bytes */\n")
        f.write(f"#define TOTAL_WEIGHT_SIZE    {total_weight_bytes}U\n")
        f.write(f"#define TOTAL_PIXEL_SIZE     {len(pixels) * 4}U\n\n")
        
        f.write("#endif /* WEIGHT_DATA_H */\n")
    
    print(f"  C header:    {output_path} ({output_path.stat().st_size} bytes)")
    return output_path


def generate_qemu_memory_init(all_weights: dict, pixels: List[int],
                               output_dir: Path) -> Path:
    """
    Generate QEMU-compatible memory initialization file.
    
    This file can be used with QEMU's -device loader to pre-load
    weight and pixel data into emulated DDR memory before the
    ARM CPU starts execution.
    
    Format: Binary file loaded at DDR_WEIGHT_ADDR.
    
    Args:
        all_weights: Dictionary of {name: (values, metadata)}
        pixels: List of pixel values (32-bit words)
        output_dir: Output directory
    
    Returns:
        Path to the generated binary file
    """
    output_path = output_dir / 'qemu_mem_init.bin'
    
    # Calculate total size needed
    max_weight_offset = 0
    max_weight_end = 0
    
    for name, (values, meta) in all_weights.items():
        offset = meta.get('ddr_offset', 0)
        dtype = meta.get('dtype', 'q3.12')
        size = len(values) * (2 if dtype == 'q3.12' else 4)
        end = offset + size
        if end > max_weight_end:
            max_weight_end = end
            max_weight_offset = offset
    
    # Create binary blob for weights
    weight_blob = bytearray(max_weight_end)
    
    for name, (values, meta) in all_weights.items():
        offset = meta.get('ddr_offset', 0)
        dtype = meta.get('dtype', 'q3.12')
        
        if dtype == 'q3.12':
            for i in range(0, len(values), 2):
                lo = values[i] & 0xFFFF
                hi = values[i + 1] & 0xFFFF if i + 1 < len(values) else 0
                word = (hi << 16) | lo
                struct.pack_into('<I', weight_blob, offset + i * 2, word)
        else:
            for i, val in enumerate(values):
                struct.pack_into('<I', weight_blob, offset + i * 4, val & 0xFFFFFFFF)
    
    # Create binary blob for pixels
    pixel_blob = bytearray(len(pixels) * 4)
    for i, val in enumerate(pixels):
        struct.pack_into('<I', pixel_blob, i * 4, val)
    
    # Write combined file (weights first, then pixels at a different offset)
    with open(output_path, 'wb') as f:
        # Weight data starts at offset 0 (maps to DDR_WEIGHT_ADDR)
        f.write(weight_blob)
    
    # Write pixel data as separate file
    pixel_path = output_dir / 'qemu_pixel_init.bin'
    with open(pixel_path, 'wb') as f:
        f.write(pixel_blob)
    
    # Generate QEMU load script
    script_path = output_dir / 'qemu_load_data.sh'
    with open(script_path, 'w') as f:
        f.write("#!/bin/bash\n")
        f.write("# Auto-generated QEMU data loading script\n\n")
        f.write("# Load weight data into DDR at 0x01000000\n")
        f.write(f"echo 'Loading weights at 0x{DDR_WEIGHT_ADDR:08X}...'\n")
        f.write(f"qemu-system-arm \\\n")
        f.write(f"    -M xilinx-zynq-a9 \\\n")
        f.write(f"    -cpu cortex-a9 \\\n")
        f.write(f"    -m 1024 \\\n")
        f.write(f"    -nographic \\\n")
        f.write(f"    -device loader,file=qemu_mem_init.bin,addr=0x{DDR_WEIGHT_ADDR:08X} \\\n")
        f.write(f"    -device loader,file=qemu_pixel_init.bin,addr=0x{0x01010000:08X} \\\n")
        f.write(f"    -kernel build/cnn_test.elf\n")
    
    print(f"  QEMU mem:    {output_path} ({output_path.stat().st_size} bytes)")
    print(f"  QEMU pixels: {pixel_path} ({pixel_path.stat().st_size} bytes)")
    print(f"  Load script:  {script_path}")
    
    return output_path


def generate_verilog_mem(all_weights: dict, output_dir: Path) -> Path:
    """
    Generate Verilog $readmemh-compatible initialization files.
    
    Args:
        all_weights: Dictionary of {name: (values, metadata)}
        output_dir: Output directory
    
    Returns:
        Path to the output directory
    """
    for name, (values, meta) in all_weights.items():
        mem_path = output_dir / f'{name}.mem'
        dtype = meta.get('dtype', 'q3.12')
        
        with open(mem_path, 'w') as f:
            f.write(f"// {meta.get('description', name)}\n")
            f.write(f"// Format: {dtype}\n")
            f.write(f"// Count: {len(values)} values\n\n")
            
            if dtype == 'q3.12':
                # Pack pairs of 16-bit values into 32-bit words
                for i in range(0, len(values), 2):
                    lo = values[i] & 0xFFFF
                    hi = values[i + 1] & 0xFFFF if i + 1 < len(values) else 0
                    word = (hi << 16) | lo
                    f.write(f'{word:08X}\n')
            else:
                for val in values:
                    f.write(f'{val & 0xFFFFFFFF:08X}\n')
        
        print(f"  Verilog mem: {mem_path}")
    
    return output_dir


# ============================================================================
# Main
# ============================================================================

def main():
    parser = argparse.ArgumentParser(
        description='CNN Accelerator Weight Data Preprocessing Tool',
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
Examples:
  python3 weight_preload.py                    # Generate all output formats
  python3 weight_preload.py --format binary    # Generate binary only
  python3 weight_preload.py --format header    # Generate C header only
  python3 weight_preload.py --input-dir ../rtl # Use specific input directory
  python3 weight_preload.py --quantize         # Quantize float weights to Q3.12
        """
    )
    
    parser.add_argument('--input-dir', type=str, default='../rtl',
                        help='Directory containing .mem weight files (default: ../rtl)')
    parser.add_argument('--output-dir', type=str, default='.',
                        help='Output directory (default: .)')
    parser.add_argument('--format', type=str, default='all',
                        choices=['binary', 'header', 'qemu_mem', 'verilog_mem', 'all'],
                        help='Output format (default: all)')
    parser.add_argument('--quantize', action='store_true',
                        help='Quantize floating-point weights to Q3.12')
    parser.add_argument('--verbose', action='store_true',
                        help='Verbose output')
    
    args = parser.parse_args()
    
    input_dir = Path(args.input_dir)
    output_dir = Path(args.output_dir)
    
    print("=" * 60)
    print("  CNN Accelerator Weight Preload Tool")
    print("  Target: Zybo Z10 (Zynq-7010)")
    print("=" * 60)
    print()
    
    # Create output directory if needed
    output_dir.mkdir(parents=True, exist_ok=True)
    
    # Try to read existing .mem files, otherwise generate test data
    print("Step 1: Loading weight data...")
    mem_files = find_mem_files(input_dir)
    
    all_weights = {}
    
    for name, meta in WEIGHT_FILES.items():
        if name in mem_files:
            print(f"  Reading: {mem_files[name]}")
            values = read_mem_file(mem_files[name])
            all_weights[name] = (values, meta)
            if args.verbose:
                print(f"    Loaded {len(values)} values")
        else:
            print(f"  Generating test data: {name}")
            if name == 'conv1_weights':
                values = generate_test_weights_conv1()
            elif name == 'conv1_bias':
                values = generate_test_bias_conv1()
            elif name == 'fc_weights':
                values = generate_test_weights_fc()
            elif name == 'fc_bias':
                values = generate_test_bias_fc()
            else:
                values = []
            
            all_weights[name] = (values, meta)
            if args.verbose:
                print(f"    Generated {len(values)} values")
    
    # Generate test pixel data
    print("\nStep 2: Generating test pixel data...")
    pixels = generate_test_pixels()
    print(f"  Generated {len(pixels)} pixels ({len(pixels) * 4} bytes)")
    
    # Generate outputs
    print("\nStep 3: Generating output files...")
    
    if args.format in ('binary', 'all'):
        generate_binary_output(all_weights, output_dir)
    
    if args.format in ('header', 'all'):
        generate_c_header(all_weights, pixels, output_dir)
    
    if args.format in ('qemu_mem', 'all'):
        generate_qemu_memory_init(all_weights, pixels, output_dir)
    
    if args.format in ('verilog_mem', 'all'):
        generate_verilog_mem(all_weights, output_dir)
    
    # Summary
    print("\n" + "=" * 60)
    print("  Summary:")
    total_values = sum(len(v) for v, _ in all_weights.values())
    total_weight_bytes = sum(
        len(v) * (2 if m.get('dtype') == 'q3.12' else 4)
        for v, m in all_weights.values()
    )
    print(f"  Total weight values: {total_values}")
    print(f"  Total weight bytes:  {total_weight_bytes}")
    print(f"  Total pixel bytes:   {len(pixels) * 4}")
    print(f"  Weight BRAM usage:   {total_weight_bytes / (64 * 1024) * 100:.1f}% "
          f"({total_weight_bytes}/{64 * 1024} bytes)")
    print(f"  Pixel buffer usage:  {len(pixels) * 4 / (16 * 1024) * 100:.1f}% "
          f"({len(pixels) * 4}/{16 * 1024} bytes)")
    print("=" * 60)
    
    return 0


if __name__ == '__main__':
    sys.exit(main())
