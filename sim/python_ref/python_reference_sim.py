#!/usr/bin/env python3
"""
Pure-Python Fixed-Point CNN Reference Simulator.
Reads the same .npy quantized weights as the Verilog model,
performs inference with identical fixed-point arithmetic,
and produces reference outputs to compare against Verilog simulation.

No PyTorch required — uses only NumPy + PIL.
"""

import os
import sys
import json
import numpy as np
from PIL import Image

# ── Configuration ──────────────────────────────────────────────
IMG_SIZE = 64
IMAGENET_MEAN = np.array([0.485, 0.456, 0.406], dtype=np.float32)
IMAGENET_STD  = np.array([0.229, 0.224, 0.225], dtype=np.float32)

SIM_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO_ROOT = os.path.dirname(SIM_DIR)
VERILOG_DIR = os.path.join(REPO_ROOT, "rtl", "behavioral_unrolled")
WEIGHTS_DIR = os.path.join(SIM_DIR, "weights")
SIM_DATA_DIR = os.path.join(SIM_DIR, "test_data", "sim_data")
RESULTS_DIR = os.path.join(SIM_DIR, "results")


class FixedPointCNNSimulator:
    """
    Python simulation that exactly mimics the Verilog CNN fixed-point arithmetic.
    Uses Q7.8 (16-bit) activations and Q0.7 (8-bit) weights.
    """

    def __init__(self, verilog_dir=None):
        self.verilog_dir = verilog_dir or VERILOG_DIR
        self.np_dir = os.path.join(WEIGHTS_DIR, "numpy")
        self.config_path = os.path.join(self.verilog_dir, "model_config.json")

        # Q-format parameters
        self.weight_frac = 7   # Q0.7
        self.act_frac = 8      # Q7.8
        self.weight_scale = 1 << self.weight_frac   # 128
        self.act_scale = 1 << self.act_frac          # 256

        self._load_weights()
        self._load_config()
        print("[PySim] Fixed-Point CNN Reference Simulator initialized")
        print(f"[PySim]   Weight format: Q0.{self.weight_frac} (8-bit)")
        print(f"[PySim]   Activation format: Q7.{self.act_frac} (16-bit)")

    def _load_config(self):
        if os.path.exists(self.config_path):
            with open(self.config_path, "r") as f:
                self.config = json.load(f)
        else:
            self.config = {}

    def _load_weights(self):
        """Load quantized weights from .npy files (same as Verilog model)."""
        # Weights are stored as int16 (8-bit weights in lower bits)
        self.conv1_w = np.load(os.path.join(self.np_dir, "conv1_weights.npy")).astype(np.int32)
        self.conv1_b = np.load(os.path.join(self.np_dir, "conv1_biases.npy")).astype(np.int32)
        self.conv2_w = np.load(os.path.join(self.np_dir, "conv2_weights.npy")).astype(np.int32)
        self.conv2_b = np.load(os.path.join(self.np_dir, "conv2_biases.npy")).astype(np.int32)
        self.fc1_w   = np.load(os.path.join(self.np_dir, "fc1_weights.npy")).astype(np.int32)
        self.fc1_b   = np.load(os.path.join(self.np_dir, "fc1_biases.npy")).astype(np.int32)
        self.fc2_w   = np.load(os.path.join(self.np_dir, "fc2_weights.npy")).astype(np.int32)
        self.fc2_b   = np.load(os.path.join(self.np_dir, "fc2_biases.npy")).astype(np.int32)
        print(f"[PySim]   Weights loaded: conv1({len(self.conv1_w)}), conv2({len(self.conv2_w)}), "
              f"fc1({len(self.fc1_w)}), fc2({len(self.fc2_w)})")

    def _sign_extend_8to32(self, val):
        """Sign-extend 8-bit weight to 32-bit (matches Verilog sext_w)."""
        val = val & 0xFF
        if val & 0x80:
            return val | 0xFFFFFF00
        return val

    def _sign_extend_16to32(self, val):
        """Sign-extend 16-bit activation to 32-bit (matches Verilog sext_a)."""
        val = val & 0xFFFF
        if val & 0x8000:
            return val | 0xFFFF0000
        return val

    def _clamp16(self, val):
        """Clamp 32-bit value to 16-bit signed range (matches Verilog clamp16)."""
        if val > 32767:
            return 32767
        elif val < -32768:
            return -32768
        return val & 0xFFFF if val >= 0 else val

    def _conv2d(self, input_q, weights_q, bias_q, in_ch, out_ch, input_h, input_w,
                kernel=3, padding=1, layer_name="conv"):
        """
        Fixed-point 2D convolution EXACTLY matching Verilog implementation.
        input_q: (in_ch, H, W) int32 in Q7.8
        weights_q: flat array [oc*ic*k*k] int32 in Q0.7
        bias_q: flat array [out_ch] int32 in Q7.8
        """
        H, W = input_h, input_w
        OH = H  # padding=1, stride=1 => same size
        OW = W
        output = np.zeros((out_ch, OH, OW), dtype=np.int32)

        for oc in range(out_ch):
            for oh in range(OH):
                for ow in range(OW):
                    mac_acc = 0
                    for ic in range(in_ch):
                        for kh in range(kernel):
                            for kw in range(kernel):
                                ih_idx = oh + kh - 1  # padding=1
                                iw_idx = ow + kw - 1

                                if 0 <= ih_idx < H and 0 <= iw_idx < W:
                                    padded_val = input_q[ic, ih_idx, iw_idx]
                                else:
                                    padded_val = 0  # zero-padding

                                w_idx = oc * (in_ch * kernel * kernel) + ic * (kernel * kernel) + kh * kernel + kw

                                # Sign-extend and multiply (same as Verilog: sext_a * sext_w)
                                act_32 = self._sign_extend_16to32(padded_val)
                                wgt_32 = self._sign_extend_8to32(weights_q[w_idx])
                                mac_acc += act_32 * wgt_32

                    # Right-shift by WEIGHT_FRAC to maintain Q7.8 (same as Verilog)
                    shifted = mac_acc >> self.weight_frac

                    # Add bias (already in Q7.8)
                    shifted += self._sign_extend_16to32(bias_q[oc])

                    # Clamp to 16-bit
                    output[oc, oh, ow] = self._clamp16(shifted)

        return output

    def _relu(self, x):
        """ReLU: max(0, x) for each element."""
        return np.maximum(0, x)

    def _maxpool2d(self, x, pool_size=2):
        """2x2 max pooling."""
        C, H, W = x.shape
        OH, OW = H // pool_size, W // pool_size
        output = np.zeros((C, OH, OW), dtype=np.int32)
        for c in range(C):
            for oh in range(OH):
                for ow in range(OW):
                    h2 = oh * pool_size
                    w2 = ow * pool_size
                    v00 = x[c, h2, w2]
                    v01 = x[c, h2, w2+1]
                    v10 = x[c, h2+1, w2]
                    v11 = x[c, h2+1, w2+1]
                    output[c, oh, ow] = max(v00, v01, v10, v11)
        return output

    def _fc(self, input_flat, weights_q, bias_q, in_features, out_features, layer_name="fc"):
        """Fixed-point fully connected layer (matches Verilog FC)."""
        output = np.zeros(out_features, dtype=np.int32)
        for o_n in range(out_features):
            mac_acc = 0
            for i_n in range(in_features):
                act_32 = self._sign_extend_16to32(input_flat[i_n])
                wgt_32 = self._sign_extend_8to32(weights_q[o_n * in_features + i_n])
                mac_acc += act_32 * wgt_32

            shifted = mac_acc >> self.weight_frac
            shifted += self._sign_extend_16to32(bias_q[o_n])
            output[o_n] = self._clamp16(shifted)
        return output

    def forward(self, pixel_array, verbose=True):
        """
        Run full CNN inference in fixed-point (matches Verilog exactly).
        pixel_array: flat int32 array of 12288 Q7.8 values (3*64*64)
        Returns: (predicted_class, confidence, fc2_scores, layer_outputs)
        """
        def log(msg):
            if verbose:
                print(msg)

        # Reshape to CHW
        x = pixel_array.reshape(3, IMG_SIZE, IMG_SIZE).astype(np.int32)
        log(f"[PySim] Input: shape={x.shape}, range=[{x.min()}, {x.max()}]")

        # Conv1: (3, 64, 64) -> (8, 64, 64)
        log("[PySim] Computing Conv1 (3->8, 3x3)...")
        x = self._conv2d(x, self.conv1_w, self.conv1_b, 3, 8, 64, 64, layer_name="conv1")
        log(f"[PySim]   Conv1 out: range=[{x.min()}, {x.max()}], sample={x[0,0,0]}")

        # ReLU1 + MaxPool1: (8, 64, 64) -> (8, 32, 32)
        x = self._relu(x)
        x = self._maxpool2d(x)
        log(f"[PySim]   After ReLU+Pool1: shape={x.shape}, range=[{x.min()}, {x.max()}]")

        # Conv2: (8, 32, 32) -> (16, 32, 32)
        log("[PySim] Computing Conv2 (8->16, 3x3)...")
        x = self._conv2d(x, self.conv2_w, self.conv2_b, 8, 16, 32, 32, layer_name="conv2")
        log(f"[PySim]   Conv2 out: range=[{x.min()}, {x.max()}], sample={x[0,0,0]}")

        # ReLU2 + MaxPool2: (16, 32, 32) -> (16, 16, 16)
        x = self._relu(x)
        x = self._maxpool2d(x)
        log(f"[PySim]   After ReLU+Pool2: shape={x.shape}, range=[{x.min()}, {x.max()}]")

        # Flatten: (16, 16, 16) -> (4096,)
        x_flat = x.flatten()
        log(f"[PySim]   Flattened: {x_flat.shape}, nonzero={np.count_nonzero(x_flat)}")

        # FC1: 4096 -> 64
        log("[PySim] Computing FC1 (4096->64)...")
        x = self._fc(x_flat, self.fc1_w, self.fc1_b, 4096, 64, layer_name="fc1")
        log(f"[PySim]   FC1 out: range=[{x.min()}, {x.max()}]")

        # ReLU3
        x = self._relu(x)

        # FC2: 64 -> 2
        log("[PySim] Computing FC2 (64->2)...")
        fc2_out = self._fc(x, self.fc2_w, self.fc2_b, 64, 2, layer_name="fc2")
        log(f"[PySim]   FC2 scores: Healthy={fc2_out[0]}, Unhealthy={fc2_out[1]}")

        # Convert to float for display
        score_healthy   = fc2_out[0] / 256.0
        score_unhealthy = fc2_out[1] / 256.0
        log(f"[PySim]   Float scores: Healthy={score_healthy:.4f}, Unhealthy={score_unhealthy:.4f}")

        # Argmax
        if fc2_out[0] >= fc2_out[1]:
            predicted = 0
        else:
            predicted = 1

        # Simple confidence (softmax-like)
        exp_h = np.exp(score_healthy)
        exp_u = np.exp(score_unhealthy)
        total = exp_h + exp_u
        confidence = (exp_h / total) if predicted == 0 else (exp_u / total)

        class_name = "Healthy" if predicted == 0 else "Unhealthy"
        log(f"[PySim]   >>> Prediction: {class_name} (confidence={confidence*100:.1f}%)")

        return predicted, confidence, fc2_out, {
            "conv1_sample": int(x_flat[0]) if len(x_flat) > 0 else 0,
            "fc2_healthy": int(fc2_out[0]),
            "fc2_unhealthy": int(fc2_out[1]),
        }

    def run_from_file(self, pixel_file, verbose=True):
        """Load a test pixel file and run inference."""
        pixels = np.loadtxt(pixel_file, dtype=np.int32)
        if len(pixels) != IMG_SIZE * IMG_SIZE * 3:
            print(f"[PySim] WARNING: Expected {IMG_SIZE*IMG_SIZE*3} pixels, got {len(pixels)}")
        return self.forward(pixels, verbose=verbose)

    def run_all_tests(self, sim_data_dir=None):
        """Run inference on all test pixel files and save results."""
        sim_data_dir = sim_data_dir or SIM_DATA_DIR
        os.makedirs(RESULTS_DIR, exist_ok=True)

        meta_path = os.path.join(sim_data_dir, "test_meta.json")
        if not os.path.exists(meta_path):
            print(f"[PySim] ERROR: {meta_path} not found. Run generate_test_pixels.py first.")
            return

        with open(meta_path, "r") as f:
            meta = json.load(f)

        results = []
        for img_info in meta["test_images"]:
            pixel_path = os.path.join(sim_data_dir, img_info["file"])
            if not os.path.exists(pixel_path):
                print(f"[PySim] SKIP: {pixel_path} not found")
                continue

            print(f"\n{'='*60}")
            print(f"[PySim] Testing: {img_info['file']} ({img_info['class_name']})")
            print(f"{'='*60}")

            predicted, confidence, scores, details = self.run_from_file(pixel_path)
            correct = (predicted == img_info["label"])

            result = {
                "file": img_info["file"],
                "class_name": img_info["class_name"],
                "expected": img_info["label"],
                "predicted": predicted,
                "predicted_name": "Healthy" if predicted == 0 else "Unhealthy",
                "correct": bool(correct),
                "confidence": float(confidence),
                "fc2_healthy": details["fc2_healthy"],
                "fc2_unhealthy": details["fc2_unhealthy"],
            }
            results.append(result)
            status = "PASS" if correct else "FAIL"
            print(f"\n[PySim] {status}: Expected={img_info['class_name']}, "
                  f"Got={'Healthy' if predicted==0 else 'Unhealthy'}, "
                  f"Conf={confidence*100:.1f}%")

        # Save results
        results_path = os.path.join(RESULTS_DIR, "python_reference_results.json")
        with open(results_path, "w") as f:
            json.dump(results, f, indent=2)
        print(f"\n[PySim] Results saved to: {results_path}")

        # Summary
        total = len(results)
        passed = sum(1 for r in results if r["correct"])
        print(f"\n[PySim] SUMMARY: {passed}/{total} correct "
              f"({100.0*passed/total:.1f}% accuracy)")

        return results


if __name__ == "__main__":
    sim = FixedPointCNNSimulator()

    if len(sys.argv) > 1 and sys.argv[1] == "--all":
        sim.run_all_tests()
    elif len(sys.argv) > 1:
        # Run on specific pixel file
        pred, conf, scores, details = sim.run_from_file(sys.argv[1])
    else:
        # Default: run all tests
        sim.run_all_tests()
