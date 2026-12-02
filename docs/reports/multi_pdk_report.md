# ASIC Multi-PDK Implementation Report

This report compares the physical layout metrics of the synthesizable CNN accelerator (`cnn_asic_top`) compiled across three open-source silicon Process Design Kits (PDKs): **SkyWater 130nm**, **GlobalFoundries 180nm**, and **IHP 130nm**.

All physical placement-and-routing runs were completed successfully, generating three distinct GDSII layout files.

---

## 1. Comparative Physical Metrics Table

The table below summarizes the post-route synthesis results, physical via counts, cell areas, and total silicon footprint across the different silicon nodes:

| Metric | SkyWater 130nm (`sky130hd`) | IHP 130nm (`sg13g2`) | GlobalFoundries 180nm (`gf180mcu`) |
|---|---|---|---|
| **PDK Technology** | 130nm (High Density) | 130nm (BiCMOS) | 180nm (Standard MCU) |
| **Logic Synthesis Cells** | **499** cells | **553** cells | **552** cells |
| **Final Total Cells** (including fillers) | **824** cells | **659** cells | **954** cells |
| **Routing Vias** | **3,688** vias | **3,556** vias | **3,077** vias |
| **Standard Cell Area** | **7,096.81 $\mu m^2$** | **11,846.20 $\mu m^2$** | **30,202.50 $\mu m^2$** |
| **Total Silicon Area** | **21,785.80 $\mu m^2$** | **40,691.00 $\mu m^2$** | **85,764.10 $\mu m^2$** |
| **Approximate Die Dimensions** | **$147 \mu m \times 147 \mu m$** | **$202 \mu m \times 202 \mu m$** | **$293 \mu m \times 293 \mu m$** |
| **Silicon Area Factor** | **1.00x** (Baseline) | **1.87x** | **3.94x** |

---

## 2. Key Architecture & PDK Comparisons

### 📉 Area and Packing Density
* **SkyWater 130nm (`sky130hd`)** achieved the highest packing density, occupying only **21,785.8 $\mu m^2$** of silicon. This is due to its dedicated high-density standard cell library, which features a compact 2.72$\mu m$ track height.
* **GlobalFoundries 180nm (`gf180mcu`)** requires the largest silicon area (**3.94x larger than Sky130**). This is a direct consequence of the larger 180nm lithography limits and the 5.04$\mu m$ cell pitch used in standard 9-track MCU libraries.
* **IHP 130nm (`sg13g2`)** has compact standard cells but utilizes larger routing pitches, resulting in a design area of **40,691 $\mu m^2$** (approx. **1.87x larger than Sky130**).

---

## 3. Generated GDSII Output Files

The physical design layouts are saved in your workspace:
* 🗺️ **SkyWater 130nm GDS**: [skywater130_cnn.gds](../../asic/openroad/gds_outputs/skywater130_cnn.gds)
* 🗺️ **GlobalFoundries 180nm GDS**: [gf180_cnn.gds](../../asic/openroad/gds_outputs/gf180_cnn.gds)
* 🗺️ **IHP 130nm GDS**: [ihp130_cnn.gds](../../asic/openroad/gds_outputs/ihp130_cnn.gds)

---

## 4. How to View Layouts in KLayout Layout Viewer

You can visually inspect the layout geometries for any of the PDK runs by executing the following commands from your host terminal (utilizing the `osic` wrapper):

### For SkyWater 130nm
```bash
osic -d klayout /foss/designs/asic/openroad/gds_outputs/skywater130_cnn.gds
```

### For GlobalFoundries 180nm
```bash
osic -d klayout /foss/designs/asic/openroad/gds_outputs/gf180_cnn.gds
```

### For IHP 130nm
```bash
osic -d klayout /foss/designs/asic/openroad/gds_outputs/ihp130_cnn.gds
```
