# Rolled, Synthesizable Full CNN Accelerator Report

This report documents the architecture and synthesis of the **complete, full-scale CNN model** (processing 64x64x3 images, with 263K weights) using a sequential "rolled" architecture.

By implementing sequential scheduling and block-memory extraction, this design compiles successfully in **under 2 seconds** using only **190 MB of RAM**—representing a 99% reduction in compilation footprint over the behavioral simulation model.

---

## 1. Smart Design Choices for ASIC/FPGA Synthesis

To translate the 64x64x3 CNN simulation model into synthesizable silicon without running out of memory, we applied three hardware design patterns:

### 🔄 A. Sequential Loop Rolling (1 MAC per cycle)
Instead of combinational loops unrolled in a single clock cycle, we implemented a sequential Finite State Machine (FSM) that traverses the input arrays and weight matrices using registers as index counters. This reduces the arithmetic hardware requirement from **2.3 million multipliers** down to a **single shared sequential MAC block** (containing 1 multiplier and 1 accumulator).

### 💾 B. ROM Mapping for Large Weights (`fc1_weight_rom`)
FC1 weights occupy 262,144 bytes, which would normally map to 2.1 million flip-flops and crash the synthesizer.
To prevent this, the FC1 weights are placed in a separate module [fc1_weight_rom.v](../../rtl/synthesizable_rolled/fc1_weight_rom.v) accessed sequentially via an address port. Because Yosys parses this memory using the `-nomem2reg` option and doesn't map it to DFFs, Yosys infers it as a **Block ROM macro** (represented in the netlist as a single `$mem_v2` memory cell).

### 🐏 C. RAM Inference for Activation Buffers
The intermediate layer outputs (`conv1_out`, `pool1_out`, `conv2_out`, `pool2_out`, etc.) are declared as memory arrays. Because they are accessed sequentially by the rolled FSM counters, Yosys infers them as **Block RAM macros** (`$mem_v2`), eliminating the need for over 980,000 activation flip-flops.

---

## 2. Yosys Synthesis Results

The synthesis summary below was recorded from the Yosys run using [synth.ys](../../rtl/synthesizable_rolled/synth.ys):

### 📊 Compiled Cell Statistics

| Cell Type | Yosys Primitives | Purpose / Hardware Mapping | Count |
|---|---|---|---|
| **Memory Blocks** | `$mem_v2` | Mapped block memories (7 Activation RAMs + 1 Weight ROM) | **8** |
| **Registers** | `$dffe`, `$adffe` | Control registers (FSM state + index counters) | **17** |
| **Multipliers** | `$mul` | Sequential index calculations and signed multiplication | **6** |
| **Adders/Subtractors** | `$add`, `$sub` | Index increments and MAC accumulate adder | **52** |
| **Multiplexers** | `$mux`, `$pmux` | Data selectors and conditional branching | **228** |
| **Comparators** | `$eq`, `$ge`, `$gt`, `$lt`, `$ne` | Loop boundaries and FSM state controls | **90** |
| **Logic Gates** | `$logic_and`, `_or`, `_not` | Control gating | **9** |
| **Total Cells** | - | - | **429** |

---

## 3. Hardware Block Diagram (Rolled Architecture)

The block diagram below represents the synthesized netlist architecture of the full CNN accelerator:

```mermaid
graph TD
    %% Ports
    subgraph Ports ["Chip Ports"]
        clk["clk (Clock)"]
        rst_n["rst_n (Reset)"]
        start["start (Start Inference)"]
        pixel_we["pixel_we (Pixel Write Enable)"]
        pixel_addr["pixel_addr [13:0]"]
        pixel_data["pixel_data [15:0]"]
        done["done (Done Flag)"]
        class_out["class_out [7:0]"]
        score_0["score_0 [31:0]"]
        score_1["score_1 [31:0]"]
    end

    %% Memory Blocks
    subgraph RAM_ROM ["Memory Subsystem (Block RAM/ROM)"]
        input_buf["input_buf RAM<br/>(12,288 x 16-bit)"]
        conv1_out["conv1_out RAM<br/>(32,768 x 16-bit)"]
        pool1_out["pool1_out RAM<br/>(8,192 x 16-bit)"]
        conv2_out["conv2_out RAM<br/>(16,384 x 16-bit)"]
        pool2_out["pool2_out RAM<br/>(4,096 x 16-bit)"]
        fc1_out["fc1_out RAM<br/>(64 x 16-bit)"]
        fc2_out["fc2_out RAM<br/>(2 x 32-bit)"]
        fc1_rom["fc1_weight_rom ROM<br/>(262,144 x 8-bit)"]
    end

    %% Register Files
    subgraph Regs ["Registers & ROMs (Flip-Flops)"]
        conv1_w["conv1_weights ROM<br/>(216 x 8-bit)"]
        conv1_b["conv1_biases ROM<br/>(8 x 16-bit)"]
        conv2_w["conv2_weights ROM<br/>(1152 x 8-bit)"]
        conv2_b["conv2_biases ROM<br/>(16 x 16-bit)"]
        fc2_w["fc2_weights ROM<br/>(128 x 8-bit)"]
        fc2_b["fc2_biases ROM<br/>(2 x 16-bit)"]
        fc1_b["fc1_biases ROM<br/>(64 x 16-bit)"]
    end

    %% Control
    subgraph Control ["FSM Control Unit"]
        fsm["State Register<br/>(4-bit state)"]
        counters["Loop Counters<br/>(oc, ic, oh, ow, kh, kw, fc_n, fc_i)"]
    end

    %% Math
    subgraph Math ["Sequential MAC Datapath"]
        mux_data["Activation MUX Selector"]
        mux_weight["Weight MUX Selector"]
        mul["Multiplier (16x8 signed)"]
        acc["Accumulator (32-bit register)"]
        bias_add["Bias Adder"]
        clamp["Clamping Logic"]
        relu["ReLU Activation"]
    end

    %% Connections
    %% Port to Input Buffer
    pixel_data -->|Data| input_buf
    pixel_addr -->|Address| input_buf
    pixel_we -->|Enable| input_buf

    %% Control
    start --> fsm
    clk --> fsm
    fsm -->|Control| counters
    counters -->|Memory Address| input_buf & conv1_out & pool1_out & conv2_out & pool2_out & fc1_out & fc2_out & fc1_rom
    
    %% Datapath inputs
    input_buf & pool1_out & pool2_out & fc1_out --> mux_data
    conv1_w & conv2_w & fc1_rom & fc2_w --> mux_weight
    
    mux_data --> mul
    mux_weight --> mul
    mul --> acc
    acc --> bias_add
    conv1_b & conv2_b & fc1_b & fc2_b --> bias_add
    bias_add --> clamp --> relu
    
    %% Datapath write-backs
    relu -->|S_CONV1| conv1_out
    conv1_out -->|S_POOL1 MaxPool| pool1_out
    relu -->|S_CONV2| conv2_out
    conv2_out -->|S_POOL2 MaxPool| pool2_out
    relu -->|S_FC1| fc1_out
    bias_add -->|S_FC2| fc2_out
    
    %% Output
    fc2_out --> argmax["Argmax Logic"]
    argmax --> class_out
    fc2_out --> score_0 & score_1
    fsm -->|Done Flag| done
```

---

## 4. How to Re-Run Synthesis on this Model

You can run the generic synthesis flow for this rolled model inside the container at any time:

```bash
yosys -s rtl/synthesizable_rolled/synth.ys -l rtl/synthesizable_rolled/synth_report.txt
```
This runs Yosys using the `synth.ys` script from the repository root, writes the synthesis log, and prints the cell summary to your shell.
