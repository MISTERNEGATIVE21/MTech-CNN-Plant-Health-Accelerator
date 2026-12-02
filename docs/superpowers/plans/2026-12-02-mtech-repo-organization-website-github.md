# M.Tech CNN Plant Health Accelerator — Repository Organization, Documentation, Website & GitHub Upload Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Reorganize `/run/media/mister/Expansion/Mtech` into a clean, well-documented, secret-free monorepo with an interactive GitHub Pages website, verified simulation/build scripts, and publish it to GitHub under `MISTERNEGATIVE21`.

**Architecture:** Consolidate the scattered hardware RTL, simulation, FPGA, multi-PDK ASIC, Edge-AI Docker, and thesis artifacts into six top-level domain directories (`rtl/`, `sim/`, `fpga/`, `asic/`, `edge_ai_uno_q/`, `docs/`) while safely moving sensitive, oversized (>100 MB), and redundant backup files into a gitignored `_local_archive/` directory. A static GitHub Pages showcase in `docs/` and a master `README.md` document the end-to-end flow from Arduino UNO Q LiteRT edge inference to FPGA prototyping and Multi-PDK RTL-to-GDSII silicon implementation.

**Tech Stack:** Git, GitHub CLI (`gh`), GitHub Actions (Pages), Verilog-2001 / SystemVerilog, Icarus Verilog (`iverilog`/`vvp`), Verilator, Python 3, Docker / LiteRT (`ai-edge-litert`), HTML5 / CSS3 / Vanilla JS.

**Spec:** User request (`/superpowers:writing-plans` to organize the M.Tech project, create complete documentation, README, website, and upload to GitHub) grounded in verified workspace artifacts (`/run/media/mister/Expansion/Mtech/mtech/CNN_Plant_Health_Complete_Project/generate_thesis.py`, `asic/gds_outputs/multi_pdk_report.md`, `synthesizable_full_model/synthesizable_full_model_report.md`, `verilog_sim/results/cross_engine_validation.txt`, `verilog_sim/verilog/model_config.json`, `Rajarshi_Mondal_MT24MVD018_final.pdf`).

---

## Global Constraints

- **Target GitHub Account & Repo:** `MISTERNEGATIVE21/MTech-CNN-Plant-Health-Accelerator` (public repository so GitHub Pages is available without paid tier; confirm name/visibility with user before Task 6 push if changed).
- **Zero Secrets / Credentials / Internal IPs:** Never commit `secrets/`, `sshpass` scripts, passwords, private server IPs, or license-server strings (`vcs_simulation.log`, `synopsys_dc_command.log`, `command.log`). Move originals to `_local_archive/` (gitignored) and keep only sanitized scripts/logs in git.
- **GitHub File Size Limits:** Zero tracked files >= 100 MB (hard GitHub limit). Exclude `tb_cnn_fpga.vcd` (1.8 GiB), `venv/` (194 MB), compiled Linux binaries (`iverilog`/`vvp` in `bin/`), duplicate `saved_models/` (~100 MB), duplicate `synopsys_cadence_model_remote_backup/` (24 MB), and redundant `.zip` snapshots.
- **Non-Destructive Local Preservation:** Never delete original files (`secrets/`, `venv/`, `plaantdiseaase/`, `*.zip`, `*.vcd`, `~$*`); relocate local-only items to `/run/media/mister/Expansion/Mtech/_local_archive/` and exclude `_local_archive/` in `.gitignore`.
- **Verified Metrics Only:** Every metric in `README.md` and `docs/index.html` must come verbatim from verified project reports (`generate_thesis.py`, `multi_pdk_report.md`, `synthesizable_full_model_report.md`, `cross_engine_validation.txt`, `model_config.json`, `UNO-Q` `.tflite` sizes).
- **Path Integrity:** Every moved script (`run_sim_industrial.sh`, `interface.py`, `build_and_run.py`, `tui_dashboard.py`, `fpga_build.py`, `gui_app.py`) must work from its new location with relative paths (`SCRIPT_DIR` / `BASE_DIR`) instead of hardcoded `/home/mister/...` or `/home/z/...` paths.

## Review Focus

1. **Secret or Internal IP Leakage into Git:** `secrets/`, `synopsys_cadence_model/sim/run_sim_industrial_commercial.sh`, and raw tool logs (`vcs_simulation.log`, `synopsys_dc_command.log`, `command.log`) contain `sshpass`, private host IPs, or FlexNet license server `@host:port` strings -> *Tested in Task 1 and Task 6 via automated regex scan across all git-tracked files.*
2. **GitHub 100 MB Blob Rejection or Bloat:** Leaving `tb_cnn_fpga.vcd` (1.8 GiB), `venv/`, or duplicate `saved_models/` tracked would fail `git push` -> *Tested in Task 1 and Task 6 via git index blob-size check (`< 100 MB` hard assert, `< 60 MB` expected max `vgg16_model.tflite` at 56.6 MiB).*
3. **Broken Simulation/Python Paths After Reorganization:** Moving `verilog_sim/`, `synopsys_cadence_model/`, and `UNO-Q-Docker-Edge-Plant/` breaks scripts that assume old relative layouts (`$PROJ_ROOT/verilog_sim/verilog/mem/`, `../saved_models`, `/home/mister/Documents/...`) -> *Tested in Task 2 (`iverilog`/`vvp` + `py_compile`), Task 3 (`iverilog`/`vvp` FPGA TB), and Task 4 (`py_compile` + `gui_app.py` model-dir resolution).*
4. **Broken Website / README Links & Missing Images:** Moving layout PNGs (`skywater130_cnn.png`, `ihp130_cnn.png`, `gf180_cnn.png`, `cnn_accelerator_layout.png`, `mysoc_gds2.jpg`) or thesis PDFs can break relative `<img>` / `<a>` links on GitHub and GitHub Pages -> *Tested in Task 5 with a Python link-integrity & HTML check script.*
5. **Failed Remote Push or Broken GitHub Pages Build:** Pushing without configuring `.github/workflows/pages.yml` and `.nojekyll` can leave the website 404 or mangled by Jekyll -> *Tested in Task 6 via `gh repo view`, `git ls-remote`, and `gh run watch` / `gh api` Pages status check.*

---

### Task 1: Initialize Git Repo, Safety Rules (`.gitignore`/`.gitattributes`), and Archive Local-Only Artifacts

**Files:**
- Create: `.gitignore`
- Create: `.gitattributes`
- Create: `LICENSE`
- Create (gitignored local archive): `_local_archive/` (moves `mtech/CNN_Plant_Health_Complete_Project/secrets/`, `venv/`, `asics.zip`, `mtech/cnn_accelerator_project (1).zip` after extraction in Task 3, `mtech/~$N_Accelerator_Thesis.docx`, `plaantdiseaase/`, `synopsys_cadence_model_remote_backup/`, `verilog_sim/fpga_build/sim/tb_cnn_fpga.vcd`, `verilog_sim/bin*`, `UNO-Q-Docker-Edge-Plant/src/saved_models/`)

**Interfaces:**
- Produces: Clean git repository root `/run/media/mister/Expansion/Mtech` on branch `main`, `.gitignore` blocking `_local_archive/`, `secrets/`, `*.vcd`, `venv/`, `__pycache__/`, `*.zip`, `~$*`, Vivado/Synopsys tool scratch directories (`work/`, `alib-52/`, `fv/`, `obj_dir/`).

- [ ] **Step 1: Initialize Git repository on `main` and create `.gitignore`, `.gitattributes`, and `LICENSE`**

Run in `/run/media/mister/Expansion/Mtech`:
```bash
git init -b main
```
Write `.gitignore` covering:
- `_local_archive/`
- `**/secrets/`, `*secrets.sh`, `*run_remote_synth*.sh`
- `venv/`, `.venv/`, `__pycache__/`, `*.pyc`
- `*.vcd`, `*.zip`, `~$*`, `*.swp`
- `obj_dir/`, `*.mr`, `*.pvl`, `*.syn`, `alib-52/`, `fv/`, `work/`, `default.svf`, `*.log` (except explicitly whitelisted sanitized logs `!sim/results/*.log`, `!sim/industrial_tb/logs/*.log`)
- `*.cache/`, `*.sim/`, `*.hw/`, `*.ip_user_files/`, `.Xil/`
- Compiled simulator executables (`sim/build/cnn_sim`, `sim/results/cnn_verilator_sim`, `fpga/build/sim/tb_*`)

Write `.gitattributes` enforcing `* text=auto eol=lf` and marking `*.png`, `*.jpg`, `*.pdf`, `*.docx`, `*.pptx`, `*.gds`, `*.tflite`, `*.pt` as `binary`.
Write `LICENSE` (MIT License, Copyright 2026 Rajarshi Mondal).

- [ ] **Step 2: Relocate sensitive, oversized, and redundant local-only files into `_local_archive/`**

Move (do not delete) the following into `/run/media/mister/Expansion/Mtech/_local_archive/`:
- `mtech/CNN_Plant_Health_Complete_Project/secrets` -> `_local_archive/secrets`
- `mtech/CNN_Plant_Health_Complete_Project/venv` -> `_local_archive/venv`
- `mtech/CNN_Plant_Health_Complete_Project/asics.zip` -> `_local_archive/asics.zip`
- `mtech/CNN_Plant_Health_Complete_Project/synopsys_cadence_model_remote_backup` -> `_local_archive/synopsys_cadence_model_remote_backup`
- `mtech/CNN_Plant_Health_Complete_Project/verilog_sim/fpga_build/sim/tb_cnn_fpga.vcd` -> `_local_archive/tb_cnn_fpga.vcd`
- `mtech/CNN_Plant_Health_Complete_Project/verilog_sim/bin` & `bin_installed` -> `_local_archive/verilog_sim_bins/`
- `mtech/CNN_Plant_Health_Complete_Project/synopsys_cadence_model/sim/run_sim_industrial_commercial.sh` -> `_local_archive/run_sim_industrial_commercial.sh`
- `mtech/~$N_Accelerator_Thesis.docx` -> `_local_archive/word_lock_files/`
- `plaantdiseaase` -> `_local_archive/plaantdiseaase`
- `UNO-Q-Docker-Edge-Plant/src/saved_models` -> `_local_archive/uno_q_saved_models_dup`

- [ ] **Step 3: Write and run Task 1 verification check (ignored safety + zero secrets + size ceiling)**

Run:
```bash
git status --short | grep -E "(_local_archive|secrets|venv|\.vcd|saved_models|plaantdiseaase)" && exit 1 || echo "PASS: sensitive/heavy paths ignored"
test -d _local_archive/secrets && test -f _local_archive/tb_cnn_fpga.vcd && echo "PASS: local archive preserved"
```
Expected: Both `PASS` lines printed, exit code 0.

- [ ] **Step 4: Commit base repository scaffolding**

```bash
git add .gitignore .gitattributes LICENSE
git commit -m "chore: initialize repository with .gitignore, .gitattributes, and MIT license"
```

---

### Task 2: Reorganize Hardware RTL & Functional Simulation (`rtl/`, `sim/`)

**Files:**
- Move/Create under `rtl/`:
  - `rtl/behavioral_unrolled/` <- `mtech/CNN_Plant_Health_Complete_Project/verilog_sim/verilog/{cnn_top.v,cnn_top_vl.v,conv_engine.v,max_pool.v,fc_layer.v,mac_unit.v,activation_unit.v,control_fsm.v,defines.v,wave_dump.v,model_config.json,testbench_meta.json}`
  - `rtl/synthesizable_rolled/` <- `mtech/CNN_Plant_Health_Complete_Project/synthesizable_full_model/rtl/{cnn_full_synth.v,fc1_weight_rom.v}` + `synth/synth.ys`
  - `rtl/industrial_rolled/` <- `mtech/CNN_Plant_Health_Complete_Project/synopsys_cadence_model/rtl/{cnn_top_industrial.v,cnn_memories.v,fc1_weight_rom_industrial.v}`
  - `rtl/asic_demo_4x4/` <- `mtech/CNN_Plant_Health_Complete_Project/asic/rtl/cnn_asic_top.v`
- Move/Create under `sim/`:
  - `sim/verilog_tb/` <- `verilog_sim/verilog/{tb_cnn_top.v,tb_cnn_top_fixed.v,tb_cnn_top_pytorch_style.v,cnn_test_harness*.cpp}`
  - `sim/industrial_tb/` <- `synopsys_cadence_model/sim/{tb_cnn_top_industrial.v,run_sim_industrial.sh}` + sanitized `sim/industrial_tb/logs/{vcs_simulation.log,xcelium_simulation.log}` (strip `[SCL]` license-server `@host:port` and `/home/<user>` strings; move raw logs to `_local_archive/raw_logs/`)
  - `sim/python_ref/` <- `verilog_sim/helpers/{convert_mem_to_npy.py,generate_test_pixels.py,python_reference_sim.py,python_reference_sim_fixed.py}`
  - `sim/scripts/` <- `verilog_sim/{interface.py,build_and_run.py,run_sim.sh,sim_config.sh}` + `mtech/CNN_Plant_Health_Complete_Project/tui_dashboard.py`
  - `sim/weights/` <- `verilog_sim/weights/{best_model.pt,best_fp_model.pt}` + `verilog_sim/verilog/{mem,hex,numpy}/`
  - `sim/test_data/` <- `verilog_sim/{sim_data,images}/`
  - `sim/results/` <- `verilog_sim/results/{cross_engine_validation.txt,python_reference_results.json,simulation_output.log,verilator_results_*.json}`
- Modify:
  - `sim/industrial_tb/run_sim_industrial.sh` (point `MEM_DIR` to `../../sim/weights/mem` and `RTL_DIR` to `../../rtl/industrial_rolled`)
  - `sim/scripts/interface.py`, `sim/scripts/build_and_run.py`, `sim/scripts/run_sim.sh`, `sim/scripts/sim_config.sh`, `sim/scripts/tui_dashboard.py` (update `VERILOG_DIR`, `SIM_DATA_DIR`, `IMAGES_DIR`, `RESULTS_DIR`, `proj_dir` to resolve dynamically relative to repo root via `os.path.dirname` / `$(cd ... && pwd)`)
  - `rtl/synthesizable_rolled/synth.ys` (use relative paths to `cnn_full_synth.v` and `fc1_weight_rom.v`)
  - `sim/python_ref/python_reference_sim_fixed.py` (ensure relative weight/test_data paths work from repo root or `sim/python_ref/`)

**Interfaces:**
- Consumes: `.gitignore` rules from Task 1.
- Produces: Clean `rtl/` (4 architecture tiers) and `sim/` (runnable `sim/industrial_tb/run_sim_industrial.sh` and `sim/scripts/interface.py`), consumed by `fpga/` (Task 3) and documented in `README.md` / `docs/index.html` (Task 5).

- [ ] **Step 1: Reorganize `rtl/` and `sim/` files and sanitize commercial simulation logs**

Move files into `rtl/*` and `sim/*`, move raw commercial logs containing license server IPs/paths to `_local_archive/raw_logs/`, and write sanitized `sim/industrial_tb/logs/vcs_simulation.log` and `xcelium_simulation.log` with `<LICENSE_SERVER>` and `<USER_WORKSPACE>` placeholders.

- [ ] **Step 2: Update relative paths in `sim/industrial_tb/run_sim_industrial.sh`, `sim/scripts/*.py`, `sim/scripts/*.sh`, and `rtl/synthesizable_rolled/synth.ys`**

Ensure `run_sim_industrial.sh` resolves `REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"`, copies `$REPO_ROOT/sim/weights/mem/*.mem` into `$BUILD_DIR`, and compiles `$REPO_ROOT/rtl/industrial_rolled/*.v`. Ensure `interface.py` and `tui_dashboard.py` have zero `/home/mister/...` or `/home/z/...` hardcoded paths.

- [ ] **Step 3: Run industrial RTL simulation and Python reference verification**

Run:
```bash
bash sim/industrial_tb/run_sim_industrial.sh
python3 -m py_compile sim/scripts/interface.py sim/scripts/build_and_run.py sim/scripts/tui_dashboard.py sim/python_ref/*.py
grep -rn "/home/mister\|/home/z\|sshpass\|@172\.\|@10\.\|@192\.168\." rtl/ sim/ && exit 1 || echo "PASS: no hardcoded paths or secrets in rtl/ or sim/"
```
Expected: `iverilog` + `vvp` prints `MATCH SUCCESS` / `Simulation completed successfully!`, `py_compile` exits 0, and `grep` prints `PASS`.

- [ ] **Step 4: Commit `rtl/` and `sim/`**

```bash
git add rtl/ sim/
git commit -m "feat(rtl,sim): organize 4 RTL architectures, testbenches, Python Q7.8 reference, and sanitized sim logs"
```

---

### Task 3: Reorganize FPGA Prototyping, QEMU ARM DMA, and Multi-PDK ASIC Flows (`fpga/`, `asic/`)

**Files:**
- Extract from `mtech/cnn_accelerator_project (1).zip` (then move zip to `_local_archive/`):
  - `qemu_arm_sim/*` -> `fpga/qemu_arm_dma/`
  - `eda_flow/*` -> `asic/eda_flow_templates/`
  - `logs/zybo_sim_log.txt` -> `fpga/logs/zybo_sim_log.txt`
- Move/Create under `fpga/`:
  - `fpga/rtl/` <- `verilog_sim/fpga/rtl/{cnn_fpga_top.v,cnn_zedboard_top.v,cnn_zybo_z10_top.v}`
  - `fpga/constraints/` <- `verilog_sim/fpga/constraints/{zedboard.xdc,zybo_z10.xdc}`
  - `fpga/boards/` <- `verilog_sim/fpga/boards/{zedboard.json,zybo_z10.json}`
  - `fpga/tb/` <- `verilog_sim/fpga/tb/{tb_cnn_fpga.v,tb_cnn_zedboard.v,tb_cnn_zybo.v}`
  - `fpga/scripts/` <- `verilog_sim/fpga_build.py`, `verilog_sim/fpga_build/{build_cnn.tcl,send_pixels_uart.py}`
  - `fpga/logs/` <- `verilog_sim/fpga_logs/*.log` (sanitize `/home/z/my-project/...` paths if needed, or note as build log archive)
- Move/Create under `asic/`:
  - `asic/openroad/` <- `mtech/CNN_Plant_Health_Complete_Project/asic/{asic_report.txt,cnn_asic_top.sdc,cnn_asic_top_netlist.v,cnn_asic_top.gds,cnn_accelerator_layout.png,export_layout_png.py,generate_gds2.py,klayout_export.py,klayout_utils.py,run_asic_flow.py,run_multi_pdk_flow.py,synth_generic.ys,yosys_synth_report.txt,gds_outputs/}` (note: `cnn_accelerator.gds` is byte-identical/same-size 3.8 MB duplicate of `cnn_asic_top.gds` — verify with `sha256sum` and move redundant duplicate + `test.gds` to `_local_archive/` if duplicate)
  - `asic/genus_dc/` <- `mtech/CNN_Plant_Health_Complete_Project/synopsys_cadence_model/{scripts/,netlist_*/,reports_*/,gds_copied_remote/mysoc_gds2.jpg,gds_copied_remote/design_label.gds2.tar.gz}` (move raw `synopsys_dc_command.log`, `genus_synthesis.log`, `default.svf`, `alib-52/`, `fv/`, `work/`, `flex*.log`, `.rs_*`, unpacked `design_label.gds2/` scratch to `_local_archive/` if logs contain institutional user/server hostnames, or sanitize script `/home/<user>` paths cleanly)
  - `asic/unrolled_oom_experiment/` <- `unrolled_synthesis/scripts/cadence_genus_unrolled.tcl` + `mtech/CNN_Plant_Health_Complete_Project/README.md` (renamed to `OOM_POSTMORTEM.md`)
- Modify:
  - `fpga/scripts/fpga_build.py` (update relative paths to `fpga/rtl`, `rtl/behavioral_unrolled`, `sim/weights/mem`, `sim/test_data/sim_data`)
  - `asic/openroad/run_asic_flow.py`, `asic/openroad/run_multi_pdk_flow.py`, `asic/openroad/generate_gds2.py` (use script-relative paths with `/foss/designs` fallback for `osic` container compatibility)

**Interfaces:**
- Consumes: `rtl/behavioral_unrolled/cnn_top_vl.v` and `rtl/asic_demo_4x4/cnn_asic_top.v` from Task 2.
- Produces: Organized `fpga/` (ZedBoard, Zybo Z10, QEMU ARM DMA) and `asic/` (OpenROAD GDSII + layout PNGs + Genus/DC multi-PDK reports), consumed by `docs/` website gallery in Task 5.

- [ ] **Step 1: Extract `qemu_arm_sim/`, `eda_flow/`, and `logs/` from `cnn_accelerator_project (1).zip` and organize `fpga/` & `asic/`**

Verify `sha256sum` of `cnn_accelerator.gds` vs `cnn_asic_top.gds` before deduplicating, move `cnn_accelerator_project (1).zip` and raw EDA work/log scratch files to `_local_archive/`.

- [ ] **Step 2: Update relative paths in `fpga/scripts/fpga_build.py` and `asic/openroad/*.py`**

Replace `/home/mister/...` and old `verilog_sim/` references with script-relative paths resolving `rtl/behavioral_unrolled/cnn_top_vl.v`, `sim/weights/mem/`, and `rtl/asic_demo_4x4/cnn_asic_top.v`.

- [ ] **Step 3: Compile & run FPGA Zybo testbench and verify ASIC scripts & assets**

Run:
```bash
iverilog -o /tmp/tb_zybo_check -DSIMULATION fpga/tb/tb_cnn_zybo.v fpga/rtl/cnn_zybo_z10_top.v fpga/rtl/cnn_fpga_top.v rtl/behavioral_unrolled/cnn_top_vl.v
vvp /tmp/tb_zybo_check
rm -f /tmp/tb_zybo_check tb_cnn_zybo.vcd
python3 -m py_compile fpga/scripts/fpga_build.py fpga/scripts/send_pixels_uart.py asic/openroad/*.py
ls -lh asic/openroad/gds_outputs/{skywater130_cnn,ihp130_cnn,gf180_cnn}.{gds,png} asic/genus_dc/gds_copied_remote/mysoc_gds2.jpg
```
Expected: `[ZYBO-TB] PASS: LEDs idle (all off)` printed, `py_compile` exits 0, and all 3 OpenROAD GDS/PNG pairs + `mysoc_gds2.jpg` exist.

- [ ] **Step 4: Commit `fpga/` and `asic/`**

```bash
git add fpga/ asic/
git commit -m "feat(fpga,asic): organize ZedBoard/Zybo FPGA, QEMU ARM DMA, OpenROAD GDSII, and Genus/DC multi-PDK artifacts"
```

---

### Task 4: Reorganize & Fix Edge AI Arduino UNO Q Application (`edge_ai_uno_q/`)

**Files:**
- Move/Create under `edge_ai_uno_q/`:
  - `edge_ai_uno_q/Dockerfile` <- `UNO-Q-Docker-Edge-Plant/Dockerfile` (fix redundant dual-`FROM`)
  - `edge_ai_uno_q/requirements.txt` <- `UNO-Q-Docker-Edge-Plant/requirements.txt`
  - `edge_ai_uno_q/docker_commands.txt` <- `UNO-Q-Docker-Edge-Plant/docker_commands.txt`
  - `edge_ai_uno_q/README.md` (rewrite from scratch to document Flask Web UI, Headless Camera, Desktop GUI, and all 9 Float32/INT8 `.tflite` models)
  - `edge_ai_uno_q/src/{object-detection.py,camera_feed.py,gui_app.py,labels.txt}` <- `UNO-Q-Docker-Edge-Plant/src/...`
  - `edge_ai_uno_q/models/` <- `UNO-Q-Docker-Edge-Plant/src/models/*.tflite` (9 models totaling ~99.6 MB; `saved_models/` already moved to `_local_archive/` in Task 1)
  - Move `UNO-Q-Docker-Edge-Plant/{generate_report.py,MTech_Project_Report.docx}` (template with `[Your Name Here]` placeholder) to `_local_archive/`
- Modify:
  - `edge_ai_uno_q/Dockerfile` (remove broken `FROM --platform=linux/aarch64 debian:bookworm-slim` line overridden by `FROM python:3.10-slim`, keep clean single-stage `python:3.10-slim` build + `CMD ["python", "-u", "src/object-detection.py"]` or configurable entrypoint)
  - `edge_ai_uno_q/src/object-detection.py` (`MODELS_FOLDER` resolves relative to script dir -> `../models` or `./models`)
  - `edge_ai_uno_q/src/camera_feed.py` (default `--model` and `--labels` resolve cleanly relative to `edge_ai_uno_q/`)
  - `edge_ai_uno_q/src/gui_app.py` (point `MODELS_DIR` to `os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "models")` so it works with the deduplicated `models/` directory)

**Interfaces:**
- Consumes: `.gitignore` from Task 1.
- Produces: Deduplicated, runnable `edge_ai_uno_q/` package with 9 `.tflite` models, clean `Dockerfile`, fixed `gui_app.py`, and `edge_ai_uno_q/README.md`.

- [ ] **Step 1: Move `UNO-Q-Docker-Edge-Plant` files into `edge_ai_uno_q/` and archive placeholder template docs**

Move `src/` and `models/` into `edge_ai_uno_q/` and move `generate_report.py` + `MTech_Project_Report.docx` to `_local_archive/`.

- [ ] **Step 2: Fix `Dockerfile`, `src/gui_app.py`, `src/object-detection.py`, `src/camera_feed.py`, and write `edge_ai_uno_q/README.md`**

Update `MODELS_DIR` in `gui_app.py` to `models/`, update `MODELS_FOLDER` in `object-detection.py` to locate `models/`, remove the overridden `FROM` line in `Dockerfile`, and write `edge_ai_uno_q/README.md` with model comparison table (exact `.tflite` byte sizes for Float32 vs INT8 across VGG16, Custom CNN, MobileNetV2, ESP32-QNN, GhostNet-Lite) and Docker build/run instructions.

- [ ] **Step 3: Verify Python syntax, model directory resolution, and file sizes**

Run:
```bash
python3 -m py_compile edge_ai_uno_q/src/object-detection.py edge_ai_uno_q/src/camera_feed.py edge_ai_uno_q/src/gui_app.py
python3 -c '
import os
m = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath("edge_ai_uno_q/src/gui_app.py"))), "models")
files = sorted(f for f in os.listdir(m) if f.endswith(".tflite"))
assert len(files) == 9, f"Expected 9 models, got {len(files)}"
assert max(os.path.getsize(os.path.join(m, f)) for f in files) < 60 * 1024 * 1024
print("PASS: 9 deduplicated .tflite models resolved, max < 60 MiB:", files)
'
```
Expected: `PASS: 9 deduplicated .tflite models resolved, max < 60 MiB`.

- [ ] **Step 4: Commit `edge_ai_uno_q/`**

```bash
git add edge_ai_uno_q/
git commit -m "feat(edge-ai): consolidate UNO Q Docker LiteRT app, deduplicate models, and fix Dockerfile/GUI paths"
```

---

### Task 5: Consolidate Documentation, Master `README.md`, and Interactive GitHub Pages Website (`docs/`)

**Files:**
- Move/Create under `docs/`:
  - `docs/thesis/` <- `mtech/{Rajarshi_Mondal_MT24MVD018_final.pdf,Rajarshi_Mondal_MT24MVD018_final.docx,Rajarshi_Mondal_MT24MVD018_Amended.pdf}` + `mtech/Multi_PDK_CNN_Accelerator_Thesis.docx` + `mtech/CNN_Plant_Health_Complete_Project/{CNN_Accelerator_Plant_Health_Report.docx,generate_thesis.py}` (move redundant `Rajarshi_Mondal_MT24MVD018_new.{pdf,docx}` and early `CNN_Accelerator_Thesis.docx` to `_local_archive/` after verifying no unique content is lost; keep `generate_thesis.py` updated to read `docs/assets/` paths)
  - `docs/presentations/` <- `mtech/onlypptx/*` (all 8 presentation files; move earlier `CNN_Plant_Health_Complete_Project/CNN_Plant_Health_Detector_FINAL.pptx` duplicate to `_local_archive/`)
  - `docs/reports/` <- copies/links of `multi_pdk_report.md`, `synthesizable_full_model_report.md`, `cross_engine_validation.txt`, `unrolled_oom_postmortem.md` (unified markdown index)
  - `docs/assets/` <- copies of layout visuals (`skywater130_cnn.png`, `ihp130_cnn.png`, `gf180_cnn.png`, `cnn_accelerator_layout.png`, `mysoc_gds2.jpg`), plus `docs/assets/styles.css` and `docs/assets/app.js`
  - `docs/.nojekyll` (empty file so GitHub Pages serves static assets verbatim)
  - `docs/index.html` (complete, responsive, dark/light-capable interactive project website)
- Create:
  - `README.md` (at repo root)
  - `.github/workflows/pages.yml` (GitHub Actions workflow deploying `docs/` to GitHub Pages on push to `main`)
- Remove empty legacy wrapper directories (`mtech/`, `UNO-Q-Docker-Edge-Plant/`) once all files have been cleanly relocated.

**Interfaces:**
- Consumes: All organized directories (`rtl/`, `sim/`, `fpga/`, `asic/`, `edge_ai_uno_q/`) and verified metrics from Tasks 2–4.
- Produces: Master `README.md`, full `docs/` documentation & static website, and `.github/workflows/pages.yml`.

- [ ] **Step 1: Organize `docs/thesis/`, `docs/presentations/`, `docs/reports/`, and `docs/assets/` and clean empty legacy folders**

Relocate thesis PDFs/DOCXs and `onlypptx/` decks into `docs/thesis/` and `docs/presentations/`, copy layout images into `docs/assets/img/`, create `docs/.nojekyll`, and remove empty `mtech/` and `UNO-Q-Docker-Edge-Plant/` directories (moving any remaining redundant files like `Rajarshi_Mondal_MT24MVD018_new.*` to `_local_archive/`).

- [ ] **Step 2: Author comprehensive root `README.md`**

Include:
1. Project title, badges (Verilog RTL, Multi-PDK ASIC, FPGA ZedBoard/Zybo, Edge AI LiteRT/Docker, MIT License), and VNIT Nagpur M.Tech attribution (**Rajarshi Mondal, MT24MVD018**, guided by **Prof. Sanjay B. Dhok**).
2. End-to-End Architecture Mermaid diagram & explanation (64x64x3 Q7.8 CNN hardware vs Arduino UNO Q LiteRT models).
3. Verified Results Tables:
   - Cross-Engine Scoreboard Verification (Verilator 5.044, Icarus Verilog 11.0, Python NumPy, Synopsys VCS, Cadence Xcelium — 100% bit-level match).
   - OpenROAD Multi-PDK GDSII Physical Design (`sky130hd`, `sg13g2`, `gf180mcu`) with embedded layout preview images from `docs/assets/img/`.
   - Cadence Genus 4-PDK Synthesis (`ASAP7 7nm`, `SAED 32nm`, `Nangate 45nm`, `TSMC 180nm` at 50 MHz) & SAED 32nm Multi-Corner PVT (`TT`/`SS`/`FF`).
   - Rolled (`429` Yosys cells, `<2s`, `190 MB` RAM) vs Unrolled (`166.5 GB` OOM Kill) architectural finding.
   - Edge AI `.tflite` Float32 & INT8 model matrix (`9` models on Arduino UNO Q).
4. Complete Repository Map & Quickstart Commands (RTL simulation, FPGA build, OpenROAD flow, Edge AI Docker, Website).

- [ ] **Step 3: Build static GitHub Pages showcase (`docs/index.html`, `docs/assets/styles.css`, `docs/assets/app.js`) and `.github/workflows/pages.yml`**

Design `docs/index.html` + CSS + JS with:
- Sticky navigation (`Overview`, `Architecture`, `PPA Explorer`, `Silicon Layouts`, `Edge AI`, `Thesis & Downloads`)
- Hero section with key verified metrics (`7 PDKs`, `100% Bit-Exact`, `140x Area Scaling`, `9 Edge Models`) and live links to Thesis PDF, Presentations, and GitHub Repo
- Interactive Pipeline Diagram & RTL Architecture Switcher (Rolled Industrial vs Synthesizable Full vs Unrolled Behavioral vs 4x4 ASIC Demo)
- Interactive PPA Comparison Dashboard in `app.js` (pure Canvas/SVG bar & scaling charts toggling between Cadence Genus 4-PDK, SAED 32nm PVT Corners, and OpenROAD 3-PDK GDSII metrics — exact verified numbers only)
- Silicon Layout Lightbox Gallery (`skywater130_cnn.png`, `ihp130_cnn.png`, `gf180_cnn.png`, `cnn_accelerator_layout.png`, `mysoc_gds2.jpg`)
- Edge AI UNO Q Model Benchmark & Quantization Comparison Table
- Thesis & Presentation Downloads section linking cleanly to `thesis/` and `presentations/` files inside `docs/`

Write `.github/workflows/pages.yml` using `actions/checkout@v4`, `actions/configure-pages@v5`, `actions/upload-pages-artifact@v3` (`path: 'docs'`), and `actions/deploy-pages@v4`.

- [ ] **Step 4: Write and run link-integrity & HTML/asset validation script**

Run a Python check verifying:
- Every relative `href`/`src` in `docs/index.html` and every `[text](path)` / `![alt](path)` link in `README.md` and `edge_ai_uno_q/README.md` resolves to an existing file on disk.
- `docs/index.html` parses cleanly (matching tags, valid UTF-8, `styles.css` and `app.js` referenced and present).
- Quick local preview test: `python3 -m http.server 8765 --directory docs` + `curl -sf http://127.0.0.1:8765/index.html | grep -q "Rajarshi Mondal"`.

- [ ] **Step 5: Commit `docs/`, `README.md`, and `.github/workflows/pages.yml`**

```bash
git add docs/ README.md .github/
git commit -m "docs,web: add master README, thesis/presentation archive, and GitHub Pages showcase"
```

---

### Task 6: Final Pre-Push Audit, GitHub Repository Creation, Upload & Pages Verification

**Files:**
- Verify: entire git repository `/run/media/mister/Expansion/Mtech`

**Interfaces:**
- Consumes: All committed files from Tasks 1–5.
- Produces: Live GitHub repository `https://github.com/MISTERNEGATIVE21/MTech-CNN-Plant-Health-Accelerator` and live GitHub Pages site `https://misternegative21.github.io/MTech-CNN-Plant-Health-Accelerator/`.

- [ ] **Step 1: Run comprehensive security, PII, and file-size audit across all git-tracked files**

Run:
```bash
# 1. Check largest blobs in git index (must be < 100 MB)
git ls-files -z | xargs -0 ls -la | awk '$5 >= 104857600 {print "TOO_LARGE:", $5, $9; exit 1}'
echo "PASS: all tracked files < 100 MB"

# 2. Scan tracked text files for secrets/sshpass/private IPs
git grep -nE "sshpass|PASSWORD=|SECRET|172\.1[6-9]\.|172\.2[0-9]\.|172\.3[01]\.|192\.168\." && exit 1 || echo "PASS: zero secrets or private IPs in tracked files"
```
Expected: Both `PASS` lines printed, exit code 0.

- [ ] **Step 2: Create GitHub repository and push `main`**

Run:
```bash
gh repo create MISTERNEGATIVE21/MTech-CNN-Plant-Health-Accelerator \
  --public \
  --description "M.Tech Thesis: CNN Plant Health Accelerator — Edge AI (Arduino UNO Q LiteRT/Docker), FPGA (ZedBoard/Zybo), Rolled Q7.8 RTL, and Multi-PDK ASIC (OpenROAD & Genus/DC)" \
  --source=. \
  --remote=origin \
  --push
```
Expected: Remote repo created and `main` branch pushed cleanly without hook/size errors.

- [ ] **Step 3: Enable GitHub Pages (GitHub Actions source) and verify deployment**

Run:
```bash
gh api -X POST repos/MISTERNEGATIVE21/MTech-CNN-Plant-Health-Accelerator/pages -f build_type=workflow || \
gh api -X PUT repos/MISTERNEGATIVE21/MTech-CNN-Plant-Health-Accelerator/pages -f build_type=workflow
sleep 10
gh run list --repo MISTERNEGATIVE21/MTech-CNN-Plant-Health-Accelerator --limit 3
gh repo view MISTERNEGATIVE21/MTech-CNN-Plant-Health-Accelerator --json url,homepageUrl
```
If the workflow run is in progress, watch it with `gh run watch` and verify the deployed Pages URL returns HTTP 200.

---

## Self-Review Checklist

1. **Spec coverage:**
   - GitHub repo creation & upload -> Task 1 & Task 6
   - Organize everything cleanly (`rtl/`, `sim/`, `fpga/`, `asic/`, `edge_ai_uno_q/`, `docs/`, non-destructive `_local_archive/`) -> Tasks 1–5
   - Well-documented structure & master `README.md` + subsystem `README` -> Task 4 & Task 5
   - Website (GitHub Pages in `docs/` + Actions workflow) -> Task 5 & Task 6
   - All contents included safely (FPGA, ASIC, Verilog, Edge-AI, Thesis PDFs, Presentations, Layout PNGs, Models, Weights, Test Data — minus secrets/1.8GB VCD/venv/duplicates) -> Tasks 1–5
2. **Step scan:** Every step specifies concrete target paths, exact behaviors, runnable verification commands, and expected outputs. No "TBD" or ambiguous placeholders.
3. **Type & path consistency:** Directory names (`rtl/{behavioral_unrolled,synthesizable_rolled,industrial_rolled,asic_demo_4x4}`, `sim/{verilog_tb,industrial_tb,python_ref,scripts,weights,test_data,results}`, `fpga/{rtl,constraints,boards,tb,scripts,qemu_arm_dma,logs}`, `asic/{openroad,genus_dc,unrolled_oom_experiment,eda_flow_templates}`, `edge_ai_uno_q/{src,models}`, `docs/{thesis,presentations,reports,assets}`) match across every task.
4. **Review Focus:** All 5 failure modes are listed in `Review Focus` and directly pinned to verification steps in Tasks 1, 2, 3, 4, 5, and 6.
5. **Proportion:** Concise task plan without dumping full source transcripts.
