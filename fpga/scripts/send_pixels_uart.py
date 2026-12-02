#!/usr/bin/env python3
"""
Send pixel data to FPGA via UART for CNN inference.

Usage:
    python3 send_pixels_uart.py --port /dev/ttyUSB0 --file test_healthy_0.txt

The FPGA expects 12288 pixels (64x64x3) in Q7.8 fixed-point format.
Each pixel is sent as 2 bytes (high byte first) over UART at 115200 baud.
"""

import serial
import argparse
import time
import sys

def send_pixels(port, pixel_file, baud=115200):
    """Send pixel data file over UART to FPGA."""
    print(f"[UART] Opening {port} at {baud} baud...")
    ser = serial.Serial(port, baud, timeout=1)

    # Read pixel file
    with open(pixel_file, 'r') as f:
        pixels = [int(line.strip()) for line in f if line.strip()]

    print(f"[UART] Loaded {len(pixels)} pixels from {pixel_file}")

    if len(pixels) != 12288:
        print(f"[UART] WARNING: Expected 12288 pixels, got {len(pixels)}")

    # Send each pixel as 2 bytes (big-endian)
    sent = 0
    for pixel in pixels:
        # Convert signed 16-bit to unsigned 16-bit for transmission
        if pixel < 0:
            pixel = pixel + 65536

        high_byte = (pixel >> 8) & 0xFF
        low_byte = pixel & 0xFF

        ser.write(bytes([high_byte, low_byte]))
        sent += 1

        if sent % 1000 == 0:
            print(f"[UART] Progress: {sent}/{len(pixels)} pixels sent...")

    print(f"[UART] All {sent} pixels sent!")
    print(f"[UART] Waiting for FPGA result...")

    # Read result back from FPGA (if UART TX is connected)
    start = time.time()
    while time.time() - start < 30:
        if ser.in_waiting > 0:
            data = ser.read(ser.in_waiting)
            print(f"[UART] Received: {data.hex()}")
        time.sleep(0.1)

    ser.close()
    print("[UART] Done.")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Send pixel data to FPGA via UART")
    parser.add_argument("--port", required=True, help="Serial port (e.g., /dev/ttyUSB0)")
    parser.add_argument("--file", required=True, help="Pixel data file (.txt)")
    parser.add_argument("--baud", type=int, default=115200, help="Baud rate")
    args = parser.parse_args()
    send_pixels(args.port, args.file, args.baud)
