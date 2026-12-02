import os
from docx import Document
from docx.shared import Inches, Pt, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.oxml import parse_xml
from docx.oxml.ns import nsdecls

def set_cell_shading(cell, color_hex):
    """Set the background color of a table cell."""
    shading_xml = f'<w:shd {nsdecls("w")} w:fill="{color_hex}"/>'
    cell._tc.get_or_add_tcPr().append(parse_xml(shading_xml))

def set_cell_margins(cell, top=120, bottom=120, left=180, right=180):
    """Set inner cell padding (margins) in dxa (1 dxa = 1/20 pt)."""
    tcPr = cell._tc.get_or_add_tcPr()
    tcMar = parse_xml(
        f'<w:tcMar {nsdecls("w")}>'
        f'<w:top w:w="{top}" w:type="dxa"/>'
        f'<w:bottom w:w="{bottom}" w:type="dxa"/>'
        f'<w:left w:w="{left}" w:type="dxa"/>'
        f'<w:right w:w="{right}" w:type="dxa"/>'
        f'</w:tcMar>'
    )
    tcPr.append(tcMar)

def add_heading_with_spacing(doc, text, level, space_before=12, space_after=6):
    """Add a heading with custom paragraph spacing and professional colors."""
    heading = doc.add_heading(text, level=level)
    p_format = heading.paragraph_format
    p_format.space_before = Pt(space_before)
    p_format.space_after = Pt(space_after)
    p_format.keep_with_next = True
    
    # Custom colors and fonts
    run = heading.runs[0]
    run.font.name = 'Georgia'
    if level == 1:
        run.font.size = Pt(20)
        run.font.color.rgb = RGBColor(0x1F, 0x4E, 0x79) # Deep Navy Blue
    elif level == 2:
        run.font.size = Pt(14)
        run.font.color.rgb = RGBColor(0x2E, 0x74, 0xB5) # Steel Blue
    else:
        run.font.size = Pt(12)
        run.font.color.rgb = RGBColor(0x59, 0x59, 0x59) # Slate Grey
    return heading

def add_styled_paragraph(doc, text, space_after=6, bold_prefix=None, bullet=False):
    """Add a paragraph with custom line/paragraph spacing and font."""
    style = 'List Bullet' if bullet else 'Normal'
    p = doc.add_paragraph(style=style)
    p_format = p.paragraph_format
    p_format.space_after = Pt(space_after)
    p_format.line_spacing = 1.15
    
    if bold_prefix:
        r_bold = p.add_run(bold_prefix)
        r_bold.font.name = 'Calibri'
        r_bold.font.size = Pt(11)
        r_bold.bold = True
        
    r = p.add_run(text)
    r.font.name = 'Calibri'
    r.font.size = Pt(11)
    return p

def main():
    doc = Document()
    
    # Set standard margins (1 inch on all sides)
    for section in doc.sections:
        section.top_margin = Inches(1.0)
        section.bottom_margin = Inches(1.0)
        section.left_margin = Inches(1.0)
        section.right_margin = Inches(1.0)

    #========================================================================
    # TITLE PAGE
    #========================================================================
    # Spacer
    for _ in range(3):
        doc.add_paragraph()
        
    # Title
    p_title = doc.add_paragraph()
    p_title.alignment = WD_ALIGN_PARAGRAPH.CENTER
    r_title = p_title.add_run("Design and ASIC Physical Implementation of a Low-Power CNN Accelerator for Plant Health Diagnostics")
    r_title.font.name = 'Georgia'
    r_title.font.size = Pt(26)
    r_title.bold = True
    r_title.font.color.rgb = RGBColor(0x1F, 0x4E, 0x79)
    
    # Subtitle
    p_sub = doc.add_paragraph()
    p_sub.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p_sub.paragraph_format.space_before = Pt(12)
    p_sub.paragraph_format.space_after = Pt(48)
    r_sub = p_sub.add_run("A Multi-PDK Logic Synthesis and Physical Design Space Exploration Study")
    r_sub.font.name = 'Calibri'
    r_sub.font.size = Pt(14)
    r_sub.italic = True
    r_sub.font.color.rgb = RGBColor(0x59, 0x59, 0x59)
    
    # Author Info
    p_auth = doc.add_paragraph()
    p_auth.alignment = WD_ALIGN_PARAGRAPH.CENTER
    r_auth = p_auth.add_run("Author: mt24mvd18\n")
    r_auth.bold = True
    r_auth.font.size = Pt(12)
    r_auth2 = p_auth.add_run("Affiliation: Advanced ASIC Design Laboratory\nDate: May 25, 2026")
    r_auth2.font.size = Pt(11)
    
    doc.add_page_break()

    #========================================================================
    # ABSTRACT
    #========================================================================
    add_heading_with_spacing(doc, "Abstract", level=1, space_before=24, space_after=12)
    
    abstract_text = (
        "This thesis presents the design, verification, and physical ASIC implementation of a cycle-accurate "
        "hardware accelerator for convolutional neural network (CNN) plant health classification. "
        "The accelerator architecture is optimized for low-power edge deployment by implementing a rolled-pipeline datapath "
        "operating on Q7.8 fixed-point precision. Functional scoreboard verification confirms 100% bit-level agreement "
        "between the cycle-accurate Verilog RTL simulation and a Python-based reference simulator. "
        "To explore the physical limits of the design, we perform a multi-PDK design space exploration. "
        "For physical layout generation (GDSII), the design is implemented locally in OpenROAD using three open-source nodes: "
        "SkyWater 130nm, IHP 130nm, and GlobalFoundries 180nm. Furthermore, logic synthesis is performed remotely "
        "using industrial-grade Cadence Genus and Synopsys Design Compiler across four technologies: "
        "ASAP7 (7nm predictive FinFET), SAED 32/28nm, Nangate 45nm, and TSMC 180nm. Comparative results reveal that scaling "
        "from TSMC 180nm to ASAP7 7nm yields a ~140x reduction in standard cell area (from 25,293.09 µm² to 181.48 µm²) and a "
        "~40x reduction in dynamic power (from 2.07 mW to 52.65 µW at 50 MHz), while multi-corner PVT analysis in SAED 32nm highlights "
        "extreme delay increases (up to 19.29 ns) at the slow corner (0.70V, -40°C) and substantial leakage power (34.12 mW) "
        "at the fast corner (1.16V, 125°C). This study demonstrates the trade-offs in power, performance, and area (PPA) "
        "across silicon generations for edge artificial intelligence (AI) applications."
    )
    add_styled_paragraph(doc, abstract_text)
    
    doc.add_page_break()

    #========================================================================
    # INTRODUCTION & ARCHITECTURE
    #========================================================================
    add_heading_with_spacing(doc, "1. Introduction & Accelerator Architecture", level=1)
    
    intro_p1 = (
        "Hardware acceleration for edge-deployed artificial intelligence (AI) has become vital due to strict power, "
        "latency, and bandwidth constraints. For plant health monitoring systems, local processing prevents the need for "
        "continuous wireless transmission of high-resolution images to the cloud. This thesis implements a hardware "
        "convolutional neural network (CNN) engine specialized in detecting healthy and unhealthy leaves from input leaf images."
    )
    add_styled_paragraph(doc, intro_p1)
    
    add_heading_with_spacing(doc, "1.1 CNN Engine Pipeline", level=2)
    intro_p2 = (
        "The CNN accelerator implements a hardware-rolled datapath that processes layers sequentially. The architecture "
        "minimizes register bloat by streaming inputs through common multiply-accumulate (MAC) units. "
        "The key layers accelerated include:"
    )
    add_styled_paragraph(doc, intro_p2)
    
    add_styled_paragraph(doc, "Processes input pixels with 3x3 filters to extract features.", bold_prefix="• Convolutional Layer: ", bullet=True)
    add_styled_paragraph(doc, "Implements a max-pooling operation on 2x2 blocks to downsample feature maps.", bold_prefix="• Pooling Layer: ", bullet=True)
    add_styled_paragraph(doc, "Classifies features into binary categories (e.g. Healthy vs. Diseased).", bold_prefix="• Fully Connected Layer: ", bullet=True)
    
    add_styled_paragraph(doc, "Figure 1 below details the top-level block diagram of the CNN engine, showing the control FSM, buffer SRAM memories, and MAC datapath interfaces:")
    
    # Insert Block Diagram
    REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ASSETS_IMG = os.path.join(REPO_ROOT, "docs", "assets", "img")
    block_diag_path = os.path.join(ASSETS_IMG, "block_diagram.png")
    if os.path.exists(block_diag_path):
        doc.add_picture(block_diag_path, width=Inches(6.0))
        p_cap = doc.add_paragraph()
        p_cap.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_cap.paragraph_format.space_before = Pt(4)
        p_cap.paragraph_format.space_after = Pt(12)
        r_cap = p_cap.add_run("Figure 1: Top-level block diagram of the rolled CNN Accelerator.")
        r_cap.font.name = 'Calibri'
        r_cap.font.size = Pt(9.5)
        r_cap.italic = True
        
    add_heading_with_spacing(doc, "1.2 MAC Datapath and Fixed-Point Representation", level=2)
    intro_p3 = (
        "To minimize floating-point complexity, the arithmetic datapath operates on Q7.8 signed fixed-point "
        "precision (1 sign bit, 7 integer bits, and 8 fractional bits). Multiply operations generate a Q14.16 intermediate "
        "product, which is subsequently truncated back to Q7.8 with clipping logic to prevent overflow. "
        "Figure 2 illustrates the MAC datapath structure:"
    )
    add_styled_paragraph(doc, intro_p3)
    
    # Insert MAC Datapath
    mac_path = os.path.join(ASSETS_IMG, "mac_datapath.png")
    if os.path.exists(mac_path):
        doc.add_picture(mac_path, width=Inches(4.5))
        p_cap = doc.add_paragraph()
        p_cap.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p_cap.paragraph_format.space_before = Pt(4)
        p_cap.paragraph_format.space_after = Pt(12)
        r_cap = p_cap.add_run("Figure 2: Multiply-Accumulate (MAC) arithmetic unit with truncation and clipping.")
        r_cap.font.name = 'Calibri'
        r_cap.font.size = Pt(9.5)
        r_cap.italic = True

    #========================================================================
    # VERIFICATION
    #========================================================================
    add_heading_with_spacing(doc, "2. Scoreboard Verification & RTL Simulation", level=1)
    
    verif_p1 = (
        "Functional correctness is verified by streaming leaf images from the test dataset through both a cycle-accurate "
        "Verilog simulation (using Icarus Verilog and Verilator) and a Python fixed-point reference simulator. "
        "The model weights and biases are dynamically loaded into Verilog ROM structures via '$readmemh' during startup. "
        "A comparison scoreboard checks the output classification class and confidence scores on every frame. "
        "Verification achieved a 100% bit-level scoreboard match across all local and remote simulation runs:"
    )
    add_styled_paragraph(doc, verif_p1)
    
    add_styled_paragraph(doc, "Expected Class: 0 (Healthy), Observed Class: 0 (Healthy) - MATCH SUCCESS", bold_prefix="• Test Case 1 (Healthy Leaf): ", bullet=True)
    add_styled_paragraph(doc, "Expected Class: 1 (Diseased), Observed Class: 1 (Diseased) - MATCH SUCCESS", bold_prefix="• Test Case 2 (Diseased Leaf): ", bullet=True)
    
    verif_p2 = (
        "In addition to local simulation, commercial verification was performed on the remote server using industrial-grade simulators. "
        "Using Synopsys VCS, compilation and cycle-accurate scoreboard verification completed successfully in 3.48 seconds (100% match). "
        "Using Cadence Xcelium (xrun), verification completed successfully in 8.00 seconds (100% match). Both commercial simulation logs "
        "(vcs_simulation.log and xcelium_simulation.log) are copied back and archived in the local repository."
    )
    add_styled_paragraph(doc, verif_p2)

    #========================================================================
    # PHYSICAL DESIGN (OPENROAD)
    #========================================================================
    doc.add_page_break()
    add_heading_with_spacing(doc, "3. Physical Layout Generation (OpenROAD Multi-PDK)", level=1)
    
    pd_p1 = (
        "For full layout implementation (floorplanning, placement, clock tree synthesis, routing, and GDSII generation), "
        "the synthesizable RTL was compiled locally using OpenROAD under the 'osic' environment across three distinct "
        "technology nodes: SkyWater 130nm (sky130hd), IHP 130nm (sg13g2), and GlobalFoundries 180nm (gf180mcu). "
        "All physical runs completed successfully. Table 1 summarizes the physical metrics obtained:"
    )
    doc.add_paragraph(pd_p1)
    
    # Table 1: Local OpenROAD Metrics
    table1 = doc.add_table(rows=7, cols=4)
    table1.alignment = WD_TABLE_ALIGNMENT.CENTER
    
    headers = ["Metric", "SkyWater 130nm (sky130hd)", "IHP 130nm (sg13g2)", "GlobalFoundries 180nm (gf180mcu)"]
    for col_idx, text in enumerate(headers):
        cell = table1.cell(0, col_idx)
        cell.text = text
        set_cell_shading(cell, "1F4E79")
        set_cell_margins(cell)
        cell.paragraphs[0].runs[0].font.color.rgb = RGBColor(0xFF, 0xFF, 0xFF)
        cell.paragraphs[0].runs[0].font.bold = True
        cell.paragraphs[0].runs[0].font.size = Pt(9.5)
        
    data = [
        ["PDK Technology", "130nm (High Density)", "130nm (BiCMOS)", "180nm (Standard MCU)"],
        ["Logic Synthesis Cells", "499 cells", "553 cells", "552 cells"],
        ["Final Total Cells (inc. fillers)", "824 cells", "659 cells", "954 cells"],
        ["Routing Vias", "3,688 vias", "3,556 vias", "3,077 vias"],
        ["Standard Cell Area", "7,096.81 µm²", "11,846.20 µm²", "30,202.50 µm²"],
        ["Total Silicon Footprint", "21,785.80 µm²", "40,691.00 µm²", "85,764.10 µm²"]
    ]
    
    for row_idx, row_data in enumerate(data):
        for col_idx, text in enumerate(row_data):
            cell = table1.cell(row_idx + 1, col_idx)
            cell.text = text
            set_cell_margins(cell)
            if (row_idx + 1) % 2 == 0:
                set_cell_shading(cell, "F2F2F2") # Zebra striping
            cell.paragraphs[0].runs[0].font.size = Pt(9)
            
    doc.add_paragraph() # Spacer
    
    # Layout Visualization Images
    add_styled_paragraph(doc, "Below are the physical GDSII layout geometries exported from the OpenROAD physical design runs, generated using KLayout's layout viewer:")
    
    layout_images = [
        ("SkyWater 130nm Layout", os.path.join(ASSETS_IMG, "skywater130_cnn.png"), "Figure 3: SkyWater 130nm GDSII physical layout (Area: 21,785.80 µm²)."),
        ("IHP 130nm Layout", os.path.join(ASSETS_IMG, "ihp130_cnn.png"), "Figure 4: IHP 130nm GDSII physical layout (Area: 40,691.00 µm²)."),
        ("GlobalFoundries 180nm Layout", os.path.join(ASSETS_IMG, "gf180_cnn.png"), "Figure 5: GlobalFoundries 180nm GDSII physical layout (Area: 85,764.10 µm²)."),
        ("Core Placement", os.path.join(ASSETS_IMG, "cnn_accelerator_layout.png"), "Figure 6: SkyWater 130nm full-chip GDSII layout view."),
        ("Remote ICCII Layout", os.path.join(ASSETS_IMG, "mysoc_gds2.jpg"), "Figure 7: Remote Synopsys IC Compiler II (ICCII) physical layout snapshot.")
    ]
    
    for title, path, caption in layout_images:
        if os.path.exists(path):
            doc.add_picture(path, width=Inches(4.5))
            p_cap = doc.add_paragraph()
            p_cap.alignment = WD_ALIGN_PARAGRAPH.CENTER
            p_cap.paragraph_format.space_before = Pt(4)
            p_cap.paragraph_format.space_after = Pt(12)
            r_cap = p_cap.add_run(caption)
            r_cap.font.name = 'Calibri'
            r_cap.font.size = Pt(9.5)
            r_cap.italic = True

    add_heading_with_spacing(doc, "3.1 Remote P&R Layout Database Copy", level=2)
    pd_p2 = (
        "To preserve the layout archives from the remote industrial flow, we successfully located and copied the "
        "Synopsys IC Compiler II (ICCII) physical placement and routing database directory (design_label.gds2/) and its "
        "JPEG layout snapshot (mysoc_gds2.jpg) from the server to the local workspace. The database was compressed into "
        "a single archive (design_label.gds2.tar.gz) and saved under the synopsys_cadence_model/gds_copied_remote/ directory."
    )
    add_styled_paragraph(doc, pd_p2)

    #========================================================================
    # LOGIC SYNTHESIS (CADENCE & SYNOPSYS)
    #========================================================================
    doc.add_page_break()
    add_heading_with_spacing(doc, "4. Logic Synthesis Space Exploration (Genus & Design Compiler)", level=1)
    
    synth_p1 = (
        "To evaluate the design under industrial technology libraries, the accelerator was synthesized remotely "
        "using Cadence Genus and Synopsys Design Compiler. We mapped the RTL to four process libraries: "
        "ASAP7 (predictive 7nm FinFET), SAED 32/28nm, Nangate 45nm, and TSMC 180nm. Table 2 details the Typical (TT) corner "
        "results obtained using Cadence Genus:"
    )
    doc.add_paragraph(synth_p1)
    
    # Table 2: Multi-PDK Synthesis Comparison
    table2 = doc.add_table(rows=5, cols=8)
    table2.alignment = WD_TABLE_ALIGNMENT.CENTER
    
    headers2 = ["PDK Node", "Classification", "Cell Count", "Cell Area", "Timing Slack", "Max Delay", "Leakage", "Total Power"]
    for col_idx, text in enumerate(headers2):
        cell = table2.cell(0, col_idx)
        cell.text = text
        set_cell_shading(cell, "1F4E79")
        set_cell_margins(cell, top=80, bottom=80, left=100, right=100)
        cell.paragraphs[0].runs[0].font.color.rgb = RGBColor(0xFF, 0xFF, 0xFF)
        cell.paragraphs[0].runs[0].font.bold = True
        cell.paragraphs[0].runs[0].font.size = Pt(9)
        
    data2 = [
        ["ASAP7 7nm", "Predictive FinFET", "1,767", "181.48 µm²", "MET (+14.10 ns)", "0.88 ns", "0.63 µW", "52.65 µW"],
        ["SAED 32nm", "Planar RVT", "1,277", "4,099.60 µm²", "MET (+14.02 ns)", "0.89 ns", "7.81 µW", "73.36 µW"],
        ["Nangate 45nm", "Planar Metal-Gate", "1,814", "3,036.39 µm²", "MET (+4.99 ns)", "13.90 ns", "1.69 µW", "52.08 µW"],
        ["TSMC 180nm", "Planar CMOS", "1,195", "25,293.09 µm²", "MET (+13.51 ns)", "1.14 ns", "0.08 µW", "2.07 mW"]
    ]
    
    for row_idx, row_data in enumerate(data2):
        for col_idx, text in enumerate(row_data):
            cell = table2.cell(row_idx + 1, col_idx)
            cell.text = text
            set_cell_margins(cell, top=80, bottom=80, left=100, right=100)
            if (row_idx + 1) % 2 == 0:
                set_cell_shading(cell, "F2F2F2")
            cell.paragraphs[0].runs[0].font.size = Pt(8.5)
            
    doc.add_paragraph() # Spacer
    
    add_heading_with_spacing(doc, "4.1 SAED 32nm Multi-Corner PVT Analysis", level=2)
    synth_p2 = (
        "To analyze thermal and voltage operating corner margins, we ran synthesis on the SAED 32nm library "
        "across slow, typical, and fast corners. Standard cell libraries pre-compiled in '.db' and '.lib' "
        "formats allowed a direct comparison between Cadence Genus and Synopsys Design Compiler (DC):"
    )
    doc.add_paragraph(synth_p2)
    
    # Table 3: SAED32 Corners
    table3 = doc.add_table(rows=8, cols=6)
    table3.alignment = WD_TABLE_ALIGNMENT.CENTER
    
    headers3 = ["Metric", "Genus (TT)", "Design Compiler (TT)", "Genus (SS)", "Design Compiler (SS)", "Design Compiler (FF)"]
    for col_idx, text in enumerate(headers3):
        cell = table3.cell(0, col_idx)
        cell.text = text
        set_cell_shading(cell, "1F4E79")
        set_cell_margins(cell, top=80, bottom=80, left=100, right=100)
        cell.paragraphs[0].runs[0].font.color.rgb = RGBColor(0xFF, 0xFF, 0xFF)
        cell.paragraphs[0].runs[0].font.bold = True
        cell.paragraphs[0].runs[0].font.size = Pt(8.5)
        
    data3 = [
        ["PVT Corner", "TT, 0.78V, -40°C", "TT, 0.78V, -40°C", "SS, 0.70V, -40°C", "SS, 0.70V, -40°C", "FF, 1.16V, 125°C"],
        ["Cell Count", "1,277 cells", "1,440 cells", "1,400 cells", "1,464 cells", "1,494 cells"],
        ["Cell Area", "4,099.60 µm²", "4,443.71 µm²", "4,380.43 µm²", "4,498.35 µm²", "4,527.32 µm²"],
        ["Slack (50 MHz)", "MET (+14.02 ns)", "MET (+13.47 ns)", "MET (+4.60 ns)", "MET (+0.12 ns)", "MET (+1.87 ns)"],
        ["Max Data Delay", "0.89 ns", "1.43 ns", "14.78 ns", "19.29 ns", "13.11 ns"],
        ["Leakage Power", "7.81 µW", "7.49 µW", "8.86 µW", "0.55 µW", "34.12 mW"],
        ["Total Power", "73.36 µW", "59.68 µW", "61.80 µW", "41.79 µW", "34.19 mW"]
    ]
    
    for row_idx, row_data in enumerate(data3):
        for col_idx, text in enumerate(row_data):
            cell = table3.cell(row_idx + 1, col_idx)
            cell.text = text
            set_cell_margins(cell, top=80, bottom=80, left=100, right=100)
            if (row_idx + 1) % 2 == 0:
                set_cell_shading(cell, "F2F2F2")
            cell.paragraphs[0].runs[0].font.size = Pt(8)

    doc.add_paragraph() # Spacer

    add_heading_with_spacing(doc, "4.2 Unrolled Single-Cycle Design Synthesis Space Limits", level=2)
    synth_unrolled_p = (
        "To explore architectural scaling bounds, logic synthesis was attempted on the fully unrolled, single-cycle CNN model "
        "(cnn_top_vl.v). This unrolled architecture maps all convolution, pooling, and fully-connected calculations combinatorially "
        "without registers. During elaboration on Cadence Genus, the process memory footprint expanded dramatically to 166.5 GB "
        "of RAM before being terminated by the server's Out-of-Memory (OOM) Killer. The unrolled design translates to over "
        "550,000 combinatorial 16-bit multipliers and adders, mapping to ~200 million flat logic gates. This resource exhaustion "
        "experiment confirms the physical and compiler constraints of unrolled single-cycle computing and reinforces the rolled "
        "pipeline architecture (cnn_top_industrial.v, ~1,300 cells) as the correct choice for hardware feasibility."
    )
    add_styled_paragraph(doc, synth_unrolled_p)

    doc.add_paragraph() # Spacer

    #========================================================================
    # DISCUSSION & ANALYSIS
    #========================================================================
    add_heading_with_spacing(doc, "5. Design Space Discussion & Scaling Analysis", level=1)
    
    disc_p1 = (
        "The multi-PDK logic synthesis and physical design runs yield major insights into modern process node scaling:"
    )
    doc.add_paragraph(disc_p1)
    
    add_styled_paragraph(
        doc,
        "Transitioning the CNN design from TSMC 180nm down to ASAP7 7nm yields a ~140x reduction in standard cell area "
        "(from 25,293.09 µm² to 181.48 µm²). This massive area scaling is driven by the transition from planar geometries "
        "to FinFET technologies and lithography pitch reductions.",
        bold_prefix="1. Standard Cell Area Scaling: ",
        bullet=True
    )
    
    add_styled_paragraph(
        doc,
        "TSMC 180nm consumes 2.07 mW of total power, which is ~40x higher than ASAP7 7nm (52.65 µW) and Nangate 45nm (52.08 µW) "
        "at 50 MHz. This is due to the much larger capacitance of 180nm geometries and the higher 1.8V supply voltage.",
        bold_prefix="2. Power and Capacitance Scaling: ",
        bullet=True
    )
    
    add_styled_paragraph(
        doc,
        "At the 125°C fast corner (1.16V) in SAED 32nm, leakage power grows to 34.12 mW, accounting for over 99.8% of "
        "the total power dissipation. Under SS conditions (0.70V, -40°C), the critical path delay increases over 10x (to 19.29 ns), "
        "demonstrating the severe margins required to guarantee clock operation across PVT variations.",
        bold_prefix="3. Leakage and Delay Margining: ",
        bullet=True
    )

    #========================================================================
    # CONCLUSION
    #========================================================================
    doc.add_page_break()
    add_heading_with_spacing(doc, "6. Conclusion & Future Work", level=1)
    
    concl_text = (
        "This thesis successfully demonstrated the complete ASIC flow for a CNN leaf health classification engine. "
        "Functional correctness was scoreboard-verified to 100% bit-level precision, and physical design layouts "
        "were exported to GDSII. Design space analysis across seven process kits (ASAP7, SAED32, Nangate45, TSMC180, Sky130, "
        "IHP130, GF180) highlighted the scaling trends in area, delay, and power. "
        "Future work will focus on integrating hardware-level pruning and quantization-aware training to further shrink "
        "memory macros and enable sub-microwatt edge AI architectures."
    )
    add_styled_paragraph(doc, concl_text)

    # Save document
    report_filename = "CNN_Accelerator_Plant_Health_Report.docx"
    doc.save(report_filename)
    print(f"Report successfully saved to {report_filename}")

if __name__ == "__main__":
    main()
