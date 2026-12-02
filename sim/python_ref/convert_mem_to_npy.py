#!/usr/bin/env python3
import os
import numpy as np

SIM_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEM_DIR = os.path.join(SIM_DIR, "weights", "mem")
NUMPY_DIR = os.path.join(SIM_DIR, "weights", "numpy")

def parse_hex_line(line, bits=8):
    val = int(line.strip(), 16)
    # Convert to signed integer
    if val >= (1 << (bits - 1)):
        val -= (1 << bits)
    return val

def convert_mem_to_npy():
    os.makedirs(NUMPY_DIR, exist_ok=True)
    
    files_to_convert = [
        ("conv1_weights.mem", "conv1_weights.npy", 8),
        ("conv1_biases.mem", "conv1_biases.npy", 16),
        ("conv2_weights.mem", "conv2_weights.npy", 8),
        ("conv2_biases.mem", "conv2_biases.npy", 16),
        ("fc1_weights.mem", "fc1_weights.npy", 8),
        ("fc1_biases.mem", "fc1_biases.npy", 16),
        ("fc2_weights.mem", "fc2_weights.npy", 8),
        ("fc2_biases.mem", "fc2_biases.npy", 16),
    ]
    
    for mem_file, npy_file, bits in files_to_convert:
        mem_path = os.path.join(MEM_DIR, mem_file)
        npy_path = os.path.join(NUMPY_DIR, npy_file)
        
        if not os.path.exists(mem_path):
            print(f"Error: {mem_path} not found!")
            continue
            
        with open(mem_path, "r") as f:
            lines = [line.strip() for line in f if line.strip()]
            
        values = [parse_hex_line(line, bits) for line in lines]
        arr = np.array(values, dtype=np.int32)
        np.save(npy_path, arr)
        print(f"Converted {mem_file} ({len(arr)} values) -> {npy_file}")

if __name__ == "__main__":
    convert_mem_to_npy()
