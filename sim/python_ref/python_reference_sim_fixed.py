#!/usr/bin/env python3
"""
Pure-Python Fixed-Point CNN Reference Simulator (FIXED).
Matches Verilog CNN fixed-point arithmetic exactly.
No PyTorch required — uses only NumPy + PIL.
"""

import os, sys, json
import numpy as np
from PIL import Image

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
    def __init__(self, verilog_dir=None):
        self.verilog_dir = verilog_dir or VERILOG_DIR
        self.np_dir = os.path.join(WEIGHTS_DIR, "numpy")
        self.config_path = os.path.join(self.verilog_dir, "model_config.json")
        self.weight_frac = 7
        self.act_frac = 8
        self.weight_scale = 128
        self.act_scale = 256
        self._load_weights()
        self._load_config()
        print("[PySim] Fixed-Point CNN Reference Simulator initialized")

    def _load_config(self):
        if os.path.exists(self.config_path):
            with open(self.config_path, "r") as f:
                self.config = json.load(f)
        else:
            self.config = {}

    def _load_weights(self):
        self.conv1_w = np.load(os.path.join(self.np_dir, "conv1_weights.npy")).astype(np.int64)
        self.conv1_b = np.load(os.path.join(self.np_dir, "conv1_biases.npy")).astype(np.int64)
        self.conv2_w = np.load(os.path.join(self.np_dir, "conv2_weights.npy")).astype(np.int64)
        self.conv2_b = np.load(os.path.join(self.np_dir, "conv2_biases.npy")).astype(np.int64)
        self.fc1_w   = np.load(os.path.join(self.np_dir, "fc1_weights.npy")).astype(np.int64)
        self.fc1_b   = np.load(os.path.join(self.np_dir, "fc1_biases.npy")).astype(np.int64)
        self.fc2_w   = np.load(os.path.join(self.np_dir, "fc2_weights.npy")).astype(np.int64)
        self.fc2_b   = np.load(os.path.join(self.np_dir, "fc2_biases.npy")).astype(np.int64)

    def _sext8(self, val):
        """Sign-extend 8-bit to 64-bit (matches Verilog sext_w)."""
        val = int(val) & 0xFF
        if val & 0x80:
            return val - 256
        return val

    def _sext16(self, val):
        """Sign-extend 16-bit to 64-bit (matches Verilog sext_a)."""
        val = int(val) & 0xFFFF
        if val & 0x8000:
            return val - 65536
        return val

    def _clamp16(self, val):
        if val > 32767: return 32767
        elif val < -32768: return -32768
        return val

    def _conv2d(self, input_q, weights_q, bias_q, in_ch, out_ch, input_h, input_w,
                kernel=3, padding=1):
        OH, OW = input_h, input_w
        output = np.zeros((out_ch, OH, OW), dtype=np.int64)
        for oc in range(out_ch):
            for oh in range(OH):
                for ow in range(OW):
                    mac_acc = 0
                    for ic in range(in_ch):
                        for kh in range(kernel):
                            for kw in range(kernel):
                                ih_idx = oh + kh - 1
                                iw_idx = ow + kw - 1
                                if 0 <= ih_idx < input_h and 0 <= iw_idx < input_w:
                                    padded_val = int(input_q[ic, ih_idx, iw_idx])
                                else:
                                    padded_val = 0
                                w_idx = oc * (in_ch * kernel * kernel) + ic * (kernel * kernel) + kh * kernel + kw
                                mac_acc += self._sext16(padded_val) * self._sext8(weights_q[w_idx])
                    shifted = mac_acc >> self.weight_frac
                    shifted += self._sext16(bias_q[oc])
                    output[oc, oh, ow] = self._clamp16(shifted)
        return output

    def _relu(self, x):
        return np.maximum(0, x)

    def _maxpool2d(self, x, pool_size=2):
        C, H, W = x.shape
        OH, OW = H // pool_size, W // pool_size
        output = np.zeros((C, OH, OW), dtype=np.int64)
        for c in range(C):
            for oh in range(OH):
                for ow in range(OW):
                    h2, w2 = oh * pool_size, ow * pool_size
                    output[c, oh, ow] = max(x[c, h2, w2], x[c, h2, w2+1],
                                            x[c, h2+1, w2], x[c, h2+1, w2+1])
        return output

    def _fc(self, input_flat, weights_q, bias_q, in_features, out_features):
        output = np.zeros(out_features, dtype=np.int64)
        for o_n in range(out_features):
            mac_acc = 0
            for i_n in range(in_features):
                mac_acc += self._sext16(input_flat[i_n]) * self._sext8(weights_q[o_n * in_features + i_n])
            shifted = mac_acc >> self.weight_frac
            shifted += self._sext16(bias_q[o_n])
            output[o_n] = self._clamp16(shifted)
        return output

    def forward(self, pixel_array, verbose=True):
        def log(msg):
            if verbose: print(msg)

        x = pixel_array.reshape(3, IMG_SIZE, IMG_SIZE).astype(np.int64)
        log(f"[PySim] Input: shape={x.shape}, range=[{x.min()}, {x.max()}]")

        log("[PySim] Computing Conv1 (3->8, 3x3)...")
        x = self._conv2d(x, self.conv1_w, self.conv1_b, 3, 8, 64, 64)
        log(f"[PySim]   Conv1 out: range=[{x.min()}, {x.max()}], sample={x[0,0,0]}")

        x = self._relu(x)
        x = self._maxpool2d(x)
        log(f"[PySim]   After ReLU+Pool1: shape={x.shape}, range=[{x.min()}, {x.max()}]")

        log("[PySim] Computing Conv2 (8->16, 3x3)...")
        x = self._conv2d(x, self.conv2_w, self.conv2_b, 8, 16, 32, 32)
        log(f"[PySim]   Conv2 out: range=[{x.min()}, {x.max()}]")

        x = self._relu(x)
        x = self._maxpool2d(x)
        log(f"[PySim]   After ReLU+Pool2: shape={x.shape}, range=[{x.min()}, {x.max()}]")

        x_flat = x.flatten()
        log("[PySim] Computing FC1 (4096->64)...")
        x = self._fc(x_flat, self.fc1_w, self.fc1_b, 4096, 64)
        log(f"[PySim]   FC1 out: range=[{x.min()}, {x.max()}]")

        x = self._relu(x)

        log("[PySim] Computing FC2 (64->2)...")
        fc2_out = self._fc(x, self.fc2_w, self.fc2_b, 64, 2)
        log(f"[PySim]   FC2 scores: Healthy={fc2_out[0]}, Unhealthy={fc2_out[1]}")

        score_healthy = fc2_out[0] / 256.0
        score_unhealthy = fc2_out[1] / 256.0
        log(f"[PySim]   Float scores: Healthy={score_healthy:.4f}, Unhealthy={score_unhealthy:.4f}")

        predicted = 0 if fc2_out[0] >= fc2_out[1] else 1
        exp_h = np.exp(np.clip(score_healthy, -10, 10))
        exp_u = np.exp(np.clip(score_unhealthy, -10, 10))
        total = exp_h + exp_u
        confidence = (exp_h / total) if predicted == 0 else (exp_u / total)
        class_name = "Healthy" if predicted == 0 else "Unhealthy"
        log(f"[PySim]   >>> Prediction: {class_name} (confidence={confidence*100:.1f}%)")

        return predicted, confidence, fc2_out, {
            "fc2_healthy": int(fc2_out[0]),
            "fc2_unhealthy": int(fc2_out[1]),
        }

    def run_from_file(self, pixel_file, verbose=True):
        pixels = np.loadtxt(pixel_file, dtype=np.int64)
        return self.forward(pixels, verbose=verbose)

    def run_all_tests(self, sim_data_dir=None):
        sim_data_dir = sim_data_dir or SIM_DATA_DIR
        os.makedirs(RESULTS_DIR, exist_ok=True)
        meta_path = os.path.join(sim_data_dir, "test_meta.json")
        if not os.path.exists(meta_path):
            print(f"[PySim] ERROR: {meta_path} not found")
            return []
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

        results_path = os.path.join(RESULTS_DIR, "python_reference_results.json")
        with open(results_path, "w") as f:
            json.dump(results, f, indent=2)
        total = len(results)
        passed = sum(1 for r in results if r["correct"])
        print(f"\n[PySim] SUMMARY: {passed}/{total} correct ({100.0*passed/total:.1f}%)")
        return results

if __name__ == "__main__":
    sim = FixedPointCNNSimulator()
    if len(sys.argv) > 1 and sys.argv[1] != "--all":
        sim.run_from_file(sys.argv[1])
    else:
        sim.run_all_tests()
