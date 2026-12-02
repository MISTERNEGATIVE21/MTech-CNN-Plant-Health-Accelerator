#!/usr/bin/env python3
"""
Generate test pixel files from real Healthy/Unhealthy plant images.
Reads JPG images, resizes to 64x64, normalizes (ImageNet stats),
quantizes to Q7.8 fixed-point, and writes .txt files for the Verilog testbench.

No PyTorch required — uses only PIL + NumPy.
"""

import os
import sys
import numpy as np
from PIL import Image

# ── Configuration ──────────────────────────────────────────────
IMG_SIZE = 64
ACT_SCALE = 256  # Q7.8 fractional scale

# ImageNet normalization (same as used during training)
IMAGENET_MEAN = np.array([0.485, 0.456, 0.406], dtype=np.float32)
IMAGENET_STD  = np.array([0.229, 0.224, 0.225], dtype=np.float32)

SIM_DIR    = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMAGE_DIR  = os.path.join(SIM_DIR, "test_data", "images")
OUTPUT_DIR = os.path.join(SIM_DIR, "test_data", "sim_data")


def preprocess_image(img_path, img_size=64):
    """
    Load an image, resize to img_size x img_size, convert to CHW float32,
    normalize with ImageNet stats, and quantize to Q7.8 fixed-point.
    Returns: numpy array of shape (3*img_size*img_size,) dtype int32
    """
    img = Image.open(img_path).convert("RGB")
    img = img.resize((img_size, img_size), Image.BILINEAR)

    # Convert to float32 numpy: (H, W, C) in [0, 1]
    arr = np.array(img, dtype=np.float32) / 255.0

    # Normalize per-channel with ImageNet stats
    arr = (arr - IMAGENET_MEAN) / IMAGENET_STD

    # Transpose to CHW
    arr = arr.transpose(2, 0, 1)  # (3, 64, 64)

    # Quantize to Q7.8: multiply by 256 and round
    quantized = np.clip(np.round(arr * ACT_SCALE), -32768, 32767).astype(np.int32)

    # Flatten to 1D: channel-first order (C, H, W)
    return quantized.flatten()


def generate_test_files(images_dir=None, output_dir=None, num_per_class=3):
    """
    Scan Healthy/ and Unhealthy/ subdirectories, pick sample images,
    preprocess them, and save as .txt files for the Verilog testbench.
    """
    images_dir = images_dir or IMAGE_DIR
    output_dir = output_dir or OUTPUT_DIR
    os.makedirs(output_dir, exist_ok=True)

    classes = {}
    for class_name in ["Healthy", "Unhealthy"]:
        class_dir = os.path.join(images_dir, class_name)
        if not os.path.isdir(class_dir):
            print(f"  WARNING: {class_dir} not found, skipping")
            continue
        files = sorted([
            os.path.join(class_dir, f) for f in os.listdir(class_dir)
            if f.lower().endswith(('.jpg', '.png', '.jpeg', '.bmp'))
        ])
        classes[class_name] = files

    if not classes:
        print("ERROR: No image classes found!")
        sys.exit(1)

    pixel_files = []
    total_pixels = IMG_SIZE * IMG_SIZE * 3

    for class_name, files in classes.items():
        label = 0 if class_name == "Healthy" else 1
        # Pick evenly-spaced samples to get variety
        indices = np.linspace(0, len(files) - 1, min(num_per_class, len(files)), dtype=int)
        for i, idx in enumerate(indices):
            img_path = files[idx]
            try:
                pixels = preprocess_image(img_path)
                safe_name = class_name.lower()
                out_name = f"test_{safe_name}_{i}.txt"
                out_path = os.path.join(output_dir, out_name)

                with open(out_path, "w") as f:
                    for p in pixels:
                        f.write(f"{p}\n")

                pixel_files.append({
                    "class_name": class_name,
                    "label": label,
                    "file": out_name,
                    "path": out_path,
                    "source_image": os.path.basename(img_path),
                    "pixels": total_pixels,
                    "min_val": int(pixels.min()),
                    "max_val": int(pixels.max()),
                    "mean_val": float(pixels.mean()),
                })
                print(f"  [{class_name}] {out_name} <- {os.path.basename(img_path)}"
                      f"  range=[{pixels.min()}, {pixels.max()}] mean={pixels.mean():.1f}")
            except Exception as e:
                print(f"  WARNING: Failed to process {img_path}: {e}")

    # Save metadata
    import json
    meta = {
        "classes": [
            {"name": "Healthy", "label": 0, "image_count": len(classes.get("Healthy", []))},
            {"name": "Unhealthy", "label": 1, "image_count": len(classes.get("Unhealthy", []))},
        ],
        "test_images": pixel_files,
        "img_size": IMG_SIZE,
        "total_pixels": total_pixels,
        "quantization": "Q7.8 (16-bit signed, 8 fractional bits)",
        "normalization": "ImageNet (mean=[0.485,0.456,0.406], std=[0.229,0.224,0.225])",
    }
    meta_path = os.path.join(output_dir, "test_meta.json")
    with open(meta_path, "w") as f:
        json.dump(meta, f, indent=2)
    print(f"\n  Metadata saved: {meta_path}")

    return pixel_files


if __name__ == "__main__":
    print("=" * 60)
    print("  Test Pixel Generator for Verilog CNN Simulation")
    print("=" * 60)
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 3
    files = generate_test_files(num_per_class=n)
    print(f"\n  Generated {len(files)} test pixel files")
    for pf in files:
        print(f"    {pf['file']}: {pf['class_name']} (label={pf['label']})")
