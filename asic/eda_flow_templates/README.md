# CNN Accelerator EDA Flow

## Overview

This directory contains the complete EDA (Electronic Design Automation) flow for the CNN accelerator ASIC project. The flow supports both commercial toolchains (Synopsys/Cadence) and open-source toolchains (OpenLane/Sky130), targeting a generic 180nm CMOS process or the Sky130 open-source PDK.

## Project Architecture

```
cnn_accel_top
├── conv_engine          # Convolution computation engine
│   ├── mac_array        # Multiply-accumulate array
│   ├── activation       # ReLU/Sigmoid activation units
│   └── pooling          # Max/Average pooling units
├── weight_mem           # Weight storage (SRAM interface)
├── data_buffer          # Input feature map buffer
├── output_buffer        # Output feature map buffer
├── ctrl_unit            # Main control FSM
├── dma_if               # DMA interface
└── config_reg           # Configuration register block
```

## Directory Structure

```
eda_flow/
├── README.md                        # This documentation
├── run_full_flow.sh                 # Master flow runner script
├── synopsys_dc/                     # Synopsys Design Compiler
│   ├── synth_setup.tcl              # Technology library setup
│   ├── constraints.sdc              # Timing/SDC constraints
│   └── run_synth.tcl                # Synthesis script
├── cadence_incisive/                # Cadence Incisive Simulator
│   ├── run_ncsim.sh                 # Simulation runner script
│   └── run_ncsim.tcl                # Simulator TCL control
├── cadence_soc_encounter/           # Cadence SoC Encounter (EDI)
│   ├── run_floorplan.tcl            # Floorplanning script
│   ├── run_place_route.tcl          # Place & route script
│   └── run_gds_export.tcl           # GDSII export script
├── openflow/                        # Open-source flow (OpenLane/Sky130)
│   ├── run_sky130.sh                # OpenLane runner script
│   └── config.json                  # OpenLane configuration
├── verification/                    # Verification scripts
│   ├── run_formal.tcl               # Formality equivalence check
│   ├── run_dft.tcl                  # DFT Compiler scan insertion
│   └── run_pt.tcl                   # PrimeTime STA
├── layer_map/                       # Layer mapping files
│   └── gds_layer_map                # GDSII layer mapping
├── reports/                         # Generated reports (output)
├── logs/                            # Log files (output)
└── work/                            # Working directory (output)
```

## Prerequisites

### Commercial Flow (Synopsys/Cadence)

| Tool | Version | Purpose |
|------|---------|---------|
| Synopsys Design Compiler | 2019.03+ | RTL Synthesis |
| Synopsys Formality | 2019.03+ | Equivalence Checking |
| Synopsys DFT Compiler | 2019.03+ | Scan Insertion / ATPG |
| Synopsys PrimeTime | 2019.03+ | Static Timing Analysis |
| Cadence Incisive | 15.20+ | RTL Simulation |
| Cadence SoC Encounter | 14.28+ | Physical Design |

### Open-Source Flow (OpenLane/Sky130)

| Tool | Version | Purpose |
|------|---------|---------|
| OpenLane | 2023.11+ | Flow Manager |
| Yosys | 0.35+ | Synthesis |
| OpenROAD | 2.0+ | P&R |
| Magic | 8.3+ | DRC / GDSII |
| Netgen | 1.5+ | LVS |

### Technology Libraries

- **Commercial 180nm**: `tsmc18` or equivalent stdcell library with `.db`, `.lib`, `.lef`, `.gds` files
- **Sky130HD**: SkyWater 130nm high-density PDK from the open-source SkyWater foundry

## Flow Steps

### Complete EDA Flow (run_full_flow.sh)

```
Step 1: RTL Lint Check          → Pre-synthesis code quality verification
Step 2: Synthesis (DC)          → RTL → Gate-level netlist
Step 3: Equivalence Check       → RTL vs. Netlist formal verification
Step 4: DFT Insertion           → Scan chain insertion + ATPG
Step 5: Floorplanning           → Die/core area, IO, power rings
Step 6: Place & Route           → Cell placement, CTS, routing
Step 7: Static Timing Analysis  → Post-layout timing signoff
Step 8: DRC/LVS Verification    → Physical verification
Step 9: GDSII Export            → Final layout export
Step 10: Final Report           → Summary generation
```

## Usage

### Running the Full Flow

```bash
# Full commercial flow
./run_full_flow.sh --flow commercial

# Full open-source flow
./run_full_flow.sh --flow opensource

# Run specific step
./run_full_flow.sh --step synthesis
./run_full_flow.sh --step floorplan
./run_full_flow.sh --step place_route
./run_full_flow.sh --step sta

# Dry run (show steps without executing)
./run_full_flow.sh --dry-run
```

### Running Individual Steps

```bash
# Synthesis
dc_shell -f synopsys_dc/run_synth.tcl

# Simulation
cd cadence_incisive && ./run_ncsim.sh

# Floorplanning
encounter -init cadence_soc_encounter/run_floorplan.tcl

# Place & Route
encounter -init cadence_soc_encounter/run_place_route.tcl

# GDSII Export
encounter -init cadence_soc_encounter/run_gds_export.tcl

# Equivalence Check
fm_shell -f verification/run_formal.tcl

# DFT
dc_shell -f verification/run_dft.tcl

# STA
pt_shell -f verification/run_pt.tcl

# Open-source flow
cd openflow && ./run_sky130.sh
```

## Design Parameters

| Parameter | Value | Description |
|-----------|-------|-------------|
| Target Clock | 100 MHz | 10 ns period |
| Technology | 180nm / Sky130 | CMOS process |
| MAC Array Size | 16x16 | 256 MAC units |
| Data Width | 16-bit | Fixed-point |
| Weight Memory | 64 KB | On-chip SRAM |
| Input Buffer | 32 KB | Feature map buffer |
| Output Buffer | 32 KB | Output feature map buffer |
| Target Area | < 5 mm² | Core area |
| Target Power | < 200 mW | Dynamic power |

## Timing Constraints

- **Clock Period**: 10 ns (100 MHz)
- **Input Delay**: 20% of clock period (2 ns)
- **Output Delay**: 20% of clock period (2 ns)
- **Clock Uncertainty**: 0.3 ns (setup), 0.1 ns (hold)
- **Clock Latency**: 0.5 ns (source), 1.0 ns (network)
- **Load Capacitance**: 0.05 pF (typical output load)
- **Driving Cell**: `INVX1` (typical input driver)

## Output Files

After running the complete flow, the following outputs are generated:

| File | Location | Description |
|------|----------|-------------|
| `cnn_accel_top.v` | `work/` | Synthesized gate-level netlist |
| `cnn_accel_top.sdc` | `work/` | Post-synthesis SDC constraints |
| `cnn_accel_top.ddc` | `work/` | Synopsys database |
| `cnn_accel_top.vcd` | `work/` | Simulation waveforms |
| `cnn_accel_top.gds` | `work/` | GDSII layout file |
| `cnn_accel_top.spef` | `work/` | Parasitic extraction |
| `cnn_accel_top.atpg` | `work/` | ATPG test patterns |
| Timing reports | `reports/` | Setup/hold timing analysis |
| Area reports | `reports/` | Area utilization summary |
| Power reports | `reports/` | Power analysis summary |

## Environment Variables

Before running, set the following environment variables:

```bash
# Commercial tool paths
export SYNOPSYS_HOME=/tools/synopsys
export CADENCE_HOME=/tools/cadence
export TECH_LIB_DIR=/tools/tech_libs/tsmc18

# Open-source tool paths
export OPENLANE_HOME=/tools/openlane
export SKY130_PDK_HOME=/tools/sky130_pdk
export PDK_ROOT=/tools/sky130_pdk

# Project paths
export CNN_ACCEL_ROOT=$(pwd)/..
export RTL_DIR=$CNN_ACCEL_ROOT/rtl
export TB_DIR=$CNN_ACCEL_ROOT/tb
```

## Troubleshooting

### Common Issues

1. **Library not found**: Ensure `TECH_LIB_DIR` points to the correct technology library path with `.db` files
2. **Timing violations**: Adjust clock uncertainty or add pipeline stages; check critical path reports
3. **DRC violations**: Review floorplan density and routing congestion; adjust placement blockages
4. **LVS mismatches**: Verify all cells are properly mapped; check for unmapped components in synthesis
5. **Convergence issues in P&R**: Try different placement seeds or increase routing effort

### Log Files

All tool outputs are captured in the `logs/` directory:
- `synth.log` - Synthesis log
- `formal.log` - Equivalence check log
- `dft.log` - DFT insertion log
- `floorplan.log` - Floorplanning log
- `pnr.log` - Place & route log
- `sta.log` - STA log
- `drc.log` - DRC check log
- `lvs.log` - LVS check log
- `gds_export.log` - GDSII export log

## License

This EDA flow is part of the CNN Accelerator project. Commercial EDA tools require valid licenses. The open-source flow uses permissively licensed tools.
