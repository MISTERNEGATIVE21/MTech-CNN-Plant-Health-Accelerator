import pya
import sys

# Read variables passed via -rd flag
try:
    gds_path = gds_file
    png_path = png_file
except NameError:
    print("Error: Please provide gds_file and png_file via -rd flag.")
    sys.exit(1)

print(f"==========================================================")
print(f"KLayout Image Export (Headless): {gds_path} -> {png_path}")
print(f"==========================================================")

# Create a LayoutView directly for batch rendering
lv = pya.LayoutView()

# Load the layout
lv.load_layout(gds_path)

# Show all hierarchy levels
lv.max_hier()

# Zoom fit to the bounding box of the top cell
cell_view = lv.active_cellview()
if cell_view.is_valid():
    bbox = cell_view.cell.bbox()
    lv.zoom_box(bbox)
    print(f"Zoomed to top cell bounding box: {bbox.width()} x {bbox.height()}")

# Save the image at 1280x1024 resolution
lv.save_image(png_path, 1280, 1024)
print("Image saved successfully!")
pya.Application.instance().exit(0)
