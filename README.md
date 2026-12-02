<div align="center">

# CNN Accelerator for Plant Health Detection — Edge AI, FPGA & Multi-PDK ASIC

**M.Tech Thesis Project — Centre for VLSI and Nanotechnology, VNIT Nagpur**

**Author:** Rajarshi Mondal (`MT24MVD018`) &nbsp;|&nbsp; **Supervisor:** Prof. Sanjay B. Dhok &nbsp;|&nbsp; **Year:** 2026

[![Verilog RTL](https://img.shields.io/badge/RTL-Verilog--2001%20%2F%20SV-1f4e79?style=flat-square)](rtl/)
[![FPGA](https://img.shields.io/badge/FPGA-ZedBoard%20%7C%20Zybo%20Z10-2e74b5?style=flat-square)](fpga/)
[![ASIC Multi-PDK](https://img.shields.io/badge/ASIC-7%20PDKs%20(7nm--180nm)-0f766e?style=flat-square)](asic/)
[![Edge AI](https://img.shields.io/badge/Edge%20AI-Arduino%20UNO%20Q%20%7C%20LiteRT-b45309?style=flat-square)](edge_ai_uno_q/)
[![GitHub Pages](https://img.shields.io/badge/Website-Live%20Showcase-2563eb?style=flat-square)](https://misternegative21.github.io/MTech-CNN-Plant-Health-Accelerator/)
[![License: MIT](https://img.shields.io/badge/License-MIT-475569?style=flat-square)](LICENSE)

[**Interactive Project Website**](https://misternegative21.github.io/MTech-CNN-Plant-Health-Accelerator/) &bull; [**Final Thesis PDF**](docs/thesis/Rajarshi_Mondal_MT24MVD018_final.pdf) &bull; [**Presentation Slides**](docs/presentations/Rajarshi_Mondal_MT24MVD18.pdf) &bull; [**Multi-PDK Report**](docs/reports/multi_pdk_report.md)

</div>

---

## Overview

This repository consolidates a full-stack **Hardware–Software Co-Design M.Tech Thesis** for real-time **Plant Leaf Health Diagnostics** (`Healthy` vs. `Unhealthy` cotton leaves), spanning:

1. **Edge AI Containerized Inference (`edge_ai_uno_q/`)**: Dockerized LiteRT (`ai-edge-litert`) Flask Web UI, headless OpenCV camera stream, and desktop GUI deploying **9 Float32 & INT8 quantized `.tflite` models** (VGG16, Custom CNN, MobileNetV2, ESP32-QNN, GhostNet-Lite) on **Arduino UNO Q**.
2. **Cycle-Accurate Hardware CNN Accelerator (`rtl/`, `sim/`)**: Custom Q0.7 weight / Q7.8 activation fixed-point CNN (`64×64×3` RGB -> `Conv1(3→8)` -> `ReLU` -> `MaxPool(2×2)` -> `Conv2(8→16)` -> `ReLU` -> `MaxPool(2×2)` -> `FC1(4096→64)` -> `ReLU` -> `FC2(64→2)` -> `Argmax`, 263,642 weights) verified to **100% bit-level scoreboard equality** across Python NumPy, Icarus Verilog, Verilator, Synopsys VCS, and Cadence Xcelium.
3. **FPGA Prototyping & ARM-DMA SoC Co-Simulation (`fpga/`)**: Board-ready wrappers and XDC constraints for **Digilent Zybo Z10** (`xc7z010-1clg400c`) and **Avnet ZedBoard** (`xc7z020-1clg484`), UART pixel streaming utility, plus a bare-metal **QEMU `xilinx-zynq-a9` ARM Cortex-A9 + AXI DMA** simulation environment.
4. **Multi-PDK ASIC Synthesis & Physical Design (`asic/`)**:
   - **Open-Source RTL-to-GDSII (Yosys + OpenROAD + KLayout)** across **SkyWater 130nm (`sky130hd`)**, **IHP 130nm (`sg13g2`)**, and **GlobalFoundries 180nm (`gf180mcu`)**.
   - **Commercial Multi-PDK & Multi-Corner PVT Exploration (Cadence Genus & Synopsys Design Compiler)** across **ASAP7 (7nm FinFET)**, **SAED 32nm (TT/SS/FF)**, **Nangate 45nm**, and **TSMC 180nm** at 50 MHz, plus an architectural **Unrolled vs. Rolled OOM Case Study**.

---

## End-to-End Architecture

```mermaid
flowchart LR
    A["Plant Leaf Camera / Dataset<br/>(64x64x3 RGB, Q7.8)"] --> B{"Deployment Target"}
    B -->|"Edge Software (Arduino UNO Q)"| C["Docker + LiteRT<br/>Flask / Headless / GUI<br/>9 TFLite Models (Float32 & INT8)"]
    B -->|"FPGA SoC (Zynq-7010 / 7020)"| D["Zybo Z10 & ZedBoard<br/>UART / AXI-DMA<br/>LED Confidence & Class Out"]
    B -->|"ASIC Hardware (Rolled Q7.8)"| E["Sequential FSM + Shared MAC<br/>Block ROM (262K FC1) + SRAM"]
    E --> F["OpenROAD RTL-to-GDSII<br/>Sky130 / IHP130 / GF180"]
    E --> G["Genus & Design Compiler<br/>ASAP7 7nm / SAED32 / Nangate45 / TSMC180"]
```

### RTL Design Variants (`rtl/`)

| Directory | Top Module | Input / Weights | Role & Key Characteristic |
|---|---|---|---|
| [`rtl/behavioral_unrolled/`](rtl/behavioral_unrolled/) | `cnn_top`, `cnn_top_vl` | 64×64×3, 263K weights | Behavioral & Verilator-compatible unrolled model (fast simulation; OOMs at 166.5 GB RAM in flat ASIC elaboration). |
| [`rtl/synthesizable_rolled/`](rtl/synthesizable_rolled/) | `cnn_full_synth` | 64×64×3, 263K weights | Sequential FSM + shared MAC + `$mem_v2` Block RAM/ROM; Yosys compiles to **429 cells** in **<2s** using **190 MB RAM**. |
| [`rtl/industrial_rolled/`](rtl/industrial_rolled/) | `cnn_top_industrial` | 64×64×3, 263K weights | Pure Verilog-2001 industrial rolled architecture with `translate_off/on` ROM wrapper for Synopsys DC, Cadence Genus, VCS, and Xcelium. |
| [`rtl/asic_demo_4x4/`](rtl/asic_demo_4x4/) | `cnn_asic_top` | 4×4×3, FF weights | Compact end-to-end ASIC physical-design demonstrator pushed all the way through OpenROAD placement, CTS, routing, and GDSII export. |

---

## Key Verified Results

### 1. Functional Verification & Accuracy

| Verification Engine | Target RTL / Model | Scope & Result | Report / Log |
|---|---|---|---|
| **Python Q7.8 Reference** | `python_reference_sim_fixed.py` | **8/8 (100%)** on core sample set; bit-exact Q7.8 reference | [`sim/results/python_reference_results.json`](sim/results/python_reference_results.json) |
| **Verilator vs. Icarus vs. Python** | `cnn_top_vl.v` / `cnn_top.v` | **100% bit-identical scores** across all 3 engines (5/6 = 83.3% accuracy) | [`docs/reports/cross_engine_validation.txt`](docs/reports/cross_engine_validation.txt) |
| **Verilator Full Benchmark** | `cnn_top_vl.v` | **32/40 (80.0% accuracy)**, **95.0% Unhealthy recall**, **0.826 F1** | [`sim/results/verilator_results_20260524_173104.json`](sim/results/verilator_results_20260524_173104.json) |
| **Synopsys VCS & Cadence Xcelium** | `cnn_top_industrial.v` | **2/2 tests, 100% bit-level scoreboard match** (`622/325`, `-1115/1003`) | [`sim/industrial_tb/logs/`](sim/industrial_tb/logs/) |
| **Zybo Z10 FPGA Testbench** | `cnn_zybo_z10_top.v` | **3/4 (75.0%)** full inference log + idle LED test pass | [`fpga/logs/zybo_sim_log.txt`](fpga/logs/zybo_sim_log.txt) |

### 2. OpenROAD Multi-PDK Physical Design (`cnn_asic_top`, 4×4×3 GDSII)

| Metric | SkyWater 130nm (`sky130hd`) | IHP 130nm (`sg13g2`) | GlobalFoundries 180nm (`gf180mcu`) |
|---|---|---|---|
| **Technology** | 130nm High-Density | 130nm BiCMOS | 180nm Standard MCU |
| **Logic Synth / Total Cells** | 499 / 824 | 553 / 659 | 552 / 954 |
| **Routing Vias** | 3,688 | 3,556 | 3,077 |
| **Standard Cell Area** | 7,096.81 µm² | 11,846.20 µm² | 30,202.50 µm² |
| **Total Silicon Footprint** | **21,785.80 µm²** (~147×147 µm) | **40,691.00 µm²** (~202×202 µm) | **85,764.10 µm²** (~293×293 µm) |
| **Area Scaling Factor** | **1.00× (Baseline)** | 1.87× | 3.94× |

<p align="center">
  <img src="docs/assets/img/skywater130_cnn.png" width="23%" alt="SkyWater 130nm Layout" />
  <img src="docs/assets/img/ihp130_cnn.png" width="23%" alt="IHP 130nm Layout" />
  <img src="docs/assets/img/gf180_cnn.png" width="23%" alt="GF 180nm Layout" />
  <img src="docs/assets/img/mysoc_gds2.jpg" width="23%" alt="Remote ICCII Layout" />
</p>

### 3. Cadence Genus Multi-PDK Synthesis (`cnn_top_industrial`, 50 MHz, TT Corner)

| PDK Node | Process Class | Cell Count | Cell Area | Setup Slack | Max Data Delay | Leakage Power | Total Power |
|---|---|---|---|---|---|---|---|
| **ASAP7 7nm** | Predictive FinFET | 1,767 | **181.48 µm²** | +14.10 ns (MET) | **0.88 ns** | 0.63 µW | **52.65 µW** |
| **SAED 32nm** | Planar RVT | 1,277 | 4,099.60 µm² | +14.02 ns (MET) | 0.89 ns | 7.81 µW | 73.36 µW |
| **Nangate 45nm** | Planar Metal-Gate | 1,814 | 3,036.39 µm² | +4.99 ns (MET) | 13.90 ns | 1.69 µW | 52.08 µW |
| **TSMC 180nm** | Planar CMOS | 1,195 | 25,293.09 µm² | +13.51 ns (MET) | 1.14 ns | 0.08 µW | 2.07 mW |

> Scaling from **TSMC 180nm** to **ASAP7 7nm** achieves a **~140× reduction in standard-cell area** (`25,293.09` → `181.48 µm²`) and a **~40× reduction in total power** (`2.07 mW` → `52.65 µW`).

### 4. SAED 32nm Multi-Corner PVT Analysis (Genus & Synopsys DC, 50 MHz)

| Metric | Genus (TT) | DC (TT) | Genus (SS) | DC (SS) | DC (FF) |
|---|---|---|---|---|---|
| **PVT Corner** | 0.78V, -40°C | 0.78V, -40°C | 0.70V, -40°C | 0.70V, -40°C | 1.16V, 125°C |
| **Cell Count** | 1,277 | 1,440 | 1,400 | 1,464 | 1,494 |
| **Cell Area** | 4,099.60 µm² | 4,443.71 µm² | 4,380.43 µm² | 4,498.35 µm² | 4,527.32 µm² |
| **Setup Slack** | +14.02 ns | +13.47 ns | +4.60 ns | +0.12 ns | +1.87 ns |
| **Max Data Delay** | 0.89 ns | 1.43 ns | 14.78 ns | 19.29 ns | 13.11 ns |
| **Leakage Power** | 7.81 µW | 7.49 µW | 8.86 µW | 0.55 µW | **34.12 mW** |
| **Total Power** | 73.36 µW | 59.68 µW | 61.80 µW | 41.79 µW | **34.19 mW** |

### 5. Edge AI Model Zoo on Arduino UNO Q (`edge_ai_uno_q/models/`)

| Architecture | Float32 Size | INT8 Size | Reduction |
|---|---|---|---|
| **VGG16** | 56.6 MiB (`59,394,400 B`) | 14.3 MiB (`14,978,256 B`) | **3.97×** |
| **Custom CNN** | 16.4 MiB (`17,158,192 B`) | — | — |
| **MobileNetV2** | 9.0 MiB (`9,453,696 B`) | 2.7 MiB (`2,813,864 B`) | **3.36×** |
| **ESP32 QNN** | 312.4 KiB (`319,864 B`) | 129.3 KiB (`132,440 B`) | **2.42×** |
| **GhostNet-Lite** | 21.2 KiB (`21,676 B`) | 16.0 KiB (`16,368 B`) | **1.32×** |

---

## Repository Structure

```text
MTech-CNN-Plant-Health-Accelerator/
├── rtl/
│   ├── behavioral_unrolled/     # 64x64x3 behavioral & Verilator RTL + model_config.json
│   ├── synthesizable_rolled/    # Yosys block-RAM/ROM rolled RTL (429 primitives) + synth.ys
│   ├── industrial_rolled/       # Verilog-2001 RTL for Synopsys DC & Cadence Genus
│   └── asic_demo_4x4/           # Compact 4x4x3 RTL pushed through OpenROAD to GDSII
├── sim/
│   ├── verilog_tb/              # Icarus Verilog testbenches & Verilator C++ harnesses
│   ├── industrial_tb/           # Industrial scoreboard testbench + sanitized VCS/Xcelium logs
│   ├── python_ref/              # Pure-Python Q7.8 reference simulator & pixel vector generator
│   ├── scripts/                 # Verilator/Icarus automation (interface.py, run_sim.sh, tui_dashboard.py)
│   ├── weights/                 # PyTorch checkpoints (.pt) + .mem / .hex / .npy weight files
│   ├── test_data/               # 40 Q7.8 pixel vectors + 273 Healthy/Unhealthy leaf images
│   └── results/                 # Cross-engine validation & 40-image Verilator JSON results
├── fpga/
│   ├── rtl/                     # Top wrappers for Zybo Z10, ZedBoard, & UART/HW pixel mux
│   ├── constraints/             # zybo_z10.xdc & zedboard.xdc
│   ├── boards/                  # Board metadata JSONs
│   ├── tb/                      # FPGA & board testbenches
│   ├── scripts/                 # fpga_build.py, build_cnn.tcl, send_pixels_uart.py
│   ├── qemu_arm_dma/            # QEMU xilinx-zynq-a9 bare-metal C + AXI DMA + CNN accelerator
│   └── logs/                    # Zybo testbench run log
├── asic/
│   ├── openroad/                # SiliconCompiler/OpenROAD flow scripts, netlist, GDSII & PNGs
│   ├── genus_dc/                # Genus & DC synthesis scripts, netlists, reports (4 PDKs, 3 PVT corners) + ICCII snapshot
│   ├── unrolled_oom_experiment/ # Flat single-cycle Genus script & 166.5 GB OOM post-mortem
│   └── eda_flow_templates/      # Synopsys/Cadence/OpenLane template scripts
├── edge_ai_uno_q/
│   ├── Dockerfile               # Single-stage python:3.10-slim container for Arduino UNO Q
│   ├── requirements.txt         # Flask, NumPy, OpenCV headless, ai-edge-litert
│   ├── README.md                # Edge AI setup & Docker guide
│   ├── src/                     # Flask Web UI, headless camera feed, Tkinter GUI, labels
│   └── models/                  # 9 Float32 & INT8 .tflite models
├── docs/
│   ├── index.html               # GitHub Pages interactive project showcase
│   ├── assets/                  # Website styles, interactive PPA charts JS, & layout PNGs/JPG
│   ├── thesis/                  # Final M.Tech dissertation PDF/DOCX & report generator
│   ├── presentations/           # Defense & mid-term PPTX/PDF decks
│   └── reports/                 # Multi-PDK, synthesizable model, cross-engine, & OOM reports
└── .github/workflows/pages.yml  # Automated GitHub Pages deployment
```

---

## Quickstart

### 1. Industrial Rolled RTL Simulation (Icarus Verilog)
```bash
bash sim/industrial_tb/run_sim_industrial.sh
```

### 2. Behavioral Simulation & Verilator Benchmark
```bash
# Icarus Verilog PyTorch-style testbench
bash sim/scripts/run_sim.sh sim

# Automated Verilator C++ batch validation
python3 sim/scripts/interface.py --num-per-class 20
```

### 3. FPGA Testbench & Vivado TCL Build
```bash
# Compile & simulate Zybo Z10 wrapper
iverilog -o /tmp/tb_zybo -DSIMULATION fpga/tb/tb_cnn_zybo.v fpga/rtl/cnn_zybo_z10_top.v fpga/rtl/cnn_fpga_top.v rtl/behavioral_unrolled/cnn_top_vl.v
vvp /tmp/tb_zybo

# Generate Vivado build / run --sim-only
python3 fpga/scripts/fpga_build.py --board zybo_z10 --sim-only
```

### 4. Multi-PDK OpenROAD RTL-to-GDSII (Inside `osic` / OpenROAD Container)
```bash
python3 asic/openroad/run_multi_pdk_flow.py
```

### 5. Edge AI Docker App (Arduino UNO Q / Local)
```bash
cd edge_ai_uno_q
docker build -t uno-q-edge-ai .
docker run --rm -p 5000:5000 uno-q-edge-ai
```

### 6. Preview Project Website Locally
```bash
python3 -m http.server 8000 --directory docs
# Open http://localhost:8000
```

---

## Citation & License

If you reference this hardware architecture, multi-PDK PPA study, or edge deployment pipeline:

> **Rajarshi Mondal** (`MT24MVD018`), *"Design and Implementation of a CNN Accelerator for Plant Health Detection on FPGA"*, M.Tech Dissertation, Centre for VLSI and Nanotechnology, Visvesvaraya National Institute of Technology (VNIT), Nagpur, June 2026. Guided by **Prof. Sanjay B. Dhok**.

Released under the [MIT License](LICENSE).
